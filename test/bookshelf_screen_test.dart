import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/entities.dart';
import 'package:jasmine/basic/navigator.dart';
import 'package:jasmine/basic/offline_downloads.dart';
import 'package:jasmine/configs/ignore_view_log.dart';
import 'package:jasmine/configs/login.dart';
import 'package:jasmine/configs/pager_column_number.dart';
import 'package:jasmine/configs/pager_controller_mode.dart';
import 'package:jasmine/configs/pager_cover_rate.dart';
import 'package:jasmine/configs/pager_view_mode.dart';
import 'package:jasmine/configs/reader_direction.dart';
import 'package:jasmine/configs/reader_type.dart';
import 'package:jasmine/screens/bookshelf_screen.dart';
import 'package:jasmine/screens/comic_reader_screen.dart';
import 'package:jasmine/screens/components/comic_pager.dart';
import 'package:jasmine/screens/downloads_screen.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

class _Offline extends OfflineDownloads {
  final opened = <int>[];

  void addBook(int id, String title, {required bool ready}) {
    final selection = DownloadCreate(
      album: DownloadCreateAlbum(
        id: id,
        name: title,
        author: [],
        tags: [],
        works: [],
        description: '',
      ),
      chapters: [DownloadCreateChapter(id: id + 1, name: '示例章节', sort: '1')],
    );
    final book = OfflineBook(selection);
    if (ready) {
      book.finished.add(id + 1);
      book.pageCounts[id + 1] = 20;
      book.state = '已下载';
    }
    books[id] = book;
    notifyListeners();
  }

  @override
  Future<void> init() async {}

  @override
  Future<String> pageFile(int id, String key) async =>
      File('lib/assets/ic_launcher.png').absolute.path;

  @override
  Future<ChapterResponse> chapter(OfflineBook book, int id) async {
    opened.add(id);
    return ChapterResponse(
      id: id,
      series: series(book),
      tags: '',
      name: '示例章节',
      images: List.generate(20, (index) => 'fixture-page-$index'),
      seriesId: book.selection.album.id,
      isFavorite: false,
      liked: false,
    );
  }
}

Map<String, dynamic> _comic(int id, String name) => {'id': id, 'name': name};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Offline offline;
  late List<String> calls;
  late List<int> favoritePages;
  var loggedIn = false, failLegacy = false;
  var history = <Map<String, dynamic>>[];
  ViewLog? savedProgress;
  DownloadAlbum? legacy;
  AlbumResponse? onlineAlbum;
  Completer<String>? delayedFavorites;
  Completer<String>? delayedHistory;
  Completer<String>? delayedHistoryChange;

  String ok(Object? data) => jsonEncode({
    'error_message': '',
    'response_data': data is String ? data : jsonEncode(data),
  });

  Map<String, dynamic> favoritePage(int page) => {
    'total': 2,
    'count': 1,
    'folder_list': [],
    'list': [if (page == 1) _comic(51, '重复的漫画') else _comic(55, '下一页收藏')],
  };

  setUp(() async {
    offline = _Offline();
    calls = [];
    favoritePages = [];
    loggedIn = failLegacy = false;
    history = [];
    savedProgress = null;
    legacy = null;
    onlineAlbum = null;
    delayedFavorites = null;
    delayedHistory = null;
    delayedHistoryChange = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String) as Map;
      final method = request['method'] as String;
      calls.add(method);
      switch (method) {
        case 'pre_login':
          return ok({
            'pre_set': loggedIn,
            'pre_login': loggedIn,
            'self_info': loggedIn
                ? SelfInfo(
                    uid: 1,
                    username: '示例账号',
                    email: '',
                    emailverified: '',
                    photo: '',
                    fname: '',
                    gender: '',
                    message: '',
                    coin: 0,
                    albumFavorites: 0,
                    s: '',
                    levelName: '',
                    level: 0,
                    nextLevelExp: 0,
                    exp: '',
                    expPercent: 0,
                    badges: [],
                    albumFavoritesMax: 0,
                  ).toJson()
                : null,
          });
        case 'favorite':
          return ok({'total': 0, 'count': 0, 'list': [], 'folder_list': []});
        case 'favorites':
          final page = jsonDecode(request['params'] as String)['page'] as int;
          favoritePages.add(page);
          return delayedFavorites?.future ?? ok(favoritePage(page));
        case 'page_view_log':
          return ok({
            'search_query': '',
            'total': history.length,
            'content': history,
          });
        case 'find_view_log':
          return delayedHistory?.future ?? ok(savedProgress?.toJson());
        case 'clear_view_log':
        case 'delete_view_log_by_comic_id':
          return delayedHistoryChange?.future ?? ok('');
        case 'all_downloads':
          if (failLegacy) throw PlatformException(code: 'fixture offline');
          return ok([if (legacy != null) legacy!.toJson()]);
        case 'download_by_id':
          return ok(null);
        case 'load_property' when request['params'] == 'ignoreVewLog':
          return ok('true');
        case 'jm_page_image':
          return ok(File('lib/assets/ic_launcher.png').absolute.path);
        case 'image_size':
          return ok({'w': 192, 'h': 192});
        case 'album' when onlineAlbum != null:
          return ok(onlineAlbum!.toJson());
        case 'chapter':
        case 'album':
          throw PlatformException(code: 'fixture offline');
        default:
          return ok('');
      }
    });
    await initIgnoreVewLog();
    await initReaderType();
    await initReaderDirection();
  });

  tearDown(() {
    offline.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  Future<BuildContext> openShelf(
    WidgetTester tester, {
    bool Function()? isActive,
    bool observeRoutes = false,
  }) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox())),
    );
    final context = tester.element(find.byType(Scaffold));
    await initLogin(context);
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [if (observeRoutes) routeObserver],
        home: BookshelfScreen(offline: offline, isActive: isActive),
      ),
    );
    await tester.pumpAndSettle();
    return tester.element(find.byType(BookshelfScreen));
  }

  testWidgets(
    'signed-out bookshelf opens downloaded chapters despite a source failure',
    (tester) async {
      failLegacy = true;
      offline.addBook(51, '离线样例', ready: true);
      offline.addBook(53, '排队样例', ready: false);
      await openShelf(tester);

      expect(find.byKey(const ValueKey('shelf-51')), findsOneWidget);
      expect(find.byKey(const ValueKey('shelf-53')), findsNothing);
      expect(find.byTooltip('设置'), findsOneWidget);
      expect(find.text('下载记录加载失败，重试'), findsOneWidget);
      expect(calls, isNot(contains('favorites')));

      await tester.tap(find.byKey(const ValueKey('shelf-51')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ComicReaderScreen>(find.byType(ComicReaderScreen))
            .chapterId,
        52,
      );
      expect(offline.opened, [52]);
      expect(calls, isNot(contains('chapter')));
      expect(calls, isNot(contains('album')));
      final images = find.descendant(
        of: find.byType(ComicReaderScreen),
        matching: find.byType(RawImage),
      );
      bool rendered() => tester
          .widgetList<RawImage>(images)
          .any((image) => image.image != null);
      for (var i = 0; i < 30 && !rendered(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(rendered(), isTrue);
    },
  );

  testWidgets(
    'favorites and offline editions share a tile and filters keep their meaning',
    (tester) async {
      loggedIn = true;
      offline.addBook(51, '本地标题', ready: true);
      await openShelf(tester);

      expect(find.byKey(const ValueKey('shelf-51')), findsOneWidget);
      expect(find.text('重复的漫画'), findsOneWidget);
      await tester.tap(find.text('加载更多收藏'));
      await tester.pumpAndSettle();
      expect(find.text('下一页收藏'), findsOneWidget);
      expect(favoritePages, [1, 2]);

      await tester.tap(find.widgetWithText(ChoiceChip, '已下载'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shelf-51')), findsOneWidget);
      expect(find.text('下一页收藏'), findsNothing);
      await tester.tap(find.byTooltip('管理下载'));
      await tester.pumpAndSettle();
      expect(find.byType(DownloadsScreen), findsOneWidget);
    },
  );

  testWidgets(
    'leaving the shelf during a local progress lookup does not open a reader',
    (tester) async {
      var active = true;
      offline.addBook(51, '离线样例', ready: true);
      await openShelf(tester, isActive: () => active);
      final pending = delayedHistory = Completer<String>();
      await tester.tap(find.byKey(const ValueKey('shelf-51')));
      await tester.pump();
      expect(calls, contains('find_view_log'));
      active = false;
      pending.complete(ok(null));
      await tester.pumpAndSettle();
      expect(find.byType(ComicReaderScreen), findsNothing);
      expect(offline.opened, isEmpty);
    },
  );

  testWidgets(
    'an old download without the recorded chapter still resumes the online chapter',
    (tester) async {
      legacy = DownloadAlbum(
        id: 51,
        name: '示例',
        author: '[]',
        tags: '[]',
        works: '[]',
        description: '',
        dlSquareCoverStatus: 0,
        dl_3x4CoverStatus: 0,
        dlStatus: 1,
        imageCount: 1,
        dledImageCount: 1,
      );
      history = [_comic(51, '示例')];
      savedProgress = ViewLog(
        id: 51,
        name: '示例',
        author: '',
        description: '',
        lastViewTime: 1,
        lastViewChapterId: 54,
        lastViewPage: 6,
      );
      onlineAlbum = AlbumResponse(
        id: 51,
        name: '示例',
        description: '',
        author: [],
        images: [],
        totalViews: 0,
        likes: 0,
        series: [Series(id: 54, name: '第三章', sort: '3')],
        seriesId: 51,
        commentTotal: 0,
        tags: [],
        works: [],
        relatedList: [],
        liked: false,
        isFavorite: false,
      );
      await openShelf(tester);
      await tester.tap(find.text('继续阅读 · 第 7 页'));
      await tester.pumpAndSettle();
      final reader = tester.widget<ComicReaderScreen>(
        find.byType(ComicReaderScreen),
      );
      expect(reader.chapterId, 54);
      expect(reader.initRank, 6);
      expect(reader.offline, isFalse);
    },
  );

  testWidgets(
    'resume prefers the finished local chapter and its recorded page',
    (tester) async {
      offline.addBook(51, '离线样例', ready: true);
      history = [_comic(51, '离线样例')];
      savedProgress = ViewLog(
        id: 51,
        name: '离线样例',
        author: '',
        description: '',
        lastViewTime: 10,
        lastViewChapterId: 52,
        lastViewPage: 8,
      );
      await openShelf(tester);

      await tester.tap(find.text('继续阅读 · 第 9 页'));
      await tester.pumpAndSettle();
      final reader = tester.widget<ComicReaderScreen>(
        find.byType(ComicReaderScreen),
      );
      expect(reader.chapterId, 52);
      expect(reader.initRank, 8);
      expect(reader.offline, isTrue);
      expect(offline.opened, [52]);
      expect(calls, isNot(contains('album')));
    },
  );

  testWidgets(
    'a late favorites response cannot restore another account’s shelf',
    (tester) async {
      loggedIn = true;
      final response = delayedFavorites = Completer<String>();
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox())),
      );
      await initLogin(tester.element(find.byType(Scaffold)));
      await tester.pumpWidget(
        MaterialApp(home: BookshelfScreen(offline: offline)),
      );
      await tester.pump();
      expect(favoritePages, [1]);

      loggedIn = false;
      await initLogin(tester.element(find.byType(BookshelfScreen)));
      response.complete(ok(favoritePage(1)));
      await tester.pumpAndSettle();
      expect(find.text('重复的漫画'), findsNothing);
      expect(find.text('书架还是空的'), findsOneWidget);
    },
  );

  for (final clearAll in [false, true]) {
    testWidgets(
      '${clearAll ? 'clearing' : 'deleting'} history refreshes the shelf after Back',
      (tester) async {
        await initPagerControllerMode();
        await initPagerColumnCount();
        await initPagerCoverRate();
        await initPagerViewMode();
        final mutation = delayedHistoryChange = Completer<String>();
        history = [_comic(93, '历史样例')];
        savedProgress = ViewLog(
          id: 93,
          name: '历史样例',
          author: '',
          description: '',
          lastViewTime: 10,
          lastViewChapterId: 94,
          lastViewPage: 6,
        );
        await openShelf(tester, observeRoutes: true);
        final resume = find.text('继续阅读 · 第 7 页');
        expect(resume, findsOneWidget);

        await tester.tap(find.text('历史'));
        await tester.pumpAndSettle();
        if (clearAll) {
          await tester.tap(find.byIcon(TablerIcons.trashX));
          await tester.pumpAndSettle();
          await tester.tap(find.text('是'));
        } else {
          final pager = tester.widget<ComicPager>(find.byType(ComicPager));
          final item = pager.longPressMenuItems!.single;
          expect(item.title, '删除浏览记录');
          item.onChoose(ComicSimple.fromJson(history.single));
        }
        await tester.pumpAndSettle();
        expect(
          calls,
          contains(clearAll ? 'clear_view_log' : 'delete_view_log_by_comic_id'),
        );

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(resume, findsOneWidget);
        history = [];
        savedProgress = null;
        legacy = null;
        onlineAlbum = null;
        mutation.complete(ok(''));
        await tester.pumpAndSettle();
        expect(resume, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
