import '../basic/offline_downloads.dart';
import 'comic_reader_screen.dart';
import 'package:jasmine/basic/ui_action.dart';
import 'package:jasmine/basic/log.dart';
import 'dart:async';
import 'package:jasmine/configs/download_ongoing_notification.dart';
import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/configs/theme_colors.dart';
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
  bool _loadingLegacy = true;
  bool _loadingOffline = true;
  bool get _loading => _loadingLegacy || _loadingOffline;
  List<DownloadAlbum> _downloads = [];

  Object? _error;
  StackTrace? _stackTrace;
  Object? _offlineError;
  StackTrace? _offlineStackTrace;
  int _legacyRequestId = 0;
  int _offlineRequestId = 0;

  Future<void> _loadOffline() async {
    if (!mounted) return;
    final requestId = ++_offlineRequestId;
    setState(() {
      _loadingOffline = true;
      _offlineError = null;
    });
    Object? failure;
    StackTrace? failureStack;
    try {
      await _offline.init();
    } catch (error, stack) {
      failure = error;
      failureStack = stack;
    }
    if (!mounted || requestId != _offlineRequestId) return;
    setState(() {
      _loadingOffline = false;
      _offlineError = failure;
      _offlineStackTrace = failureStack;
    });
  }

  Future<void> _loadLegacy() async {
    if (!mounted) return;
    final requestId = ++_legacyRequestId;
    setState(() {
      _loadingLegacy = true;
      _error = null;
    });
    List<DownloadAlbum>? downloads;
    Object? failure;
    StackTrace? failureStack;
    try {
      downloads = await methods.allDownloads();
    } catch (error, stack) {
      failure = error;
      failureStack = stack;
    }
    if (!mounted || requestId != _legacyRequestId) return;
    setState(() {
      _loadingLegacy = false;
      if (downloads != null) _downloads = downloads;
      _error = failure;
      _stackTrace = failureStack;
    });
  }

  @override
  void initState() {
    super.initState();
    unawaited(_loadOffline());
    unawaited(_loadLegacy());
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
            icon: const Icon(TablerIcons.refresh),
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
      await _loadLegacy();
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
    if (_downloads.isEmpty && _offline.books.isEmpty) {
      final hasError = _error != null || _offlineError != null;
      if (_loading && !hasError) {
        return const ContentLoading(label: "加载中");
      }
      if (!_loading && hasError) {
        return ContentError(
          error: _error ?? _offlineError,
          stackTrace: _error != null ? _stackTrace : _offlineStackTrace,
          onRefresh: () async {
            await Future.wait([
              if (_offlineError != null) _loadOffline(),
              if (_error != null) _loadLegacy(),
            ]);
          },
        );
      }
    }
    return _listView();
  }

  Widget _listView() {
    final local = _offline.books.values.toList(growable: false);
    final failures = [
      if (_offlineError != null) (title: '并行下载列表加载失败', retry: _loadOffline),
      if (_error != null) (title: '旧下载列表加载失败', retry: _loadLegacy),
    ];
    return ListView.builder(
      itemCount: failures.length + local.length + _downloads.length,
      itemBuilder: (context, index) {
        if (index < failures.length) {
          return ListTile(
            title: Text(failures[index].title),
            trailing: IconButton(
              tooltip: '重新加载下载列表',
              onPressed: failures[index].retry,
              icon: const Icon(TablerIcons.refresh),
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
    final colors = Theme.of(context).colorScheme;
    final failed = book.state.startsWith('下载失败');
    final statusColor = switch (book.state) {
      '下载中' || '已下载' => JasmineColors.of(context).download.foreground,
      _ when failed => colors.error,
      _ => colors.onSurfaceVariant,
    };
    return ListTile(
      key: ValueKey('offline-${album.id}'),
      title: Text(album.name),
      subtitle: Text(
        '${book.state} · ${book.downloaded} / ${book.total} 张',
        style: TextStyle(color: statusColor),
      ),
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
      trailing: failed
          ? IconButton(
              icon: const Icon(TablerIcons.refreshAlert),
              color: colors.error,
              tooltip: '重试下载',
              onPressed: () =>
                  runUiAction(context, () => _offline.add(book.selection)),
            )
          : null,
      onLongPress: () => runUiAction(context, () async {
        if (await confirmDialog(
          context,
          '删除下载',
          '删除《${album.name}》的离线文件？',
          destructive: true,
        )) {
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
        _loadLegacy();
      },
      icon: const Icon(TablerIcons.fileImport),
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
        _loadLegacy();
      },
      icon: const Icon(TablerIcons.fileExport),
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
