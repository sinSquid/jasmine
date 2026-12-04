"""Public JM client used by Android's independent offline queue."""
import hashlib
import json
import os
import shutil
import tempfile
import threading
from concurrent.futures import Future
from functools import lru_cache
from urllib.parse import urlsplit

import jmcomic
from PIL import Image

jmcomic.JmModuleConfig.FLAG_ENABLE_JM_LOG = False
_local = threading.local()
_chapter_entries_lock = threading.Lock()


def _install_android_webp_decoder():
    # Chaquopy's Pillow 11 wheel does not ship libwebp. Register only this
    # missing image format; the JM client still owns all page transformations.
    from PIL import features
    if features.check("webp"):
        return
    from android.graphics import Bitmap, BitmapFactory
    from java.io import ByteArrayOutputStream
    from io import BytesIO

    def open_webp(stream, filename):
        data = stream.read()
        options = BitmapFactory.Options()
        options.inJustDecodeBounds = True
        BitmapFactory.decodeByteArray(data, 0, len(data), options)
        if options.outWidth <= 0 or options.outHeight <= 0 or options.outWidth * options.outHeight > 16777216:
            raise ValueError("WebP 图片尺寸无效或超过 16M 像素")
        bitmap = BitmapFactory.decodeByteArray(data, 0, len(data))
        if bitmap is None:
            raise ValueError("无法解码 WebP 图片")
        output = None
        try:
            output = ByteArrayOutputStream()
            if not bitmap.compress(Bitmap.CompressFormat.PNG, 100, output):
                raise ValueError("无法读取 WebP 像素")
            return Image.open(BytesIO(bytes(output.toByteArray())))
        finally:
            bitmap.recycle()
            if output is not None:
                output.close()

    Image.init()
    Image.register_open("WEBP", open_webp,
                        lambda p: p.startswith(b"RIFF") and p[8:12] == b"WEBP")


import sys
if hasattr(sys, "getandroidapilevel") or "chaquopy" in sys.modules or "java" in sys.modules:
    _install_android_webp_decoder()


def _new_client(proxy="", *, reading=False):
    option = jmcomic.JmOption.default()
    option.client.postman.type = "requests"
    option.client.postman.meta_data["timeout"] = (4, 12) if reading else 25
    if proxy:
        # Ignore Requests' environment-proxy discovery for these calls. An
        # explicit application proxy still supplies both protocol routes.
        option.client.postman.meta_data["proxies"] = {
            "http": proxy, "https": proxy, "no_proxy": "*",
        }
    option.client.retry_times = 1
    return option.new_jm_client(impl="api")


def client():
    if not hasattr(_local, "client"):
        _local.client = _new_client()
    return _local.client


def _reader_proxy(proxy):
    if not isinstance(proxy, str):
        raise ValueError("阅读代理配置无效")
    proxy = proxy.strip()
    if not proxy:
        return ""
    try:
        parsed = urlsplit(proxy)
        if (parsed.scheme in ("http", "https", "socks5", "socks5h") and
                parsed.hostname and parsed.port != 0 and not parsed.query and
                not parsed.fragment and parsed.path in ("", "/") and
                not any(character.isspace() for character in proxy)):
            return parsed._replace(path="").geturl()
    except ValueError:
        pass  # The parser error may contain credentials from the input.
    raise ValueError("阅读代理配置无效")


def _request_client(reader_proxy):
    if reader_proxy is None:
        return client()
    if getattr(_local, "reader_proxy", None) != reader_proxy:
        _local.reader_client = _new_client(reader_proxy, reading=True)
        _local.reader_proxy = reader_proxy
    return _local.reader_client


def _require_integer(value, minimum):
    if type(value) is not int or value < minimum:
        raise ValueError("无效的作品、章节或页序")


class _ChapterEntry:
    def __init__(self):
        self.lock = threading.Lock()
        self.photo = None


@lru_cache(maxsize=8, typed=True)
def _chapter_entry(album_id, chapter_id):
    return _ChapterEntry()


@lru_cache(maxsize=8, typed=True)
def _reader_chapter_entry(album_id, chapter_id, proxy):
    return _ChapterEntry()


def chapter(album_id, chapter_id, *, refresh=False, reader_proxy=None):
    _require_integer(album_id, 1)
    _require_integer(chapter_id, 1)
    # lru_cache permits duplicate factory calls on concurrent misses.
    with _chapter_entries_lock:
        entry = (_chapter_entry(album_id, chapter_id) if reader_proxy is None else
                 _reader_chapter_entry(album_id, chapter_id, reader_proxy))
    # Only metadata fetches for this chapter are serialized. Page downloads
    # keep their existing photo object while another request refreshes it.
    with entry.lock:
        if entry.photo is None or refresh:
            photo = _request_client(reader_proxy).get_photo_detail(str(chapter_id))
            if int(photo.photo_id) != chapter_id or int(photo.album_id) != album_id:
                raise ValueError("章节和作品编号不匹配")
            entry.photo = photo
        return entry.photo


def pages(album_id, chapter_id):
    photo = chapter(album_id, chapter_id, refresh=True)
    return json.dumps(photo.page_arr)


def reader_pages(album_id, chapter_id, proxy):
    photo = chapter(album_id, chapter_id, refresh=True, reader_proxy=_reader_proxy(proxy))
    return json.dumps(photo.page_arr)


def save(album_id, chapter_id, index, name, destination, *, reader_proxy=None):
    _require_integer(index, 0)
    if not isinstance(name, str) or not name:
        raise ValueError("无效的图片名称")
    photo = chapter(album_id, chapter_id, reader_proxy=reader_proxy)
    if not 0 <= index < len(photo) or photo.page_arr[index] != name:
        raise ValueError("章节页序发生变化")
    directory = os.path.dirname(destination)
    os.makedirs(directory, exist_ok=True)
    # Each invocation owns its staging file. A failed concurrent request must
    # never delete another request's image or replace a previously valid page.
    descriptor, image_path = tempfile.mkstemp(
        prefix=".jm-page-", suffix=".png", dir=directory)
    try:
        os.close(descriptor)
        _request_client(reader_proxy).download_by_image_detail(photo[index], image_path)
        with Image.open(image_path) as image:
            image.verify()
        os.replace(image_path, destination)
    finally:
        try:
            os.remove(image_path)
        except FileNotFoundError:
            pass  # os.replace has already committed this invocation's file.


_reader_lock = threading.Lock()
_reader_pending = {}
_reader_staging = set()
_reader_stage_prefix = ".reader-page-"
_reader_limit = 256 * 1024 * 1024
_reader_entry_limit = 256


def _reader_path(root, album, chapter_id, index, name):
    digest = hashlib.sha256(json.dumps([album, chapter_id, index, name]).encode()).hexdigest()
    return os.path.join(root, digest + ".img")


def _reader_entries(root):
    entries = []
    if os.path.isdir(root):
        with os.scandir(root) as directory:
            for item in directory:
                try:
                    if item.name.endswith(".img") and item.is_file(follow_symlinks=False):
                        stat = item.stat(follow_symlinks=False)
                        entries.append((stat.st_mtime_ns, stat.st_size, item.path))
                    elif (item.name.startswith(_reader_stage_prefix) and
                          item.path not in _reader_staging and item.is_dir(follow_symlinks=False)):
                        shutil.rmtree(item.path)
                except FileNotFoundError:
                    pass  # Android may remove a cache entry concurrently.
    return entries


@lru_cache(maxsize=2)
def _sweep_reader_root(root):
    _reader_entries(root)


def _remove_reader_entry(path):
    try:
        os.remove(path)
    except FileNotFoundError:
        pass


def _commit_reader_file(root, staged, path):
    size = os.path.getsize(staged)
    if size > _reader_limit:
        raise ValueError("图片超过阅读缓存上限")
    entries = sorted(_reader_entries(root))
    total = size + sum(entry[1] for entry in entries)
    for removed, (_, old_size, old_path) in enumerate(entries):
        if total <= _reader_limit and len(entries) - removed < _reader_entry_limit:
            break
        _remove_reader_entry(old_path)
        total -= old_size
    os.replace(staged, path)


def reader_file(root, album, chapter_id, index, name, proxy=""):
    proxy = _reader_proxy(proxy)
    root = os.path.abspath(root)
    path = _reader_path(root, album, chapter_id, index, name)
    with _reader_lock:
        os.makedirs(root, exist_ok=True)
        _sweep_reader_root(root)
        if os.path.isfile(path):
            try:
                os.utime(path, None)
                return path
            except FileNotFoundError:
                pass
        pending = _reader_pending.get(path)
        if pending is None or pending[0] != proxy:
            stage = tempfile.TemporaryDirectory(prefix=_reader_stage_prefix, dir=root)
            _reader_staging.add(stage.name)
            future = Future()
            pending = _reader_pending[path] = (proxy, future)
        else:
            stage = None
            _, future = pending
    if stage is None:
        return future.result()
    try:
        with stage as staging:
            staged = os.path.join(staging, "page")
            save(album, chapter_id, index, name, staged, reader_proxy=proxy)
            with _reader_lock:
                if _reader_pending.get(path) is not pending:
                    raise ValueError("阅读缓存已清理，请重试")
                _commit_reader_file(root, staged, path)
        future.set_result(path)
        return path
    except BaseException as error:
        future.set_exception(error)
        raise
    finally:
        with _reader_lock:
            _reader_staging.discard(stage.name)
            if _reader_pending.get(path) is pending:
                del _reader_pending[path]


def delete_reader_file(root, album, chapter_id, index, name):
    path = _reader_path(os.path.abspath(root), album, chapter_id, index, name)
    with _reader_lock:
        _reader_pending.pop(path, None)
        _remove_reader_entry(path)


def clear_reader_files(root):
    root = os.path.abspath(root)
    with _reader_lock:
        for path in list(_reader_pending):
            if os.path.dirname(path) == root:
                del _reader_pending[path]
        for _, _, path in _reader_entries(root):
            _remove_reader_entry(path)
