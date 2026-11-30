import 'dart:io';
import '../basic/offline_downloads.dart';
import 'dart:async';
import 'package:jasmine/configs/download_ongoing_notification.dart';
import 'package:flutter/material.dart';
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
  late Future _innerDownloadFuture;
  final Set<int> _taskedEps = {}; // 已经下载的EP
  final Set<int> _selectedEps = {}; // 选中的EP
  bool _submitting = false;
  bool get _parallelAvailable => Platform.isAndroid || widget.offline != null;
  OfflineDownloads get _offline => widget.offline ?? offlineDownloads;
  late bool _parallel = _parallelAvailable;
  Object? _legacyError, _offlineError;
  int _initGeneration = 0;

  Future _init() async {
    final generation = ++_initGeneration;
    _taskedEps.clear();
    _legacyError = null;
    _offlineError = null;
    await Future.wait([
      () async {
        try {
          final task = await methods.downloadById(widget.album.id);
          if (!mounted || generation != _initGeneration) return;
          _taskedEps.addAll(task?.chapters.map((e) => e.id) ?? <int>[]);
        } catch (e) {
          if (mounted && generation == _initGeneration) _legacyError = e;
        }
      }(),
      if (_parallelAvailable)
        () async {
          try {
            await _offline.init();
            if (!mounted || generation != _initGeneration) return;
            final local = _offline.books[widget.album.id];
            if (local != null) {
              _taskedEps.addAll(local.selection.chapters.map((e) => e.id));
            }
          } catch (e) {
            if (mounted && generation == _initGeneration) _offlineError = e;
          }
        }(),
    ]);
    if (!mounted || generation != _initGeneration) return;
    _selectedEps.removeAll(_taskedEps);
  }

  @override
  void initState() {
    _innerDownloadFuture = _init()..ignore();
    super.initState();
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
          ItemBuilder(
            future: _innerDownloadFuture,
            onRefresh: () async {
              setState(() {
                _innerDownloadFuture = _init()..ignore();
              });
            },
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
                  if (_parallelAvailable)
                    SwitchListTile(
                      title: const Text('多本并行下载'),
                      subtitle: const Text('同时最多 2 本，每本最多 2 张图片'),
                      value: _parallel,
                      onChanged: _submitting
                          ? null
                          : (v) => setState(() => _parallel = v),
                    ),
                  if ((_parallel ? _offlineError : _legacyError) != null)
                    InkWell(
                      onTap: () {
                        setState(() {
                          _innerDownloadFuture = _init()..ignore();
                        });
                      },
                      child: const Padding(
                        padding: EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Icon(Icons.sync_problem),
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
                  if (!_taskedEps.contains(element)) {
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
    if (_taskedEps.contains(id)) {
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
    if (_taskedEps.contains(id)) {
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
    if (_taskedEps.contains(id)) {
      return const Icon(Icons.download_rounded, color: Colors.black);
    }
    if (_selectedEps.contains(id)) {
      return const Icon(Icons.check_box, color: Colors.black);
    }
    return Theme.of(context).colorScheme.brightness == Brightness.light
        ? const Icon(Icons.check_box_outline_blank, color: Colors.black)
        : const Icon(Icons.check_box_outline_blank, color: Colors.white);
  }

  Color _textColorOfEp(int id) {
    if (_taskedEps.contains(id)) {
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
