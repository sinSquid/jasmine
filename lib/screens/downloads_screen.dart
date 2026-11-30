import '../basic/offline_downloads.dart';
import 'comic_reader_screen.dart';
import 'package:jasmine/basic/ui_action.dart';
import 'package:jasmine/basic/log.dart';
import 'dart:async';
import 'package:jasmine/configs/download_ongoing_notification.dart';
import 'package:flutter/material.dart';
import 'package:jasmine/basic/commons.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/configs/download_thread_count.dart';
import 'package:jasmine/screens/components/content_loading.dart';
import 'package:jasmine/screens/download_import_screen.dart';

import 'components/comic_download_card.dart';
import 'components/images.dart';
import 'components/content_error.dart';
import 'components/right_click_pop.dart';
import 'download_album_screen.dart';
import 'downloads_exports_screen.dart';

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({Key? key, this.offline}) : super(key: key);

  final OfflineDownloads? offline;

  @override
  State<StatefulWidget> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  OfflineDownloads get _offline => widget.offline ?? offlineDownloads;
  bool _loading = true;
  List<DownloadAlbum> _downloads = [];

  Object? _error;
  StackTrace? _stackTrace;
  Object? _offlineError;
  StackTrace? _offlineStackTrace;
  int _requestId = 0;

  Future<void> _load() async {
    if (!mounted) return;
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
      _offlineError = null;
    });
    // Neither storage source should prevent the other library from opening.
    await Future.wait([
      () async {
        try {
          await _offline.init();
        } catch (e, st) {
          if (!mounted || requestId != _requestId) return;
          _offlineError = e;
          _offlineStackTrace = st;
        }
      }(),
      () async {
        try {
          final downloads = await methods.allDownloads();
          if (!mounted || requestId != _requestId) return;
          _downloads = downloads;
        } catch (e, st) {
          if (!mounted || requestId != _requestId) return;
          _error = e;
          _stackTrace = st;
        }
      }(),
    ]);
    if (mounted && requestId == _requestId) {
      setState(() => _loading = false);
    }
  }

  @override
  void initState() {
    _load();
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return rightClickPop(child: buildScreen(context), context: context);
  }

  Widget buildScreen(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("下载"),
        actions: [
          threadCountButton(),
          exportButton(),
          importButton(),
          IconButton(
            onPressed: _mutating
                ? null
                : () => _mutate(methods.renewAllDownloads),
            icon: const Icon(Icons.autorenew),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _offline,
        builder: (context, _) => _body(),
      ),
    );
  }

  bool _mutating = false;

  Future<void> _mutate(Future<dynamic> Function() action) async {
    if (!mounted || _mutating) return;
    setState(() {
      _mutating = true;
    });
    try {
      await action();
      unawaited(syncDownloadOngoingNotification());
      await _load();
    } catch (_) {
      if (mounted) defaultToast(context, '下载操作失败，请重试');
    } finally {
      if (mounted)
        setState(() {
          _mutating = false;
        });
    }
  }

  Widget _body() {
    if (_loading && _downloads.isEmpty && _offline.books.isEmpty) {
      return const ContentLoading(label: "加载中");
    }
    // if (_loading) 可以加个浮层, 极为短暂, 性价比比较低
    if ((_error != null || _offlineError != null) &&
        _downloads.isEmpty &&
        _offline.books.isEmpty) {
      return ContentError(
        error: _error ?? _offlineError,
        stackTrace: _error != null ? _stackTrace : _offlineStackTrace,
        onRefresh: _load,
      );
    }
    return _listView();
  }

  Widget _listView() {
    final local = _offline.books.values.toList(growable: false);
    final failures = [
      if (_offlineError != null) '并行下载列表加载失败',
      if (_error != null) '旧下载列表加载失败',
    ];
    return ListView.builder(
      itemCount: failures.length + local.length + _downloads.length,
      itemBuilder: (context, index) {
        if (index < failures.length) {
          return ListTile(
            title: Text(failures[index]),
            trailing: IconButton(
              tooltip: '重新加载下载列表',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          );
        }
        index -= failures.length;
        if (index < local.length) return _offlineTile(local[index]);
        final e = _downloads[index - local.length];
        return GestureDetector(
          key: Key("DOWNLOAD:${e.id}"),
          onTap: () {
            if (e.dlStatus == 3) {
              return;
            }
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (BuildContext context) {
                  return DownloadAlbumScreen(e);
                },
              ),
            );
          },
          onLongPress: () async {
            String? action = await chooseListDialog(
              context,
              values: ["删除"],
              title: "请选择",
            );
            if (action != null && action == "删除") {
              await _mutate(() => methods.deleteDownload(e.id));
            }
          },
          child: ComicDownloadCard(e),
        );
      },
    );
  }

  Widget _offlineTile(OfflineBook book) {
    final album = book.selection.album;
    return ListTile(
      key: ValueKey('offline-${album.id}'),
      title: Text(album.name),
      subtitle: Text('${book.state} · ${book.downloaded} / ${book.total} 张'),
      onTap: book.finished.isEmpty
          ? null
          : () => runUiAction(context, () async {
              final chapters = book.selection.chapters
                  .where((c) => book.finished.contains(c.id))
                  .toList();
              if (chapters.isEmpty) throw StateError('此漫画暂无已完成章节');
              final selected = chapters.length == 1
                  ? chapters.first
                  : await showDialog<DownloadCreateChapter>(
                      context: context,
                      builder: (ctx) => SimpleDialog(
                        title: const Text('选择章节'),
                        children: [
                          for (final c in chapters)
                            SimpleDialogOption(
                              onPressed: () => Navigator.pop(ctx, c),
                              child: Text(
                                c.name.isEmpty ? '第 ${c.sort} 章' : c.name,
                              ),
                            ),
                        ],
                      ),
                    );
              if (selected == null || !mounted) return;
              ViewLog? log;
              try {
                log = await methods.findViewLog(album.id);
              } catch (_) {
                // Progress is optional; a legacy database failure must not
                // prevent reading files owned by the independent queue.
                debugPrient('离线阅读进度读取失败，从头打开');
              }
              if (!mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ComicReaderScreen(
                    comic: ComicBasic(
                      id: album.id,
                      author: album.author.join(' / '),
                      description: album.description,
                      name: album.name,
                      image: '',
                    ),
                    series: _offline.series(book),
                    chapterId: selected.id,
                    initRank: log?.lastViewChapterId == selected.id
                        ? log!.lastViewPage
                        : 0,
                    loadChapter: (id) => _offline.chapter(book, id),
                  ),
                ),
              );
            }),
      trailing: book.state.startsWith('下载失败')
          ? IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: '重试下载',
              onPressed: () =>
                  runUiAction(context, () => _offline.add(book.selection)),
            )
          : null,
      onLongPress: () => runUiAction(context, () async {
        if (await confirmDialog(context, '删除下载', '删除《${album.name}》的离线文件？')) {
          await _offline.remove(book);
          evictOfflineBookImages(
            album.id,
            book.selection.chapters.map((c) => c.id),
          );
        }
      }),
    );
  }

  Widget importButton() {
    return IconButton(
      onPressed: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const DownloadImportScreen()),
        );
        _load();
      },
      icon: const Icon(Icons.drive_folder_upload),
    );
  }

  Widget exportButton() {
    return IconButton(
      onPressed: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => const DownloadsExportScreen(),
          ),
        );
        _load();
      },
      icon: const Icon(Icons.sim_card_download_outlined),
    );
  }

  Widget threadCountButton() {
    return MaterialButton(
      onPressed: () => runUiAction(context, () async {
        await chooseDownloadThread(context);
        if (mounted) setState(() {});
      }),
      minWidth: 0,
      child: Tooltip(
        message: '仅调整旧下载任务；多本并行下载固定每本 2 图',
        child: Text("$downloadThreadCount图并发"),
      ),
    );
  }
}
