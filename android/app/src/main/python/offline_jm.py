"""Public JM client used by Android's independent offline queue."""
import json
import os
import tempfile
import threading
from functools import lru_cache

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


def client():
    if not hasattr(_local, "client"):
        option = jmcomic.JmOption.default()
        option.client.postman.type = "requests"
        option.client.postman.meta_data["timeout"] = 25
        option.client.retry_times = 1
        _local.client = option.new_jm_client(impl="api")
    return _local.client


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


def chapter(album_id, chapter_id, *, refresh=False):
    _require_integer(album_id, 1)
    _require_integer(chapter_id, 1)
    # lru_cache permits duplicate factory calls on concurrent misses.
    with _chapter_entries_lock:
        entry = _chapter_entry(album_id, chapter_id)
    # Only metadata fetches for this chapter are serialized. Page downloads
    # keep their existing photo object while another request refreshes it.
    with entry.lock:
        if entry.photo is None or refresh:
            photo = client().get_photo_detail(str(chapter_id))
            if int(photo.photo_id) != chapter_id or int(photo.album_id) != album_id:
                raise ValueError("章节和作品编号不匹配")
            entry.photo = photo
        return entry.photo


def pages(album_id, chapter_id):
    photo = chapter(album_id, chapter_id, refresh=True)
    return json.dumps(photo.page_arr)


def save(album_id, chapter_id, index, name, destination):
    _require_integer(index, 0)
    if not isinstance(name, str) or not name:
        raise ValueError("无效的图片名称")
    photo = chapter(album_id, chapter_id)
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
        client().download_by_image_detail(photo[index], image_path)
        with Image.open(image_path) as image:
            image.verify()
        os.replace(image_path, destination)
    finally:
        try:
            os.remove(image_path)
        except FileNotFoundError:
            pass  # os.replace has already committed this invocation's file.
