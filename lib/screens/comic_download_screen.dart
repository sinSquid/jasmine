import 'dart:io';

import '../basic/offline_downloads.dart';

import 'dart:async';

import 'package:jasmine/configs/download_ongoing_notification.dart';
import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/basic/methods.dart';

import '../basic/commons.dart';

import 'package:jasmine/screens/components/item_builder.dart';

import 'components/comic_info_card.dart';
import 'components/right_click_pop.dart';

class ComicDownloadScreen extends StatefulWidget {
  final AlbumResponse album;
  final OfflineDownloads? offline;

  const ComicDownloadScreen(this.album, {Key? key, this.offline})
    : super(key: key);

  @override
  State<StatefulWidget> createState() => _ComicDownloadScreenState();
}

class _ComicDownloadScreenState extends State<ComicDownloadScreen> {
  late Future<void> _legacyLookup;
  late Future<void> _offlineLookup;
  final _taskedEps = <bool, Set<int>>{};
  final Set<int> _selectedEps = {}; // 选中的EP
  bool _submitting = false;
  bool get _parallelAvailable => Platform.isAndroid || widget.offline != null;
  OfflineDownloads get _offline => widget.offline ?? offlineDownloads;
  late bool _parallel = _parallelAvailable;
  Object? _legacyError, _offlineError;
  final _lookupGeneration = <bool, int>{};

  bool _isTasked(int id) =>
      _taskedEps.values.any((chapters) => chapters.contains(id));

  void _loadRecords({required bool parallel}) {
    final generation = (_lookupGeneration[parallel] ?? 0) + 1;
    _lookupGeneration[parallel] = generation;
    if (parallel) {
      _offlineError = null;
      _offlineLookup = _lookupRecords(parallel: true, generation: generation);
    } else {
      _legacyError = null;
      _legacyLookup = _lookupRecords(parallel: false, generation: generation);
    }
  }

  void _retrySelectedMode() =>
      setState(() => _loadRecords(parallel: _parallel));

  Future<void> _lookupRecords({
    required bool parallel,
    required int generation,
  }) async {
    final albumId = widget.album.id;
    try {
      final DownloadCreate? task;
      if (parallel) {
        await _offline.init();
        task = _offline.books[albumId]?.selection;
      } else {
        task = await methods.downloadById(albumId);
      }
      if (!mounted || generation != _lookupGeneration[parallel]) return;
      setState(() {
        _taskedEps[parallel] = {
          for (final chapter in task?.chapters ?? <DownloadCreateChapter>[])
            chapter.id,
        };
        _selectedEps.removeWhere(_isTasked);
      });
    } catch (e) {
      if (!mounted || generation != _lookupGeneration[parallel]) return;
      setState(() {
        if (parallel) {
          _offlineError = e;
        } else {
          _legacyError = e;
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _loadRecords(parallel: false);
    if (_parallelAvailable) _loadRecords(parallel: true);
  }

  @override
  Widget build(BuildContext context) {
    return rightClickPop(child: buildScreen(context), context: context);
  }

  Widget buildScreen(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("下载 - ${widget.album.name}")),
      body: ListView(
        children: [
          ComicInfoCard(albumToSimple(widget.album, null), link: true),
          if (_parallelAvailable)
            SwitchListTile(
              title: const Text('多本并行下载'),
              subtitle: const Text('同时最多 2 本，每本最多 2 张图片'),
              value: _parallel,
              onChanged: _submitting
                  ? null
                  : (value) => setState(() => _parallel = value),
            ),
          ItemBuilder<void>(
            future: _parallel ? _offlineLookup : _legacyLookup,
            onRefresh: () async => _retrySelectedMode(),
            successBuilder: (BuildContext context, AsyncSnapshot snapshot) {
              final seen = <int>{};
              List<Series> series = widget.album.series.isEmpty
                  ? [
                      Series(
                        id: widget.album.id,
                        name: widget.album.name,
                        sort: "1",
                      ),
                    ]
                  : widget.album.series.where((e) => seen.add(e.id)).toList();
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if ((_parallel ? _offlineError : _legacyError) != null)
                    InkWell(
                      onTap: _retrySelectedMode,
                      child: const Padding(
                        padding: EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Icon(TablerIcons.refreshAlert),
                            Text('下载记录读取失败，点击重试'),
                          ],
                        ),
                      ),
                    )
                  else ...[
                    if ((_parallel ? _legacyError : _offlineError) != null)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('另一下载方式的记录暂不可用，当前方式仍可使用'),
                      ),
                    _buildButtons(widget.album, series),
                    Wrap(
                      alignment: WrapAlignment.spaceAround,
                      runSpacing: 10,
                      spacing: 10,
                      children: series.map(_buildSeries).toList(),
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildButtons(AlbumResponse albumResponse, List<Series> series) {
    var theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        alignment: WrapAlignment.spaceAround,
        children: [
          MaterialButton(
            color: theme.colorScheme.secondary,
            textColor: Colors.white,
            onPressed: () {
              setState(() {
                _selectedEps.clear();
                series.map((e) => e.id).forEach((element) {
                  if (!_isTasked(element)) {
                    _selectedEps.add(element);
                  }
                });
              });
            },
            child: const Text('全选'),
          ),
          MaterialButton(
            color: theme.colorScheme.secondary,
            textColor: Colors.white,
            onPressed: _submitting
                ? null
                : () async {
                    if (_submitting) return;
                    List<DownloadCreateChapter> chapters = [];
                    for (var element in series) {
                      if (_selectedEps.contains(element.id)) {
                        chapters.add(
                          DownloadCreateChapter(
                            id: element.id,
                            name: element.name,
                            sort: element.sort,
                          ),
                        );
                      }
                    }
                    if (chapters.isEmpty) {
                      return;
                    }
                    var carte = DownloadCreate(
                      album: DownloadCreateAlbum(
                        id: albumResponse.id,
                        name: albumResponse.name,
                        author: albumResponse.author,
                        tags: albumResponse.tags,
                        works: albumResponse.works,
                        description: albumResponse.description,
                      ),
                      chapters: chapters,
                    );
                    setState(() => _submitting = true);
                    try {
                      if (_parallel) {
                        await _offline.add(carte);
                      } else {
                        await methods.createDownload(carte);
                      }
                      unawaited(syncDownloadOngoingNotification());
                      if (mounted) Navigator.pop(context);
                    } catch (_) {
                      if (mounted) defaultToast(context, "创建下载失败，请重试");
                    } finally {
                      if (mounted) setState(() => _submitting = false);
                    }
                  },
            child: const Text('确定下载'),
          ),
        ],
      ),
    );
  }

  Widget _buildSeries(Series e) {
    return Container(
      padding: const EdgeInsets.all(5),
      child: MaterialButton(
        elevation: Theme.of(context).colorScheme.brightness == Brightness.light
            ? 1
            : 0,
        focusElevation: 0,
        onPressed: () {
          _clickOfEp(e.id);
        },
        color: _colorOfEp(e.id),
        child: Text.rich(
          TextSpan(
            children: [
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: _iconOfEp(e.id),
              ),
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Container(width: 10),
              ),
              TextSpan(
                text: e.name == "" ? e.sort : "${e.sort} - ${e.name}",
                style: TextStyle(color: _textColorOfEp(e.id)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _clickOfEp(int id) {
    if (_isTasked(id)) {
      return;
    }
    if (_selectedEps.contains(id)) {
      setState(() {
        _selectedEps.remove(id);
      });
    } else {
      setState(() {
        _selectedEps.add(id);
      });
    }
  }

  Color _colorOfEp(int id) {
    if (_isTasked(id)) {
      return Colors.grey.shade300;
    }
    if (_selectedEps.contains(id)) {
      return Colors.blueGrey.shade300;
    }
    return Theme.of(context).colorScheme.brightness == Brightness.light
        ? Colors.white
        : Theme.of(context).textTheme.bodyMedium!.color!.withOpacity(.17);
  }

  Icon _iconOfEp(int id) {
    if (_isTasked(id)) {
      return const Icon(TablerIcons.download, color: Colors.black);
    }
    if (_selectedEps.contains(id)) {
      return const Icon(TablerIcons.squareCheckFilled, color: Colors.black);
    }
    return Theme.of(context).colorScheme.brightness == Brightness.light
        ? const Icon(TablerIcons.square, color: Colors.black)
        : const Icon(TablerIcons.square, color: Colors.white);
  }

  Color _textColorOfEp(int id) {
    if (_isTasked(id)) {
      return Colors.black;
    }
    if (_selectedEps.contains(id)) {
      return Theme.of(context).colorScheme.brightness == Brightness.light
          ? Colors.black
          : Colors.black;
    }
    return Theme.of(context).colorScheme.brightness == Brightness.light
        ? Colors.black
        : Colors.white;
  }
}
