import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/basic/entities.dart';
import 'package:jasmine/configs/content_convert.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/screens/components/comic_download_card.dart';
import 'package:jasmine/screens/components/item_builder.dart';
import 'package:jasmine/screens/components/my_flat_button.dart';

import 'comic_info_screen.dart';
import 'comic_reader_screen.dart';
import 'offline_book_reader.dart';
import 'comic_search_screen.dart';
import 'components/right_click_pop.dart';

class DownloadAlbumScreen extends StatefulWidget {
  final DownloadAlbum album;
  final bool offlineOnly;

  const DownloadAlbumScreen(this.album, {Key? key, this.offlineOnly = false})
    : super(key: key);

  @override
  State<StatefulWidget> createState() => _DownloadAlbumScreenState();
}

class _DownloadAlbumScreenState extends State<DownloadAlbumScreen> {
  late Future<DownloadCreate?> _future;
  late Future<ViewLog?> _viewFuture;

  Future<ViewLog?> _loadViewLog() {
    final future = methods.findViewLog(widget.album.id);
    // The progress widget only attaches after the album query completes.
    future.ignore();
    return future;
  }

  List<String> _tags(String raw) {
    try {
      final value = jsonDecode(raw);
      return value is List ? value.whereType<String>().toList() : [];
    } catch (_) {
      return [];
    }
  }

  @override
  void initState() {
    _future = methods.downloadById(widget.album.id);
    _viewFuture = _loadViewLog();
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return rightClickPop(child: buildScreen(context), context: context);
  }

  Widget buildScreen(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: CcText(widget.album.name),
        actions: [
          if (!widget.offlineOnly)
            IconButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (BuildContext context) {
                      return ComicInfoScreen(widget.album.id, null);
                    },
                  ),
                );
              },
              icon: const Icon(TablerIcons.world),
            ),
        ],
      ),
      body: ListView(
        children: [
          ComicDownloadCard(widget.album, offlineOnly: widget.offlineOnly),
          _buildTags(_tags(widget.album.tags)),
          ...widget.album.description == ""
              ? []
              : [
                  const Divider(),
                  Container(
                    padding: const EdgeInsets.all(10),
                    child: SelectableText(widget.album.description),
                  ),
                ],
          ItemBuilder(
            future: _future,
            onRefresh: () async {
              setState(() {
                _future = methods.downloadById(widget.album.id);
              });
            },
            successBuilder:
                (
                  BuildContext context,
                  AsyncSnapshot<DownloadCreate?> snapshot,
                ) {
                  final data = snapshot.data;
                  if (data == null) return const Center(child: Text("下载记录不存在"));
                  return Column(
                    children: [_buildContinueButton(data), _buildSeries(data)],
                  );
                },
          ),
        ],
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
                onTap: widget.offlineOnly
                    ? null
                    : () {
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

  Widget _buildContinueButton(DownloadCreate create) {
    return FutureBuilder(
      future: _viewFuture,
      builder: (BuildContext context, AsyncSnapshot<ViewLog?> snapshot) {
        if (snapshot.hasError) {
          return MyFlatButton(
            title: "出错了, 点击重试",
            onPressed: () => setState(() {
              _viewFuture = _loadViewLog();
            }),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const MyFlatButton(title: "加载中", onPressed: null);
        }
        var log = snapshot.data;
        if (log != null &&
            (create.chapters.map((e) => e.id).contains(log.lastViewChapterId) ||
                (create.chapters.isEmpty &&
                    log.lastViewChapterId == create.album.id))) {
          return MyFlatButton(
            title: "继续阅读",
            onPressed: () {
              _push(create, log.lastViewChapterId, log.lastViewPage);
            },
          );
        }
        return MyFlatButton(
          title: "从头开始",
          onPressed: () {
            _push(
              create,
              create.chapters.isEmpty
                  ? create.album.id
                  : create.chapters.first.id,
              0,
            );
          },
        );
      },
    );
  }

  Widget _buildSeries(DownloadCreate create) {
    if (create.chapters.isEmpty) {
      return MyFlatButton(
        title: "从头开始",
        onPressed: () {
          _push(create, create.album.id, 0);
        },
      );
    }
    var list = Wrap(
      spacing: 10,
      runSpacing: 10,
      alignment: WrapAlignment.spaceAround,
      children: create.chapters.map((e) {
        return MaterialButton(
          onPressed: () {
            _push(create, e.id, 0);
          },
          color: Theme.of(context).colorScheme.surface,
          child: CcBuilder(
            (context) => Text(
              e.sort + (e.name == "" ? "" : (" - ${ccConvert(e.name)}")),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
          ),
        );
      }).toList(),
    );
    return Container(padding: const EdgeInsets.all(10), child: list);
  }

  Future<void> _push(DownloadCreate create, int seriesId, int initRank) async {
    await openLegacyDownload(context, create, seriesId, initRank);
    if (mounted)
      setState(() {
        _viewFuture = _loadViewLog();
      });
  }
}

Future<void> openLegacyDownload(
  BuildContext context,
  DownloadCreate create,
  int seriesId,
  int initRank,
) async {
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (context) => ComicReaderScreen(
        comic: downloadedComic(create.album),
        series: create.chapters
            .map((e) => Series(id: e.id, name: e.name, sort: e.sort))
            .toList(),
        chapterId: seriesId,
        initRank: initRank,
        offline: true,
        loadChapter: (int seriesId) {
          return _loadChapter(create, seriesId);
        },
      ),
    ),
  );
}

Future<ChapterResponse> _loadChapter(
  DownloadCreate create,
  int seriesId,
) async {
  var i = await methods.dlImageByChapterId(seriesId);
  var name = "";
  for (var element in create.chapters) {
    if (element.id == seriesId) {
      name = element.name;
    }
  }
  return ChapterResponse(
    id: seriesId,
    series: create.chapters
        .map((e) => Series(id: e.id, name: e.name, sort: e.sort))
        .toList(),
    tags: create.album.tags.join(" / "),
    name: name,
    images: i.map((e) => e.name).toList(),
    seriesId: create.album.id,
    isFavorite: false,
    liked: false,
  );
}
