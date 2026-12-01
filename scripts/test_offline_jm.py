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
from unittest.mock import Mock, patch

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
        self.assertIs(self.backend.chapter(10, 12), self.photo)
        self.assertIs(self.backend.chapter(10, 12), self.photo)
        self.assertEqual(self.reads, ['12', '12'])
        self.assertEqual(self.option.client.postman.type, 'requests')
        self.assertEqual(self.option.client.postman.meta_data['timeout'], 25)
        self.assertEqual(self.option.client.retry_times, 1)
        self.assertEqual(self.backend._chapter_entry.cache_parameters()['maxsize'], 8)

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

    def test_descriptor_close_error_cleans_staging_before_download(self):
        self.target.parent.mkdir(parents=True)
        self.target.write_bytes(b'previous image')
        original_close = os.close
        closed = []

        def close_with_io_error(descriptor):
            # On Linux close can release the descriptor and still report a
            # delayed I/O error. Retrying close could close an unrelated FD.
            original_close(descriptor)
            closed.append(descriptor)
            raise OSError('synthetic close I/O error')

        with patch.object(self.backend.os, 'close', side_effect=close_with_io_error):
            with self.assertRaisesRegex(OSError, 'close I/O error'):
                self.save()
        self.assertEqual(len(closed), 1)
        with self.assertRaises(OSError):
            os.fstat(closed[0])
        self.assertEqual(self.writes, [])
        self.assertEqual(self.target.read_bytes(), b'previous image')
        self.assert_no_staging()

    def test_pages_refreshes_only_requested_chapter_and_keeps_active_snapshot(self):
        other = Photo()
        other.album_id, other.photo_id = '20', '22'
        other.page_arr = ['other.jpg']
        photos = {'12': self.photo, '22': other}

        def get_photo(chapter):
            self.reads.append(chapter)
            return photos[chapter]

        self.client.get_photo_detail = get_photo
        self.backend.pages(10, 12)
        self.backend.pages(20, 22)
        active_snapshot = self.backend.chapter(10, 12)
        replacement = Photo()
        replacement.page_arr = ['replacement.jpg', 'second.jpg']
        photos['12'] = replacement

        self.assertEqual(json.loads(self.backend.pages(10, 12)), replacement.page_arr)
        self.assertIs(self.backend.chapter(20, 22), other)
        self.assertEqual(self.reads, ['12', '22', '12'])
        self.assertEqual(active_snapshot.page_arr, ['first.jpg', 'second.jpg'])
        self.backend.save(10, 12, 0, 'replacement.jpg', str(self.target))
        self.assertEqual(self.target.read_bytes(), b'IMAGE:replacement.jpg')
        with self.assertRaisesRegex(ValueError, '页序发生变化'):
            self.save()
        self.assertEqual(self.target.read_bytes(), b'IMAGE:replacement.jpg')

    def test_refresh_waits_only_for_its_own_chapter(self):
        self.backend.pages(10, 12)
        replacement = Photo()
        replacement.page_arr = ['fresh.jpg']
        other = Photo()
        other.album_id, other.photo_id = '20', '22'
        fetching, finish, waiting = threading.Event(), threading.Event(), threading.Event()

        def get_photo(chapter):
            if chapter == '22':
                return other
            fetching.set()
            if not finish.wait(timeout=3):
                raise TimeoutError('test metadata fetch did not finish')
            return replacement

        def read_same():
            waiting.set()
            return self.backend.chapter(10, 12)

        self.client.get_photo_detail = get_photo
        with ThreadPoolExecutor(max_workers=3) as pool:
            refreshed = pool.submit(self.backend.pages, 10, 12)
            try:
                self.assertTrue(fetching.wait(timeout=2))
                same = pool.submit(read_same)
                self.assertTrue(waiting.wait(timeout=2))
                independent = pool.submit(self.backend.chapter, 20, 22)
                self.assertIs(independent.result(timeout=2), other)
                self.assertFalse(same.done())
            finally:
                finish.set()
            self.assertEqual(json.loads(refreshed.result(timeout=2)), ['fresh.jpg'])
            self.assertIs(same.result(timeout=2), replacement)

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

    def webp_decoder(self, output_factory, dimensions=(2, 3), compress=True):
        factories = {}
        bitmap = SimpleNamespace(compress=Mock(return_value=compress), recycle=Mock())
        allocations = []

        def decode(data, offset, length, options=None):
            if options is not None:
                options.outWidth, options.outHeight = dimensions
                return None
            allocations.append(bitmap)
            return bitmap

        image = SimpleNamespace(
            init=lambda: None,
            register_open=lambda name, factory, accept: factories.update({name: factory}),
            open=lambda stream: stream.read(),
        )
        modules = {
            'PIL': SimpleNamespace(features=SimpleNamespace(check=lambda _: False)),
            'android.graphics': SimpleNamespace(
                Bitmap=SimpleNamespace(CompressFormat=SimpleNamespace(PNG='PNG')),
                BitmapFactory=SimpleNamespace(Options=SimpleNamespace, decodeByteArray=decode)),
            'java.io': SimpleNamespace(ByteArrayOutputStream=output_factory),
        }
        with patch.dict(sys.modules, modules), patch.object(self.backend, 'Image', image):
            self.backend._install_android_webp_decoder()
        # The registered decoder reads the module's Image at call time.
        self.backend.Image = image
        return factories['WEBP'], bitmap, allocations

    def test_webp_stream_allocation_failure_still_recycles_bitmap(self):
        from io import BytesIO
        factory, bitmap, _ = self.webp_decoder(
            Mock(side_effect=MemoryError('synthetic stream allocation failure')))
        with self.assertRaises(MemoryError):
            factory(BytesIO(b'RIFFfixtureWEBP'), '')
        bitmap.recycle.assert_called_once()

    def test_webp_compression_failure_recycles_bitmap_and_closes_stream(self):
        from io import BytesIO
        output = SimpleNamespace(close=Mock())
        factory, bitmap, _ = self.webp_decoder(lambda: output, compress=False)
        with self.assertRaises(ValueError):
            factory(BytesIO(b'RIFFfixtureWEBP'), '')
        bitmap.recycle.assert_called_once()
        output.close.assert_called_once()

    def test_webp_success_and_size_limit_keep_resource_bounds(self):
        from io import BytesIO
        output = SimpleNamespace(close=Mock(), toByteArray=lambda: b'PNG pixels')
        factory, bitmap, allocations = self.webp_decoder(lambda: output)
        self.assertEqual(factory(BytesIO(b'RIFFfixtureWEBP'), ''), b'PNG pixels')
        self.assertEqual(len(allocations), 1)
        bitmap.recycle.assert_called_once()
        output.close.assert_called_once()
        factory, _, allocations = self.webp_decoder(lambda: output, dimensions=(4096, 4097))
        with self.assertRaises(ValueError):
            factory(BytesIO(b'RIFFfixtureWEBP'), '')
        self.assertEqual(allocations, [])


@unittest.skipUnless(os.environ.get('JASMINE_OFFLINE_REAL_DEPENDENCIES') == '1',
                     'Run explicitly in the pinned clean Python environment')
class OfflineImportTest(unittest.TestCase):
    def test_real_sync_client_imports_without_curl_cffi(self):
        self.assertIsNone(importlib.util.find_spec('curl_cffi'))
        import jmcomic
        self.assertEqual(jmcomic.__version__, '2.6.12')
        self.assertIsNone(jmcomic.JmModuleConfig.DEFAULT_CLIENT_CACHE)
        backend = load_backend()
        # Client construction normally reads /setting for cookies. This test
        # checks imports/backend selection only, without a remote-service call.
        with patch.object(jmcomic.JmApiClient, 'ensure_have_cookies'), patch(
                'requests.sessions.Session.request',
                side_effect=AssertionError('network forbidden in import regression')):
            client = backend.client()
        self.assertEqual(type(client.postman).__name__, 'RequestsPostman')
        self.assertIsNone(client.get_cache_dict())
        self.assertIsNone(importlib.util.find_spec('curl_cffi'))


if __name__ == '__main__':
    unittest.main()
