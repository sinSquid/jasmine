import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'entities.dart';
import 'offline_download_queue.dart';

final offlineDownloads = OfflineDownloads();

class OfflineBook {
  OfflineBook(this.selection);
  DownloadCreate selection;
  final pageCounts = <int, int>{};
  final finished = <int>{};
  int downloaded = 0;
  String state = '等待下载';
  bool get complete => state == '已下载';
  int get total => pageCounts.values.fold(0, (a, b) => a + b);
}

class OfflineDownloads extends ChangeNotifier {
  OfflineDownloads({
    @visibleForTesting bool? isAndroid,
    @visibleForTesting Future<void> Function(Directory)? deleteDirectory,
  }) : _isAndroid = isAndroid ?? Platform.isAndroid,
       _deleteDirectory = deleteDirectory ?? _deleteRecursively;

  static const _native = MethodChannel('methods');
  final bool _isAndroid;
  final Future<void> Function(Directory) _deleteDirectory;

  static Future<void> _deleteRecursively(Directory directory) async {
    await directory.delete(recursive: true);
  }

  final books = <int, OfflineBook>{};
  final _pending = Queue<OfflineBook>();
  final _running = <int>{};
  final _editing = <int>{};
  late Directory _root;
  late OfflineDownloadQueue _queue;
  Future<void>? _ready;
  Timer? _changed;

  Future<void> init() {
    if (!_isAndroid) return Future.value();
    return _ready ??= _init().catchError((Object e) {
      _ready = null;
      throw e;
    });
  }

  Future<void> _init() async {
    final path = await _native.invokeMethod<String>('offlineDownloadDirectory');
    if (path == null || path.isEmpty) throw StateError('无法打开下载目录');
    _root = await Directory(path).create(recursive: true);
    _queue = OfflineDownloadQueue(
      _root,
      (key, tmp) async {
        final parts = jsonDecode(key) as List;
        await _native.invokeMethod('offlineSavePage', {
          'album': parts[0],
          'chapter': parts[1],
          'index': parts[2],
          'name': parts[3],
        });
      },
      onPageCommitted: (job, _) {
        books[job.albumId]!.downloaded++;
        _changed ??= Timer(const Duration(milliseconds: 150), () {
          _changed = null;
          notifyListeners();
        });
      },
    );
    final restored = <int, OfflineBook>{};
    await for (final entry in _root.list(followLinks: false)) {
      if (entry is! Directory) continue;
      final file = File('${entry.path}/selection.json');
      if (!await file.exists()) continue;
      try {
        final selection = DownloadCreate.fromJson(
          jsonDecode(await file.readAsString()),
        );
        if (entry.path != '${_root.path}/${selection.album.id}' ||
            selection.album.id <= 0 ||
            selection.chapters.isEmpty ||
            selection.chapters.any((c) => c.id <= 0))
          continue;
        final book = OfflineBook(selection);
        await _inspect(book);
        restored[selection.album.id] = book;
      } catch (_) {
        // One unreadable record must not hide every other offline book.
        // Leave its files untouched so the record can still be recovered.
        debugPrint('跳过无法读取的离线下载记录');
      }
    }
    books.addAll(restored);
    _pending.addAll(restored.values.where((b) => b.state == '等待下载'));
    _drain();
    notifyListeners();
  }

  Directory _chapter(int album, int chapter) =>
      Directory('${_root.path}/$album/$chapter');

  Future<void> _inspect(OfflineBook book) async {
    final id = book.selection.album.id;
    book.finished.clear();
    book.pageCounts.clear();
    book.downloaded = 0;
    var damaged = false;
    for (final c in book.selection.chapters) {
      final dir = _chapter(id, c.id);
      final plan = File('${dir.path}/pages.json');
      if (!await plan.exists()) {
        if (await dir.exists() &&
            await dir
                .list(followLinks: false)
                .any((file) => file is File && file.path.endsWith('.img')))
          damaged = true;
        continue;
      }
      final List<String> pages;
      try {
        pages = (jsonDecode(await plan.readAsString()) as List).cast<String>();
        if (pages.isEmpty || pages.any((page) => page.isEmpty)) {
          throw const FormatException('Invalid page manifest');
        }
      } catch (_) {
        damaged = true;
        continue;
      }
      book.pageCounts[c.id] = pages.length;
      var count = 0;
      await for (final f in dir.list(followLinks: false)) {
        if (f is! File || !f.path.endsWith('.img')) continue;
        final name = f.uri.pathSegments.last;
        final idx = int.tryParse(name.substring(0, name.length - 4));
        if (idx != null &&
            name == '$idx.img' &&
            idx >= 0 &&
            idx < pages.length &&
            await f.length() > 0)
          count++;
      }
      book.downloaded += count;
      if (count > 0 && count == pages.length) book.finished.add(c.id);
    }
    book.state = damaged
        ? '下载记录损坏，请删除后重下'
        : book.finished.length == book.selection.chapters.length
        ? '已下载'
        : '等待下载';
  }

  Future<void> add(DownloadCreate selection) async {
    await init();
    final id = selection.album.id;
    if (selection.chapters.isEmpty ||
        id <= 0 ||
        selection.chapters.any((c) => c.id <= 0))
      throw ArgumentError('无效的下载章节');
    if (!_editing.add(id)) throw StateError('下载任务正在更新');
    try {
      final existing = books[id];
      if (_running.contains(id) ||
          existing != null && _pending.contains(existing))
        throw StateError('该漫画已在下载队列中');
      final chapters = {
        for (final c in [
          ...?existing?.selection.chapters,
          ...selection.chapters,
        ])
          c.id: c,
      };
      final updated = DownloadCreate(
        album: selection.album,
        chapters: chapters.values.toList(),
      );
      final dir = await Directory('${_root.path}/$id').create(recursive: true);
      final tmp = File('${dir.path}/selection.json.part');
      await tmp.writeAsString(jsonEncode(updated.toJson()), flush: true);
      await tmp.rename('${dir.path}/selection.json');
      final book = existing ?? OfflineBook(updated);
      book.selection = updated;
      books[id] = book;
      await _inspect(book);
      if (book.state == '下载记录损坏，请删除后重下') {
        notifyListeners();
        throw StateError(book.state);
      }
      if (!book.complete) _pending.add(book);
      _drain();
      notifyListeners();
    } finally {
      _editing.remove(id);
    }
  }

  void _drain() {
    while (_running.length < 2 && _pending.isNotEmpty) {
      final book = _pending.removeFirst();
      _running.add(book.selection.album.id);
      unawaited(_run(book));
    }
  }

  Future<void> _run(OfflineBook book) async {
    final album = book.selection.album.id;
    try {
      book.state = '下载中';
      notifyListeners();
      for (final c in book.selection.chapters) {
        if (book.finished.contains(c.id)) continue;
        final raw = await _native.invokeMethod<String>('offlineChapterPages', {
          'album': album,
          'chapter': c.id,
        });
        final names = (jsonDecode(raw!) as List).cast<String>();
        final keys = [
          for (var i = 0; i < names.length; i++)
            jsonEncode([album, c.id, i, names[i]]),
        ];
        // Existing progress belongs to the saved manifest, not to a newly
        // fetched revision which the queue may reject.
        book.pageCounts.putIfAbsent(c.id, () => keys.length);
        await _queue.enqueue(OfflineChapterJob(album, c.id, keys));
        book.finished.add(c.id);
      }
      book.state = '已下载';
    } on OfflineChapterPlanError {
      book.state = '下载页序已变化，请删除后重下';
    } catch (_) {
      book.state = '下载失败，可重试';
    } finally {
      _running.remove(album);
      notifyListeners();
      _drain();
    }
  }

  Future<void> remove(OfflineBook book) async {
    final id = book.selection.album.id;
    if (!identical(books[id], book)) {
      throw StateError('下载记录已更新，请重新选择');
    }
    if (_running.contains(id) || !_editing.add(id))
      throw StateError('请等待当前下载结束');
    try {
      _pending.remove(book);
      await _deleteDirectory(Directory('${_root.path}/$id'));
      books.remove(id);
      notifyListeners();
    } catch (_) {
      // Deletion may already have removed some files. Do not silently resume
      // a task the user tried to remove; expose an explicit retry instead.
      try {
        await _inspect(book);
      } catch (_) {
        // If the remaining files cannot be inspected, do not advertise stale
        // chapters or a stale completed-page count as safe to read.
        book.finished.clear();
        book.pageCounts.clear();
        book.downloaded = 0;
        book.state = '下载失败，可重试';
      }
      if (book.state != '下载记录损坏，请删除后重下') {
        book.state = '下载失败，可重试';
      }
      notifyListeners();
      rethrow;
    } finally {
      _editing.remove(id);
    }
  }

  Future<ChapterResponse> chapter(OfflineBook book, int id) async {
    if (!identical(books[book.selection.album.id], book)) {
      throw StateError('下载记录已更新，请重新打开');
    }
    if (!book.finished.contains(id)) throw StateError('此章尚未下载完成');
    final album = book.selection.album;
    final c = book.selection.chapters.firstWhere((c) => c.id == id);
    return ChapterResponse(
      id: id,
      series: series(book),
      tags: album.tags.join(' / '),
      name: c.name,
      images: [
        for (var i = 0; i < book.pageCounts[id]!; i++)
          'jasmine-offline:${album.id}:$id:$i',
      ],
      seriesId: album.id,
      isFavorite: false,
      liked: false,
    );
  }

  List<Series> series(OfflineBook book) => [
    for (final c in book.selection.chapters)
      if (book.finished.contains(c.id))
        Series(id: c.id, name: c.name, sort: c.sort),
  ];

  Future<String> pageFile(int id, String key) async {
    await init();
    final parts = key.split(':');
    if (parts.length != 4 || parts.first != 'jasmine-offline')
      throw StateError('无效的离线页');
    final album = int.tryParse(parts[1]),
        chapter = int.tryParse(parts[2]),
        index = int.tryParse(parts[3]);
    final book = books[album];
    if (book == null ||
        chapter != id ||
        !book.finished.contains(id) ||
        index == null ||
        index < 0 ||
        index >= (book.pageCounts[id] ?? 0))
      throw StateError('离线页不存在');
    final file = File('${_chapter(album!, id).path}/$index.img');
    if (!await file.exists()) throw StateError('离线文件不存在');
    return file.path;
  }

  @override
  void dispose() {
    _changed?.cancel();
    super.dispose();
  }
}
