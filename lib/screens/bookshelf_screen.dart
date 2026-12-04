import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:jasmine/basic/comic_seal.dart';
import 'package:jasmine/basic/log.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/basic/navigator.dart';
import 'package:jasmine/basic/offline_downloads.dart';
import 'package:jasmine/basic/ui_action.dart';
import 'package:jasmine/basic/view_log_events.dart';
import 'package:jasmine/configs/content_convert.dart';
import 'package:jasmine/configs/login.dart';
import 'package:jasmine/configs/theme_colors.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'comic_info_screen.dart';
import 'comic_reader_screen.dart';
import 'components/badge.dart';
import 'components/images.dart';
import 'download_album_screen.dart';
import 'downloads_screen.dart';
import 'favorites_screen.dart';
import 'offline_book_reader.dart';
import 'settings_screen.dart';
import 'view_log_screen.dart';

enum _Filter {
  all('全部'),
  favorites('收藏'),
  downloads('已下载');

  const _Filter(this.label);
  final String label;
}

typedef _ShelfBook = ({
  ComicBasic comic,
  OfflineBook? offline,
  DownloadAlbum? legacy,
});
typedef _LocalEdition = ({OfflineBook book, int coverChapter, bool complete});

bool _isSealed(ComicBasic comic) => comic is ComicSimple
    ? comic.sealed || matchComicSealedByRules(comic)
    : currentComicSealTitleWords().any(
        (word) => word.isNotEmpty && comic.name.contains(word),
      );

class BookshelfScreen extends StatefulWidget {
  const BookshelfScreen({super.key, this.onBrowse, this.offline, this.isActive})
    : _offlineOnly = false;

  const BookshelfScreen.offline({super.key, this.offline})
    : onBrowse = null,
      isActive = null,
      _offlineOnly = true;

  final VoidCallback? onBrowse;
  final bool Function()? isActive;
  final OfflineDownloads? offline;
  final bool _offlineOnly;

  @override
  State<BookshelfScreen> createState() => _BookshelfScreenState();
}

class _BookshelfScreenState extends State<BookshelfScreen>
    with AutomaticKeepAliveClientMixin, RouteAware {
  OfflineDownloads get _offline => widget.offline ?? offlineDownloads;
  _Filter _filter = _Filter.all;
  final _favorites = <int, ComicBasic>{};
  var _favoriteOffset = 0, _favoritePage = 0;
  var _favoriteRequest = 0, _downloadRequest = 0, _historyRequest = 0;
  var _loadingFavorites = false, _loadingLocal = true, _loadingLegacy = true;
  var _hasMore = false;
  var _retryFirstPage = true;
  var _favoriteFailed = false, _localFailed = false, _legacyFailed = false;
  var _historyFailed = false;
  var _legacyBooks = <int, DownloadAlbum>{};
  var _localBooks = <int, _LocalEdition>{};
  ({ComicBasic comic, ViewLog log})? _recent;
  ModalRoute<void>? _route;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (widget._offlineOnly) _filter = _Filter.downloads;
    loginEvent.subscribe(_accountChanged);
    favoriteBooksChanged.subscribe(_favoritesChanged);
    viewLogChanged.subscribe(_historyChanged);
    _offline.addListener(_downloadsChanged);
    _downloadsChanged();
    unawaited(_refresh());
  }

  @override
  void didUpdateWidget(BookshelfScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.offline ?? offlineDownloads;
    if (!identical(previous, _offline)) {
      previous.removeListener(_downloadsChanged);
      _offline.addListener(_downloadsChanged);
      _downloadsChanged();
      unawaited(_loadDownloads());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of<void>(context);
    if (identical(_route, route)) return;
    routeObserver.unsubscribe(this);
    _route = route;
    if (route != null) routeObserver.subscribe(this, route);
  }

  @override
  void didPopNext() {
    unawaited(_loadDownloads());
    unawaited(_loadHistory());
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    loginEvent.unsubscribe(_accountChanged);
    favoriteBooksChanged.unsubscribe(_favoritesChanged);
    viewLogChanged.unsubscribe(_historyChanged);
    _offline.removeListener(_downloadsChanged);
    super.dispose();
  }

  void _downloadsChanged() {
    if (!mounted) return;
    final readable = {
      for (final book in _offline.books.values)
        if (book.finished.isNotEmpty)
          book.selection.album.id: (
            book: book,
            coverChapter: book.finished.first,
            complete: book.complete,
          ),
    };
    if (!mapEquals(_localBooks, readable))
      setState(() => _localBooks = readable);
  }

  void _accountChanged(_) {
    if (!mounted) return;
    setState(() {
      _favoriteRequest++;
      _favorites.clear();
      _favoritePage = _favoriteOffset = 0;
      _hasMore = _favoriteFailed = _loadingFavorites = false;
    });
    unawaited(_loadFavorites(reset: true));
  }

  void _favoritesChanged(_) => unawaited(_loadFavorites(reset: true));

  void _historyChanged(_) {
    if (mounted && _route?.isCurrent == true) unawaited(_loadHistory());
  }

  Future<void> _refresh() => Future.wait([
    _loadFavorites(reset: true),
    _loadDownloads(),
    _loadHistory(),
  ]);

  Future<void> _loadFavorites({bool reset = false}) async {
    if (!mounted ||
        widget._offlineOnly ||
        loginStatus != LoginStatus.loginSuccess)
      return;
    if (!reset && (_loadingFavorites || (!_hasMore && !_favoriteFailed)))
      return;
    final request = ++_favoriteRequest;
    final session = sessionRevision;
    final page = reset ? 1 : _favoritePage + 1;
    bool current() =>
        mounted && request == _favoriteRequest && session == sessionRevision;
    setState(() {
      _loadingFavorites = true;
      _favoriteFailed = false;
      _retryFirstPage = reset;
    });
    try {
      final sort = await methods
          .loadProperty('favorites_sort')
          .catchError((Object _) => 'mr');
      if (!current()) return;
      final response = await methods.favorites(
        0,
        page,
        sort == 'mp' ? 'mp' : 'mr',
      );
      if (!current()) return;
      setState(() {
        if (reset) {
          _favorites.clear();
          _favoriteOffset = 0;
        }
        for (final comic in response.list) {
          _favorites[comic.id] = comic;
        }
        _favoritePage = page;
        _favoriteOffset += response.list.length;
        _hasMore = response.list.isNotEmpty && _favoriteOffset < response.total;
      });
    } catch (_) {
      if (current()) setState(() => _favoriteFailed = true);
    } finally {
      if (current()) setState(() => _loadingFavorites = false);
    }
  }

  Future<void> _loadDownloads() async {
    final request = ++_downloadRequest;
    bool current() => mounted && request == _downloadRequest;
    setState(() {
      _loadingLocal = _loadingLegacy = true;
      _localFailed = _legacyFailed = false;
    });
    await Future.wait([
      _offline.init().then<void>(
        (_) {
          if (!current()) return;
          _downloadsChanged();
          setState(() => _loadingLocal = false);
        },
        onError: (Object _, StackTrace __) {
          if (current())
            setState(() {
              _localFailed = true;
              _loadingLocal = false;
            });
        },
      ),
      methods.allDownloads().then<void>(
        (albums) {
          if (current())
            setState(() {
              _legacyBooks = {
                for (final album in albums)
                  if (album.dlStatus == 1) album.id: album,
              };
              _loadingLegacy = false;
            });
        },
        onError: (Object _, StackTrace __) {
          if (current())
            setState(() {
              _legacyFailed = true;
              _loadingLegacy = false;
            });
        },
      ),
    ]);
  }

  Future<void> _loadHistory() async {
    if (widget._offlineOnly) return;
    final request = ++_historyRequest;
    bool current() => mounted && request == _historyRequest;
    try {
      final history = await methods.pageViewLog(1);
      if (!current()) return;
      final comic = history.content.firstOrNull;
      final log = comic == null ? null : await methods.findViewLog(comic.id);
      if (!current()) return;
      setState(() {
        _historyFailed = false;
        _recent =
            comic != null &&
                log != null &&
                log.lastViewChapterId > 0 &&
                !_isSealed(comic)
            ? (comic: comic, log: log)
            : null;
      });
    } catch (_) {
      if (current()) {
        setState(() {
          _recent = null;
          _historyFailed = true;
        });
      }
    }
  }

  List<_ShelfBook> _visibleBooks() {
    final comics = <int, ComicBasic>{};
    if (_filter != _Filter.favorites) {
      for (final edition in _localBooks.values) {
        final album = edition.book.selection.album;
        comics[album.id] = _favorites[album.id] ?? downloadedComic(album);
      }
      for (final album in _legacyBooks.values) {
        comics.putIfAbsent(
          album.id,
          () =>
              _favorites[album.id] ??
              ComicBasic(
                id: album.id,
                author: '',
                description: album.description,
                name: album.name,
                image: '',
              ),
        );
      }
    }
    if (_filter != _Filter.downloads) comics.addAll(_favorites);
    return [
      for (final comic in comics.values)
        (
          comic: comic,
          offline: _localBooks[comic.id]?.book,
          legacy: _legacyBooks[comic.id],
        ),
    ];
  }

  Future<void> _open(Widget page) =>
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

  Future<void> _openBook(_ShelfBook book) => runUiAction(context, () async {
    if (book.offline case final local?) {
      await openOfflineBook(
        context,
        _offline,
        local,
        isActive: widget.isActive,
      );
    } else if (book.legacy case final legacy?) {
      await _open(
        DownloadAlbumScreen(legacy, offlineOnly: widget._offlineOnly),
      );
    } else {
      await _open(ComicInfoScreen(book.comic.id, book.comic));
    }
  });

  Future<void> _resume(ComicBasic comic, ViewLog log) =>
      runUiAction(context, () async {
        final id = log.lastViewChapterId;
        final session = sessionRevision;
        bool canOpen() =>
            mounted &&
            (widget.isActive?.call() ?? true) &&
            session == sessionRevision &&
            ModalRoute.isCurrentOf(context) != false;
        final offline = _offline.books[comic.id];
        if (offline != null && offline.finished.contains(id)) {
          await openOfflineBook(
            context,
            _offline,
            offline,
            resume: log,
            isActive: widget.isActive,
          );
          return;
        }
        final legacy = _legacyBooks[comic.id];
        if (legacy != null) {
          DownloadCreate? downloaded;
          try {
            downloaded = await methods.downloadById(comic.id);
          } catch (_) {
            debugPrient('书架读取旧下载详情失败');
          }
          if (!canOpen()) return;
          if (downloaded != null &&
              (downloaded.chapters.isEmpty
                  ? id == downloaded.album.id
                  : downloaded.chapters.any((chapter) => chapter.id == id))) {
            await openLegacyDownload(context, downloaded, id, log.lastViewPage);
            return;
          }
        }

        AlbumResponse? album;
        try {
          album = await methods.album(comic.id, ignoreViewLog: true);
        } catch (_) {
          debugPrient('书架续读详情加载失败');
        }
        if (!canOpen()) return;
        if (album != null &&
            (album.series.isEmpty
                ? album.id == id
                : album.series.any((chapter) => chapter.id == id))) {
          final readingAlbum = album;
          await _open(
            ComicReaderScreen(
              comic: albumToSimple(album, comic),
              series: album.series,
              chapterId: id,
              initRank: log.lastViewPage,
              loadChapter: (id) => methods.onlineChapter(readingAlbum, id),
            ),
          );
        } else if (offline != null && offline.finished.isNotEmpty) {
          await openOfflineBook(
            context,
            _offline,
            offline,
            resume: log,
            isActive: widget.isActive,
          );
        } else if (legacy != null) {
          await _open(DownloadAlbumScreen(legacy));
        } else {
          await _open(ComicInfoScreen(comic.id, comic));
        }
      });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final books = _visibleBooks();
    final showFavorites = _filter != _Filter.downloads;
    final showDownloads = _filter != _Filter.favorites;
    final loading =
        (showFavorites && _loadingFavorites) ||
        (showDownloads && (_loadingLocal || _loadingLegacy));
    return Scaffold(
      appBar: AppBar(
        title: Text(widget._offlineOnly ? '离线书架' : '书架'),
        actions: [
          IconButton(
            tooltip: '管理下载',
            icon: const Icon(TablerIcons.download),
            onPressed: () => _open(
              DownloadsScreen(
                offline: _offline,
                offlineOnly: widget._offlineOnly,
              ),
            ),
          ),
          if (!widget._offlineOnly)
            IconButton(
              tooltip: '设置',
              icon: const VersionBadged(child: Icon(TablerIcons.settings)),
              onPressed: () async {
                await _open(const SettingsScreen());
                await _loadFavorites(reset: true);
              },
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = (constraints.maxWidth / 118).floor().clamp(1, 8);
              final width =
                  (constraints.maxWidth - 32 - 12 * (columns - 1)) / columns;
              return CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_recent case final recent?)
                            Card(
                              child: ListTile(
                                leading: const Icon(TablerIcons.book),
                                title: CcText(
                                  recent.comic.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  '继续阅读 · 第 ${recent.log.lastViewPage + 1} 页',
                                ),
                                trailing: const Icon(TablerIcons.chevronRight),
                                onTap: () => _resume(recent.comic, recent.log),
                              ),
                            ),
                          if (_historyFailed)
                            TextButton(
                              onPressed: _loadHistory,
                              child: const Text('读取阅读记录失败，重试'),
                            ),
                          if (!widget._offlineOnly)
                            Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                for (final filter in _Filter.values)
                                  ChoiceChip(
                                    label: Text(filter.label),
                                    selected: _filter == filter,
                                    onSelected: (_) =>
                                        setState(() => _filter = filter),
                                  ),
                                TextButton(
                                  onPressed: () => _open(const ViewLogScreen()),
                                  child: const Text('历史'),
                                ),
                                if (_filter == _Filter.favorites &&
                                    loginStatus == LoginStatus.loginSuccess)
                                  TextButton(
                                    onPressed: () async {
                                      await _open(const FavoritesScreen());
                                      await _loadFavorites(reset: true);
                                    },
                                    child: const Text('收藏夹与排序'),
                                  ),
                              ],
                            ),
                          if (showFavorites && _favoriteFailed)
                            TextButton(
                              onPressed: () =>
                                  _loadFavorites(reset: _retryFirstPage),
                              child: const Text('收藏加载失败，重试'),
                            ),
                          if (showDownloads && (_localFailed || _legacyFailed))
                            TextButton(
                              onPressed: _loadDownloads,
                              child: const Text('下载记录加载失败，重试'),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (books.isEmpty && !loading)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(switch (_filter) {
                              _Filter.favorites
                                  when loginStatus !=
                                      LoginStatus.loginSuccess =>
                                '登录后可查看收藏',
                              _Filter.favorites => '还没有收藏',
                              _Filter.downloads => '还没有可离线阅读的漫画',
                              _Filter.all => '书架还是空的',
                            }),
                            if (widget.onBrowse case final browse?)
                              TextButton(
                                onPressed: browse,
                                child: const Text('去浏览'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (books.isNotEmpty)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          mainAxisExtent:
                              width * 4 / 3 +
                              MediaQuery.textScalerOf(context).scale(14) * 3 +
                              8,
                        ),
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final book = books[index];
                          return _bookTile(book, width);
                        }, childCount: books.length),
                      ),
                    ),
                  if (loading ||
                      (showFavorites && _hasMore && !_favoriteFailed))
                    SliverToBoxAdapter(
                      child: Center(
                        child: loading
                            ? const Padding(
                                padding: EdgeInsets.all(16),
                                child: CircularProgressIndicator(),
                              )
                            : TextButton(
                                onPressed: _loadFavorites,
                                child: const Text('加载更多收藏'),
                              ),
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 16)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _bookTile(_ShelfBook book, double width) {
    final comic = book.comic;
    final colors = Theme.of(context).colorScheme;
    final accent = JasmineColors.of(context).download;
    final sealed = _isSealed(comic);
    final height = width * 4 / 3;
    final local = book.offline;
    Widget cover;
    if (sealed) {
      cover = ColoredBox(
        color: colors.surfaceContainer,
        child: const Center(child: Icon(TablerIcons.eyeOff)),
      );
    } else if (local != null) {
      final chapter = local.finished.first;
      cover = _OfflineThumbnail(
        key: ValueKey((local, chapter)),
        downloads: _offline,
        album: comic.id,
        chapter: chapter,
        width: width,
        height: height,
      );
    } else if (widget._offlineOnly) {
      cover = ColoredBox(
        color: colors.surfaceContainer,
        child: const Center(child: Icon(TablerIcons.book)),
      );
    } else {
      cover = JM3x4Cover(comicId: comic.id, width: width, height: height);
    }
    return InkWell(
      key: ValueKey('shelf-${comic.id}'),
      onTap: sealed ? null : () => _openBook(book),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: height,
            width: width,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  cover,
                  if (!sealed && (local != null || book.legacy != null))
                    Positioned(
                      left: 5,
                      bottom: 5,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: accent.background,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 3,
                          ),
                          child: Text(
                            local == null || local.complete ? '已下载' : '部分已下载',
                            style: TextStyle(
                              fontSize: 11,
                              color: accent.foreground,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          CcText(
            comic.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}

class _OfflineThumbnail extends StatefulWidget {
  const _OfflineThumbnail({
    super.key,
    required this.downloads,
    required this.album,
    required this.chapter,
    required this.width,
    required this.height,
  });

  final OfflineDownloads downloads;
  final int album, chapter;
  final double width, height;

  @override
  State<_OfflineThumbnail> createState() => _OfflineThumbnailState();
}

class _OfflineThumbnailState extends State<_OfflineThumbnail> {
  late final _path = widget.downloads.pageFile(
    widget.chapter,
    'jasmine-offline:${widget.album}:${widget.chapter}:0',
  );

  @override
  Widget build(BuildContext context) => pathFutureImage(
    context,
    _path,
    widget.width,
    widget.height,
    maxCacheWidth: 768,
  );
}
