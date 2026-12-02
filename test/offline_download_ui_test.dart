import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/basic/offline_downloads.dart';
import 'package:jasmine/basic/reader_image_dimensions.dart';
import 'package:jasmine/configs/search_title_words.dart';
import 'package:jasmine/configs/display_jmcode.dart';
import 'package:jasmine/configs/download_ongoing_notification.dart';
import 'package:jasmine/screens/comic_download_screen.dart';
import 'package:jasmine/screens/comic_reader_screen.dart';
import 'package:jasmine/screens/components/content_error.dart';
import 'package:jasmine/screens/components/images.dart';
import 'package:jasmine/screens/downloads_screen.dart';

class _Offline extends OfflineDownloads {
  bool failInit = false;
  final initializations = <Future<void>>[];
  final added = <DownloadCreate>[];
  @override
  Future<void> init() async {
    if (initializations.isNotEmpty) return await initializations.removeAt(0);
    if (failInit) throw StateError('offline storage unavailable');
  }

  @override
  Future<void> add(DownloadCreate selection) async => added.add(selection);

  void clearBooks() {
    books.clear();
    notifyListeners();
  }

  @override
  Future<ChapterResponse> chapter(OfflineBook book, int id) async =>
      ChapterResponse(
        id: id,
        series: series(book),
        tags: '',
        name: 'local',
        images: [],
        seriesId: book.selection.album.id,
        isFavorite: false,
        liked: false,
      );
}

DownloadCreate _selection() => DownloadCreate(
  album: DownloadCreateAlbum(
    id: 891,
    name: 'Local book',
    author: [],
    tags: [],
    works: [],
    description: '',
  ),
  chapters: [DownloadCreateChapter(id: 891, name: 'One', sort: '1')],
);

AlbumResponse _album() => AlbumResponse(
  id: 891,
  name: 'Local book',
  author: [],
  images: [],
  description: '',
  totalViews: 0,
  likes: 0,
  series: [Series(id: 891, name: 'One', sort: '1')],
  seriesId: 891,
  commentTotal: 0,
  tags: [],
  works: [],
  relatedList: [],
  liked: false,
  isFavorite: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('methods');
  late _Offline local;
  final requests = <String>[];
  bool failLegacy = false;
  bool failHistory = false;
  bool failLookup = false;
  Completer<String>? pendingLookup;
  Completer<String>? pendingLegacyDownloads;
  var legacy = <Map<String, dynamic>>[];
  String reply(String value) =>
      jsonEncode({'error_message': '', 'response_data': value});
  setUp(() async {
    local = _Offline();
    requests.clear();
    failLegacy = false;
    failHistory = false;
    failLookup = false;
    pendingLookup = null;
    pendingLegacyDownloads = null;
    legacy = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String) as Map;
      final method = request['method'] as String;
      requests.add(method);
      if (method == 'all_downloads') {
        if (failLegacy) throw PlatformException(code: 'legacy unavailable');
        return pendingLegacyDownloads?.future ?? reply(jsonEncode(legacy));
      }
      if (method == 'download_by_id') {
        if (failLookup) throw PlatformException(code: 'legacy unavailable');
        return pendingLookup?.future ?? reply('null');
      }
      if (method == 'find_view_log') {
        if (failHistory) throw PlatformException(code: 'history unavailable');
        return reply('null');
      }
      return reply('');
    });
    await initSearchTitleWords();
    await initDisplayJmcode();
    requests.clear();
  });
  tearDown(() {
    local.dispose();
    readerImageDimensions.clear();
    offlineDownloads.books.clear();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    messenger.setMockMethodCallHandler(channel, null);
  });

  void seedLocal() {
    final book = OfflineBook(_selection())..state = '已下载';
    book.finished.add(891);
    book.pageCounts[891] = 1;
    book.downloaded = 1;
    local.books[891] = book;
  }

  testWidgets('offline initialization failure keeps the legacy list usable', (
    tester,
  ) async {
    local.failInit = true;
    legacy = [
      DownloadAlbum(
        id: 892,
        name: 'Legacy book',
        author: '[]',
        tags: '[]',
        works: '[]',
        description: '',
        dlSquareCoverStatus: 1,
        dl_3x4CoverStatus: 1,
        dlStatus: 1,
        imageCount: 1,
        dledImageCount: 1,
      ).toJson(),
    ];
    await tester.pumpWidget(MaterialApp(home: DownloadsScreen(offline: local)));
    await tester.pumpAndSettle();
    expect(requests, contains('all_downloads'));
    expect(find.text('Legacy book'), findsOneWidget);
    expect(find.text('并行下载列表加载失败'), findsOneWidget);
    local.failInit = false;
    await tester.tap(find.byTooltip('重新加载下载列表'));
    await tester.pumpAndSettle();
    expect(find.text('并行下载列表加载失败'), findsNothing);
    expect(find.text('Legacy book'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'legacy failure stays retryable alongside local books and after removal',
    (tester) async {
      seedLocal();
      failLegacy = true;
      await tester.pumpWidget(
        MaterialApp(home: DownloadsScreen(offline: local)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Local book'), findsOneWidget);
      expect(find.text('旧下载列表加载失败'), findsOneWidget);
      local.clearBooks();
      await tester.pump();
      expect(find.byType(ContentError), findsOneWidget);
      failLegacy = false;
      await tester.tap(find.text('(点击刷新)'));
      await tester.pumpAndSettle();
      expect(find.byType(ContentError), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'parallel retry does not wait for or repeat a pending legacy query',
    (tester) async {
      final pending = Completer<String>();
      pendingLegacyDownloads = pending;
      local.failInit = true;
      await tester.pumpWidget(
        MaterialApp(home: DownloadsScreen(offline: local)),
      );
      await tester.pumpAndSettle();
      expect(find.text('并行下载列表加载失败'), findsOneWidget);
      expect(
        requests.where((method) => method == 'all_downloads'),
        hasLength(1),
      );
      local.failInit = false;
      await tester.tap(find.byTooltip('重新加载下载列表'));
      await tester.pumpAndSettle();
      expect(find.text('并行下载列表加载失败'), findsNothing);
      expect(
        requests.where((method) => method == 'all_downloads'),
        hasLength(1),
      );
      expect(pending.isCompleted, isFalse);
      pending.complete(reply('[]'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('local chapter opens even if legacy reading history fails', (
    tester,
  ) async {
    seedLocal();
    failHistory = true;
    await tester.pumpWidget(MaterialApp(home: DownloadsScreen(offline: local)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Local book'));
    await tester.pumpAndSettle();
    final reader = tester.widget<ComicReaderScreen>(
      find.byType(ComicReaderScreen),
    );
    expect(reader.chapterId, 891);
    expect(reader.initRank, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pending local lookup does not block legacy downloads', (
    tester,
  ) async {
    final pending = Completer<void>();
    local.initializations.add(pending.future);
    await tester.pumpWidget(
      MaterialApp(home: ComicDownloadScreen(_album(), offline: local)),
    );
    await tester.pump();
    expect(find.byType(SwitchListTile), findsOneWidget);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全选'));
    await tester.pump();
    await tester.tap(find.text('确定下载'));
    await tester.pumpAndSettle();
    expect(requests, contains('create_download'));
    expect(local.added, isEmpty);
    expect(pending.isCompleted, isFalse);
    pending.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a pending legacy lookup does not block parallel downloads', (
    tester,
  ) async {
    final pending = Completer<String>();
    pendingLookup = pending;
    await tester.pumpWidget(
      MaterialApp(home: ComicDownloadScreen(_album(), offline: local)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('全选'));
    await tester.pump();
    await tester.tap(find.text('确定下载'));
    await tester.pumpAndSettle();
    expect(local.added.single.chapters.single.id, 891);
    expect(requests, isNot(contains('create_download')));
    expect(pending.isCompleted, isFalse);
    pending.complete(reply('null'));
    await tester.pumpAndSettle();
  });

  testWidgets('legacy books appear while parallel storage is loading', (
    tester,
  ) async {
    final pending = Completer<void>();
    local.initializations.add(pending.future);
    legacy = [
      DownloadAlbum(
        id: 892,
        name: 'Legacy book',
        author: '[]',
        tags: '[]',
        works: '[]',
        description: '',
        dlSquareCoverStatus: 1,
        dl_3x4CoverStatus: 1,
        dlStatus: 1,
        imageCount: 1,
        dledImageCount: 1,
      ).toJson(),
    ];
    await tester.pumpWidget(MaterialApp(home: DownloadsScreen(offline: local)));
    await tester.pump();
    expect(find.text('Legacy book'), findsOneWidget);
    expect(pending.isCompleted, isFalse);
    pending.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('failed local storage still permits choosing legacy download', (
    tester,
  ) async {
    local.failInit = true;
    await tester.pumpWidget(
      MaterialApp(home: ComicDownloadScreen(_album(), offline: local)),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(TablerIcons.refreshAlert), findsOneWidget);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(find.text('全选'), findsOneWidget);
    await tester.tap(find.text('全选'));
    await tester.pump();
    await tester.tap(find.text('确定下载'));
    await tester.pumpAndSettle();
    expect(requests, contains('create_download'));
    expect(local.added, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed legacy lookup still permits local download', (
    tester,
  ) async {
    failLookup = true;
    await tester.pumpWidget(
      MaterialApp(home: ComicDownloadScreen(_album(), offline: local)),
    );
    await tester.pumpAndSettle();
    expect(find.text('另一下载方式的记录暂不可用，当前方式仍可使用'), findsOneWidget);
    await tester.tap(find.text('全选'));
    await tester.pump();
    await tester.tap(find.text('确定下载'));
    await tester.pumpAndSettle();
    expect(local.added.single.chapters.single.id, 891);
    expect(requests, isNot(contains('create_download')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('chapter lookup retry only reissues the failing source', (
    tester,
  ) async {
    local.failInit = true;
    final oldQuery = Completer<String>();
    pendingLookup = oldQuery;
    await tester.pumpWidget(
      MaterialApp(home: ComicDownloadScreen(_album(), offline: local)),
    );
    await tester.pumpAndSettle();
    expect(
      requests.where((method) => method == 'download_by_id'),
      hasLength(1),
    );
    expect(find.byIcon(TablerIcons.refreshAlert), findsOneWidget);
    local.failInit = false;
    await tester.tap(find.byIcon(TablerIcons.refreshAlert));
    await tester.pumpAndSettle();
    expect(find.text('全选'), findsOneWidget);
    expect(
      requests.where((method) => method == 'download_by_id'),
      hasLength(1),
    );
    expect(oldQuery.isCompleted, isFalse);
    oldQuery.complete(reply('null'));
    await tester.pumpAndSettle();
  });

  testWidgets('an old initialization failure cannot overwrite a newer retry', (
    tester,
  ) async {
    local.failInit = true;
    Widget screen() =>
        MaterialApp(home: ComicDownloadScreen(_album(), offline: local));
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    final retry = tester
        .widget<InkWell>(find.widgetWithIcon(InkWell, TablerIcons.refreshAlert))
        .onTap!;
    local.failInit = false;
    final old = Completer<void>(), latest = Completer<void>();
    local.initializations.addAll([old.future, latest.future]);
    retry();
    retry();
    latest.complete();
    await tester.pumpAndSettle();
    expect(find.text('全选'), findsOneWidget);
    old.completeError(StateError('old failure'));
    await tester.pump();
    await tester.pumpWidget(screen());
    expect(find.byIcon(TablerIcons.refreshAlert), findsNothing);
    expect(find.text('全选'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'offline retry invalidates dimensions without deleting local files through Rust',
    () async {
      const name = 'jasmine-offline:891:891:0';
      readerImageDimensions.put(891, name, const Size(600, 800));
      final generation = readerImageDimensions.generation;
      await methods.deleteJmPageImageCache(891, name);
      expect(readerImageDimensions.get(891, name), isNull);
      readerImageDimensions.put(
        891,
        name,
        const Size(800, 600),
        generation: generation,
      );
      expect(readerImageDimensions.get(891, name), isNull);
      expect(requests, isEmpty);
    },
  );

  test(
    'notification combines only unfinished legacy and new queue tasks',
    () async {
      legacy = [
        {'dl_status': 0, 'image_count': 10, 'dled_image_count': 3},
        {'dl_status': 1, 'image_count': 20, 'dled_image_count': 20},
      ];
      final active = OfflineBook(_selection())
        ..state = '下载中'
        ..downloaded = 2;
      active.pageCounts[891] = 8;
      final done = OfflineBook(_selection())
        ..state = '已下载'
        ..downloaded = 99;
      done.pageCounts[891] = 99;
      offlineDownloads.books.addAll({891: active, 892: done});
      expect(await loadDownloadNotificationProgress(), (
        count: 2,
        downloaded: 5,
        total: 18,
      ));
    },
  );

  test(
    'notification retains new queue progress when the legacy query fails',
    () async {
      failLegacy = true;
      final active = OfflineBook(_selection())
        ..state = '等待下载'
        ..downloaded = 2;
      active.pageCounts[891] = 8;
      offlineDownloads.books[891] = active;
      final progress = await loadDownloadNotificationProgress();
      expect(progress, (count: 1, downloaded: 2, total: 8));
      active.downloaded = 8;
      active.state = '已下载';
      // The awaited permission prompt cannot mutate a previously captured snapshot.
      expect(progress, (count: 1, downloaded: 2, total: 8));
      await expectLater(
        loadDownloadNotificationProgress(),
        throwsA(isA<PlatformException>()),
      );
    },
  );

  test(
    'book deletion evicts its gallery and file variants while preserving other books',
    () async {
      final cache = PaintingBinding.instance.imageCache;
      final removed = <ImageProvider>[
        PageImageProvider(891, 'jasmine-offline:891:891:0', targetWidth: 400),
        PageImageProvider(891, 'jasmine-offline:891:891:0', targetWidth: 800),
        const BoundedFileImage('/offline/891/891/0.img', targetWidth: 400),
        const BoundedFileImage('/offline/891/891/0.img', targetWidth: 800),
      ];
      final retained = <ImageProvider>[
        PageImageProvider(892, 'jasmine-offline:892:892:0', targetWidth: 400),
        PageImageProvider(891, 'online-page', targetWidth: 400),
        const BoundedFileImage('/offline/892/892/0.img', targetWidth: 400),
      ];
      for (final provider in [...removed, ...retained]) {
        final key = await provider.obtainKey(ImageConfiguration.empty);
        cache.putIfAbsent(
          key,
          () => OneFrameImageStreamCompleter(Completer<ImageInfo>().future),
        );
      }
      readerImageDimensions.put(
        891,
        'jasmine-offline:891:891:0',
        const Size(600, 800),
      );
      readerImageDimensions.put(
        892,
        'jasmine-offline:892:892:0',
        const Size(600, 800),
      );
      final generation = readerImageDimensions.generation;
      evictOfflineBookImages(891, [891]);
      for (final provider in removed) {
        expect(cache.containsKey(provider), isFalse);
      }
      for (final provider in retained) {
        expect(cache.containsKey(provider), isTrue);
      }
      expect(
        readerImageDimensions.get(891, 'jasmine-offline:891:891:0'),
        isNull,
      );
      expect(
        readerImageDimensions.get(892, 'jasmine-offline:892:892:0'),
        isNotNull,
      );
      readerImageDimensions.put(
        891,
        'jasmine-offline:891:891:0',
        const Size(800, 600),
        generation: generation,
      );
      expect(
        readerImageDimensions.get(891, 'jasmine-offline:891:891:0'),
        isNull,
      );
    },
  );

  test('offline file variant registration has a hard 128-key bound', () async {
    final cache = PaintingBinding.instance.imageCache;
    final providers = List.generate(
      130,
      (i) => BoundedFileImage('/offline/990/991/$i.img'),
    );
    for (final provider in providers) {
      final key = await provider.obtainKey(ImageConfiguration.empty);
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(Completer<ImageInfo>().future),
      );
    }
    expect(cache.containsKey(providers.first), isFalse);
    expect(cache.containsKey(providers[1]), isFalse);
    expect(cache.containsKey(providers.last), isTrue);
    evictOfflineBookImages(990, [991]);
  });
}
