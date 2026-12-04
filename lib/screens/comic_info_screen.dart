import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/basic/commons.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/basic/navigator.dart';
import 'package:jasmine/configs/content_convert.dart';
import 'package:jasmine/configs/login.dart';
import 'package:jasmine/configs/pager_cover_rate.dart';
import 'package:jasmine/configs/theme_colors.dart';
import 'package:jasmine/screens/comic_search_screen.dart';
import 'package:jasmine/screens/components/comic_info_card.dart';
import 'package:jasmine/screens/components/comic_list.dart';
import 'package:jasmine/screens/components/item_builder.dart';

import '../configs/ignore_view_log.dart';
import 'comic_download_screen.dart';
import 'comic_reader_screen.dart';
import 'components/comic_comments_list.dart';
import 'components/continue_read_button.dart';
import 'components/my_flat_button.dart';
import 'components/right_click_pop.dart';

class ComicInfoScreen extends StatefulWidget {
  final int comicId;
  final ComicBasic? simple;
  final PagerCoverRate summaryCoverRate;

  const ComicInfoScreen(
    this.comicId,
    this.simple, {
    Key? key,
    this.summaryCoverRate = PagerCoverRate.rate3x4,
  }) : super(key: key);

  @override
  State<StatefulWidget> createState() => _ComicInfoScreenState();
}

class _ComicInfoScreenState extends State<ComicInfoScreen> with RouteAware {
  var _favouriteLoading = false;
  var _tabIndex = 0;
  late Future<AlbumResponse> _albumFuture = _loadAlbum();
  late Future<ViewLog?> _viewFuture = _loadViewLog();

  Future<AlbumResponse> _loadAlbum() {
    final future = methods.album(
      widget.comicId,
      ignoreViewLog: currentIgnoreVewLog(),
    );
    // A retry may fail before the next frame subscribes its FutureBuilders.
    future.ignore();
    return future;
  }

  Future<ViewLog?> _loadViewLog() {
    final future = methods.findViewLog(widget.comicId);
    // Other tabs do not mount the continue-reading FutureBuilder.
    future.ignore();
    return future;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    routeObserver.subscribe(this, ModalRoute.of(context)!);
  }

  @override
  void didPopNext() {
    setState(() {
      _viewFuture = _loadViewLog();
    });
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return rightClickPop(child: buildScreen(context), context: context);
  }

  Widget buildScreen(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accents = JasmineColors.of(context);
    final albumFuture = _albumFuture;
    return Scaffold(
      appBar: AppBar(
        title: widget.simple != null
            ? CcText(widget.simple?.name ?? "")
            : FutureBuilder(
                future: albumFuture,
                builder:
                    (
                      BuildContext context,
                      AsyncSnapshot<AlbumResponse> snapshot,
                    ) {
                      if (snapshot.connectionState != ConnectionState.done ||
                          snapshot.hasError) {
                        return const Text("");
                      }
                      return CcText(snapshot.requireData.name);
                    },
              ), //
        actions: [
          FutureBuilder(
            future: albumFuture,
            builder:
                (BuildContext context, AsyncSnapshot<AlbumResponse> snapshot) {
                  if (snapshot.connectionState != ConnectionState.done ||
                      snapshot.hasError) {
                    return Container();
                  }
                  return IconButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (BuildContext context) {
                            return ComicDownloadScreen(snapshot.requireData);
                          },
                        ),
                      );
                    },
                    tooltip: '下载',
                    color: accents.download.foreground,
                    icon: const Icon(TablerIcons.download),
                  );
                },
          ),
          FutureBuilder(
            future: albumFuture,
            builder:
                (BuildContext context, AsyncSnapshot<AlbumResponse> snapshot) {
                  if (snapshot.hasError ||
                      snapshot.connectionState != ConnectionState.done) {
                    return Container();
                  }
                  if (_favouriteLoading) {
                    return IconButton(
                      onPressed: () {},
                      icon: const Icon(TablerIcons.loader2),
                    );
                  }
                  return IconButton(
                    tooltip: snapshot.requireData.isFavorite ? '取消收藏' : '收藏',
                    color: snapshot.requireData.isFavorite
                        ? accents.favorite.foreground
                        : colors.onSurfaceVariant,
                    onPressed: () {
                      _changeFavourite(snapshot.requireData);
                    },
                    icon: Icon(
                      snapshot.requireData.isFavorite
                          ? TablerIcons.bookmarkFilled
                          : TablerIcons.bookmark,
                    ),
                  );
                },
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            widget.simple != null
                ? FutureBuilder(
                    future: albumFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.done &&
                          snapshot.hasData) {
                        return const SizedBox.shrink();
                      }
                      return ComicInfoCard(
                        widget.simple!,
                        link: true,
                        coverRate: widget.summaryCoverRate,
                      );
                    },
                  )
                : Container(),
            ItemBuilder(
              key: ObjectKey(albumFuture),
              future: albumFuture,
              onRefresh: () async {
                if (!mounted || !identical(_albumFuture, albumFuture)) return;
                setState(() {
                  _albumFuture = _loadAlbum();
                });
              },
              successBuilder:
                  (
                    BuildContext context,
                    AsyncSnapshot<AlbumResponse> snapshot,
                  ) {
                    AlbumResponse album = snapshot.requireData;

                    var _tabs = <Widget>[
                      Tab(text: '章节 (${album.series.length})'),
                      Tab(text: '评论 (${album.commentTotal})'),
                      Tab(text: '推荐 (${album.relatedList.length})'),
                    ];

                    final _views = [
                      _ComicSerials(
                        albumToSimple(album, widget.simple),
                        album,
                        _viewFuture,
                      ),
                      ComicCommentsList(mode: "manhua", aid: widget.comicId),
                      _ComicRelatedList(album.relatedList),
                    ];

                    return Column(
                      mainAxisAlignment: MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ComicInfoCard(
                          albumToSimple(album, widget.simple),
                          link: true,
                        ),
                        _buildTags(album.tags),
                        ...(album.description.isEmpty
                            ? []
                            : [
                                const Divider(),
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  child: SelectableText(album.description),
                                ),
                              ]),
                        const Divider(),
                        DefaultTabController(
                          length: _tabs.length,
                          child: Column(
                            children: [
                              Container(
                                height: 40,
                                color: colors.surface,
                                child: TabBar(
                                  tabs: _tabs,
                                  onTap: (val) async {
                                    setState(() {
                                      _tabIndex = val;
                                    });
                                  },
                                ),
                              ),
                              SafeArea(
                                top: false,
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 46),
                                  child: _views[_tabIndex],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTags(List<String> tags) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return Container(
          width: constraints.maxWidth,
          padding: const EdgeInsets.all(10),
          child: Wrap(
            children: tags.map((e) {
              return InkWell(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (BuildContext context) {
                        return ComicSearchScreen(initKeywords: e);
                      },
                    ),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.only(
                    left: 10,
                    right: 10,
                    top: 3,
                    bottom: 3,
                  ),
                  margin: const EdgeInsets.only(
                    left: 5,
                    right: 5,
                    top: 3,
                    bottom: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    border: Border.all(
                      style: BorderStyle.solid,
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    borderRadius: const BorderRadius.all(Radius.circular(30)),
                  ),
                  child: CcText(
                    e,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                    strutStyle: const StrutStyle(height: 1.4),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      },
    );
  }

  Future _changeFavourite(AlbumResponse data) async {
    if (_favouriteLoading) return;
    final revision = sessionRevision;
    setState(() {
      _favouriteLoading = true;
    });
    try {
      await methods.setFavorite(data.id);
      if (revision != sessionRevision) return;
      favoriteBooksChanged.broadcast();
      if (!mounted) return;
      setState(() {
        data.isFavorite = !data.isFavorite;
      });
      defaultToast(context, data.isFavorite ? "收藏成功" : "已取消收藏");
      if (data.isFavorite && favData.isNotEmpty) {
        var v = await chooseMapDialog<int>(
          context,
          title: "移动到资料夹",
          values: favoriteFolderChoices(defaultLabel: '默认 / 不移动'),
        );
        if (mounted && revision == sessionRevision && v != null && v != 0) {
          await methods.comicFavoriteFolderMove(data.id, v);
        }
        if (mounted && v != null && v != 0) defaultToast(context, "移动成功");
      }
    } catch (e) {
      if (mounted) defaultToast(context, "收藏操作失败");
    } finally {
      if (mounted) {
        setState(() {
          _favouriteLoading = false;
        });
      }
    }
  }
}

class _ComicSerials extends StatefulWidget {
  final ComicBasic comicSimple;
  final AlbumResponse album;
  final Future<ViewLog?> viewFuture;

  const _ComicSerials(this.comicSimple, this.album, this.viewFuture);

  @override
  State<StatefulWidget> createState() => _ComicSerialsState();
}

class _ComicSerialsState extends State<_ComicSerials> {
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(height: 20),
        ContinueReadButton(
          viewFuture: widget.viewFuture,
          album: widget.album,
          onChoose: _onChoose,
        ),
        widget.album.series.isEmpty ? _buildOneButton() : _buildSeries(),
      ],
    );
  }

  Widget _buildOneButton() {
    return MyFlatButton(
      title: "开始阅读",
      onPressed: () {
        _push(
          widget.comicSimple,
          widget.album.series,
          widget.comicSimple.id,
          0,
        );
      },
    );
  }

  Widget _buildSeries() {
    return _buildSeriesWrap();
  }

  Widget _buildSeriesWrap() {
    return Container(
      padding: const EdgeInsets.all(10),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        alignment: WrapAlignment.spaceAround,
        children: widget.album.series.map((e) {
          return MaterialButton(
            elevation:
                Theme.of(context).colorScheme.brightness == Brightness.light
                ? 1
                : 0,
            focusElevation: 0,
            onPressed: () {
              _push(widget.comicSimple, widget.album.series, e.id, 0);
            },
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: CcBuilder(
              (context) => Text(
                e.sort + (e.name == "" ? "" : (" - ${ccConvert(e.name)}")),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSeriesList() {
    return Container(
      padding: const EdgeInsets.all(10),
      child: Column(
        children: widget.album.series.map((e) {
          return MaterialButton(
            elevation:
                Theme.of(context).colorScheme.brightness == Brightness.light
                ? 1
                : 0,
            focusElevation: 0,
            onPressed: () {
              _push(widget.comicSimple, widget.album.series, e.id, 0);
            },
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: CcBuilder(
              (context) => Text(
                e.sort + (e.name == "" ? "" : (" - ${ccConvert(e.name)}")),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  void _push(
    ComicBasic comic,
    List<Series> series,
    int seriesId,
    int initRank,
  ) {
    final album = widget.album;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ComicReaderScreen(
          comic: comic,
          series: series,
          chapterId: seriesId,
          initRank: initRank,
          loadChapter: (id) => methods.onlineChapter(album, id),
        ),
      ),
    );
  }

  void _onChoose(int epOrder, int pictureRank) {
    _push(widget.comicSimple, widget.album.series, epOrder, pictureRank);
  }
}

class _ComicRelatedList extends StatefulWidget {
  final List<ComicBasic> relatedList;

  const _ComicRelatedList(this.relatedList);

  @override
  State<StatefulWidget> createState() => _ComicRelatedListState();
}

class _ComicRelatedListState extends State<_ComicRelatedList>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ComicList(data: widget.relatedList, inScroll: true);
  }
}
