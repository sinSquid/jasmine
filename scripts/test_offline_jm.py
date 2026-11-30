"""Offline adapter control-flow tests; never request real chapters or images."""
from concurrent.futures import ThreadPoolExecutor
import importlib.util
import json
import os
from pathlib import Path
import sys
import tempfile
import threading
from types import SimpleNamespace
import unittest
from unittest.mock import patch

SOURCE = (Path(__file__).resolve().parent.parent /
          'android/app/src/main/python/offline_jm.py')


def load_backend():
    spec = importlib.util.spec_from_file_location('offline_jm_test_backend', SOURCE)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class Photo:
    photo_id = '12'
    album_id = '10'
    page_arr = ['first.jpg', 'second.jpg']

    def __len__(self):
        return len(self.page_arr)

    def __getitem__(self, index):
        return self.page_arr[index]


class CheckedImage:
    def __init__(self, path):
        self.path = path

    def __enter__(self):
        return self

    def __exit__(self, *_):
        pass

    def verify(self):
        if not Path(self.path).read_bytes().startswith(b'IMAGE:'):
            raise ValueError('synthetic invalid image')


class OfflineAdapterTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.directory = Path(self.temporary.name)
        self.target = self.directory / '10' / '12' / '0.img.part'
        self.photo = Photo()
        self.reads = []
        self.writes = []
        self.client = SimpleNamespace(
            get_photo_detail=self.get_photo,
            download_by_image_detail=self.download,
        )
        self.option = SimpleNamespace(
            client=SimpleNamespace(
                postman=SimpleNamespace(type=None, meta_data={}), retry_times=0),
            new_jm_client=lambda **_: self.client,
        )
        image = SimpleNamespace(open=CheckedImage)
        jm = SimpleNamespace(
            JmModuleConfig=SimpleNamespace(FLAG_ENABLE_JM_LOG=True),
            JmOption=SimpleNamespace(default=lambda: self.option),
            JmImageTool=SimpleNamespace(open_image=CheckedImage),
        )
        with patch.dict(sys.modules, {'jmcomic': jm, 'PIL': SimpleNamespace(Image=image)}):
            self.backend = load_backend()

    def get_photo(self, chapter):
        self.reads.append(chapter)
        return self.photo

    def download(self, image, path):
        self.writes.append(path)
        Path(path).write_bytes(b'IMAGE:' + image.encode())

    def save(self):
        self.backend.save(10, 12, 0, 'first.jpg', str(self.target))

    def assert_no_staging(self):
        self.assertEqual(list(self.directory.rglob('.jm-page-*.png')), [])

    def test_requests_timeout_cache_and_page_order(self):
        self.assertEqual(json.loads(self.backend.pages(10, 12)), self.photo.page_arr)
        self.assertEqual(json.loads(self.backend.pages(10, 12)), self.photo.page_arr)
        self.assertEqual(self.reads, ['12'])
        self.assertEqual(self.option.client.postman.type, 'requests')
        self.assertEqual(self.option.client.postman.meta_data['timeout'], 25)
        self.assertEqual(self.option.client.retry_times, 1)
        self.assertEqual(self.backend.chapter.cache_parameters()['maxsize'], 8)

    def test_invalid_ids_are_rejected_even_after_matching_integer_is_cached(self):
        self.backend.pages(10, 12)
        for album, chapter in [(True, 12), (10, 12.0), (-1, 12), (10, 0), ('10', 12)]:
            with self.subTest(album=album, chapter=chapter), self.assertRaises(ValueError):
                self.backend.pages(album, chapter)
        self.assertEqual(self.reads, ['12'])

    def test_wrong_album_or_chapter_is_rejected_before_writing(self):
        self.photo.album_id = '11'
        with self.assertRaisesRegex(ValueError, '编号不匹配'):
            self.save()
        self.assertFalse(self.target.exists())
        self.assertEqual(self.writes, [])

    def test_bad_index_or_page_name_does_not_create_files(self):
        for index, name in [(-1, 'first.jpg'), (True, 'first.jpg'),
                            (0.0, 'first.jpg'), (2, 'third.jpg'),
                            (0, 'second.jpg'), (0, ''), (0, None)]:
            with self.subTest(index=index, name=name), self.assertRaises(ValueError):
                self.backend.save(10, 12, index, name, str(self.target))
        self.assertFalse(self.target.parent.exists())
        self.assertEqual(self.writes, [])

    def test_success_commits_to_requested_part_and_cleans_unique_staging(self):
        self.save()
        self.assertEqual(self.target.read_bytes(), b'IMAGE:first.jpg')
        self.assertEqual(len(self.writes), 1)
        self.assertTrue(self.writes[0].endswith('.png'))
        self.assertNotEqual(self.writes[0], str(self.target) + '.png')
        self.assert_no_staging()

    def test_download_and_validation_failures_preserve_previous_file(self):
        self.target.parent.mkdir(parents=True)
        self.target.write_bytes(b'previous image')
        for fail_download in [False, True]:
            def fail(image, path):
                Path(path).write_bytes(b'invalid')
                if fail_download:
                    raise OSError('synthetic interrupted transfer')

            self.client.download_by_image_detail = fail
            with self.subTest(download=fail_download), self.assertRaises((ValueError, OSError)):
                self.save()
            self.assertEqual(self.target.read_bytes(), b'previous image')
            self.assert_no_staging()

    def test_replace_failure_preserves_previous_file_and_cleans_staging(self):
        self.target.parent.mkdir(parents=True)
        self.target.write_bytes(b'previous image')
        with patch.object(self.backend.os, 'replace', side_effect=OSError('disk unavailable')):
            with self.assertRaisesRegex(OSError, 'disk unavailable'):
                self.save()
        self.assertEqual(self.target.read_bytes(), b'previous image')
        self.assert_no_staging()

    def test_concurrent_failure_cannot_delete_another_requests_staging_file(self):
        barrier = threading.Barrier(2)
        paths = []
        lock = threading.Lock()

        def transfer(image, path):
            with lock:
                paths.append(path)
                number = len(paths)
            Path(path).write_bytes(b'IMAGE:success')
            barrier.wait(timeout=3)
            if number == 1:
                raise OSError('one transfer failed')

        self.client.download_by_image_detail = transfer
        with ThreadPoolExecutor(max_workers=2) as pool:
            futures = [pool.submit(self.save) for _ in range(2)]
            errors = [future.exception(timeout=5) for future in futures]
        self.assertEqual(sum(error is not None for error in errors), 1)
        self.assertEqual(len(set(paths)), 2)
        self.assertEqual(self.target.read_bytes(), b'IMAGE:success')
        self.assert_no_staging()


@unittest.skipUnless(os.environ.get('JASMINE_OFFLINE_REAL_DEPENDENCIES') == '1',
                     'Run explicitly in the pinned clean Python environment')
class OfflineImportTest(unittest.TestCase):
    def test_real_sync_client_imports_without_curl_cffi(self):
        self.assertIsNone(importlib.util.find_spec('curl_cffi'))
        import jmcomic
        self.assertEqual(jmcomic.__version__, '2.6.12')
        backend = load_backend()
        # Client construction normally reads /setting for cookies. This test
        # checks imports/backend selection only, without a remote-service call.
        with patch.object(jmcomic.JmApiClient, 'ensure_have_cookies'), patch(
                'requests.sessions.Session.request',
                side_effect=AssertionError('network forbidden in import regression')):
            client = backend.client()
        self.assertEqual(type(client.postman).__name__, 'RequestsPostman')
        self.assertIsNone(importlib.util.find_spec('curl_cffi'))


if __name__ == '__main__':
    unittest.main()
