import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/entities.dart';
import 'package:jasmine/basic/methods.dart' show HostOptions;
import 'package:jasmine/configs/login.dart';
import 'package:jasmine/configs/network_shunts.dart';
import 'package:jasmine/configs/pager_column_number.dart';
import 'package:jasmine/configs/pager_controller_mode.dart';
import 'package:jasmine/configs/pager_cover_rate.dart';
import 'package:jasmine/configs/pager_view_mode.dart';
import 'package:jasmine/screens/components/comic_comments_list.dart';
import 'package:jasmine/screens/components/comic_pager.dart';
import 'package:jasmine/screens/favorites_screen.dart';
import 'package:jasmine/screens/week_screen.dart';

String reply(String data) =>
    jsonEncode({'error_message': '', 'response_data': data});
String jsonReply(Object data) => reply(jsonEncode(data));
String failure() =>
    jsonEncode({'error_message': 'test failure', 'response_data': ''});

WeekData weekData(List<String> categories, List<String> types) =>
    WeekData.fromJson({
      'categories': [
        for (final id in categories)
          {'id': id, 'time': 'Week $id', 'title': id},
      ],
      'type': [
        for (final id in types) {'id': id, 'title': 'Type $id'},
      ],
    });

SelfInfo user(int id) => SelfInfo(
  uid: id,
  username: 'user$id',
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
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    messenger.setMockMethodCallHandler(channel, (_) async => reply(''));
    await initPagerControllerMode();
    await initPagerColumnCount();
    await initPagerCoverRate();
    await initPagerViewMode();
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets(
    'weekly categories and types use unique IDs without changing data',
    (tester) async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => jsonReply({'total': 0, 'list': []}),
      );
      final data = weekData(['a', 'a', 'b'], ['x', 'x']);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: WeekContent(data: data)),
        ),
      );
      await tester.pumpAndSettle();
      final dropdown = tester.widget<DropdownButton<String>>(
        find.byType(DropdownButton<String>),
      );
      expect(dropdown.items!.map((item) => item.value), ['a', 'b']);
      expect(tester.widget<TabBar>(find.byType(TabBar)).tabs, hasLength(1));
      expect(data.categories, hasLength(3));
      expect(data.types, hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'weekly filter callbacks keep their original IDs and reset on new data',
    (tester) async {
      final filters = <Map<String, dynamic>>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        final request = jsonDecode(call.arguments as String) as Map;
        filters.add(Map<String, dynamic>.from(jsonDecode(request['params'])));
        return jsonReply({'total': 0, 'list': []});
      });
      Widget screen(WeekData data) => MaterialApp(
        home: Scaffold(body: WeekContent(data: data)),
      );
      await tester.pumpWidget(screen(weekData(['a', 'b'], ['x'])));
      await tester.pumpAndSettle();
      final original = tester.widget<ComicPager>(find.byType(ComicPager));
      tester
          .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
          .onChanged!('b');
      await tester.pumpAndSettle();
      await original.onPage(2);
      expect(filters.last, {'category_id': 'a', 'type_id': 'x', 'page': 2});
      await tester.pumpWidget(screen(weekData(['c'], ['y', 'z'])));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
            .value,
        'c',
      );
      expect(tester.widget<TabBar>(find.byType(TabBar)).tabs, hasLength(2));
      expect(filters.last, {'category_id': 'c', 'type_id': 'z', 'page': 1});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('immediate comment retry failures retain an error owner', (
    tester,
  ) async {
    var requests = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      requests++;
      return failure();
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ComicCommentsList(mode: 'manhua', aid: 1)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(TablerIcons.refreshAlert));
    await tester.pumpAndSettle();
    expect(requests, 2);
    expect(find.byIcon(TablerIcons.refreshAlert), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final api in [true, false]) {
    test(
      '${api ? 'API' : 'CDN'} host ignores a stale reload completion',
      () async {
        final old = Completer<String>();
        var requests = 0;
        messenger.setMockMethodCallHandler(channel, (_) async {
          return ++requests == 1 ? old.future : reply('new.example');
        });
        final reload = api ? reloadApiHosts : reloadCdnHosts;
        final first = reload();
        await pumpEventQueue();
        await reload();
        old.complete(reply('old.example'));
        await first;
        expect(api ? currentApiHostName : currentCdnHostName, 'new.example');
      },
    );
  }

  testWidgets(
    'API selection handles failed persistence without an uncaught error',
    (tester) async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        final request = jsonDecode(call.arguments as String) as Map;
        switch (request['method']) {
          case 'load_api_host_options':
            return jsonReply({
              'official': ['api.example'],
              'custom': [],
            });
          case 'ping':
            return reply('10');
          default:
            return failure();
        }
      });
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: apiHostSetting())),
      );
      await tester.tap(find.text('API分流'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('api.example'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets(
    'favorites clear across account changes and reject old page callbacks',
    (tester) async {
      var activeUser = 1;
      var favoriteRequests = 0;
      final secondLogin = Completer<String>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        final request = jsonDecode(call.arguments as String) as Map;
        switch (request['method']) {
          case 'login':
            return activeUser == 1
                ? jsonReply(user(1).toJson())
                : secondLogin.future;
          case 'load_property':
            return reply('');
          case 'favorite':
          case 'favorites':
            if (request['method'] == 'favorites') favoriteRequests++;
            return jsonReply({
              'total': 0,
              'count': 0,
              'list': [],
              'folder_list': [
                {
                  'FID': activeUser,
                  'UID': activeUser,
                  'name': 'Folder $activeUser',
                },
              ],
            });
          default:
            return failure();
        }
      });
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      var context = tester.element(find.byType(Scaffold));
      await login('one', 'test', context);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const MaterialApp(home: FavoritesScreen()));
      await tester.pumpAndSettle();
      final oldPager = tester.widget<ComicPager>(find.byType(ComicPager));
      final firstCount = favoriteRequests;
      await tester.tap(find.byIcon(TablerIcons.folders));
      await tester.pumpAndSettle();
      expect(find.text('Folder 1 (#1)'), findsOneWidget);
      activeUser = 2;
      context = tester.element(find.byType(FavoritesScreen));
      final loggingIn = login('two', 'test', context);
      await tester.pump();
      expect(find.byType(ComicPager), findsNothing);
      expect(favoriteRequests, firstCount);
      secondLogin.complete(jsonReply(user(2).toJson()));
      await loggingIn;
      await tester.pumpAndSettle();
      final newPager = tester.widget<ComicPager>(find.byType(ComicPager));
      expect(newPager.key, isNot(oldPager.key));
      await expectLater(oldPager.onPage(2), throwsStateError);
      // A dialog opened by the old account must not select its folder later.
      await tester.tap(find.text('Folder 1 (#1)'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ComicPager>(find.byType(ComicPager)).key,
        newPager.key,
      );
      await tester.tap(find.byIcon(TablerIcons.folders));
      await tester.pumpAndSettle();
      expect(find.text('Folder 2 (#2)'), findsOneWidget);
      expect(find.text('Folder 1 (#1)'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'host deletion is single-flight and prevents selecting a removed host',
    (tester) async {
      final removal = Completer<void>();
      var deletes = 0;
      var deleted = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showHostDialog(
                  context: context,
                  title: 'Hosts',
                  manualTitle: 'Custom',
                  load: () async => HostOptions(
                    official: const [],
                    custom: deleted ? const [] : const ['custom.example'],
                  ),
                  ping: (_) async => 10,
                  addCustom: (value) async => value,
                  removeCustom: (_) async {
                    deletes++;
                    await removal.future;
                    deleted = true;
                  },
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final remove = tester
          .widget<IconButton>(find.byType(IconButton))
          .onPressed!;
      remove();
      remove();
      await tester.pump();
      expect(deletes, 1);
      await tester.tap(find.text('custom.example'));
      await tester.pump();
      expect(find.byType(AlertDialog), findsOneWidget);
      removal.complete();
      await tester.pumpAndSettle();
      expect(find.text('custom.example'), findsNothing);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a successful child reply returns and refreshes the same comment page',
    (tester) async {
      final pages = <int>[];
      final replies = <Map<String, dynamic>>[];
      final pendingReplies = <Completer<String>>[];
      var success = false;
      Map<String, dynamic> comment(int page) => {
        'AID': 1,
        'CID': page,
        'UID': 1,
        'username': 'test',
        'nickname': 'Test',
        'likes': 0,
        'gender': '',
        'update_at': '',
        'addtime': '',
        'parent_CID': 0,
        'expinfo': {
          'level_name': '',
          'level': 0,
          'nextLevelExp': 0,
          'exp': '',
          'expPercent': 0,
          'uid': 1,
          'badges': [],
        },
        'name': '',
        'content': 'Page $page ${success ? 'refreshed' : 'parent'}',
        'photo': '?v=0?v=',
        'spoiler': 0,
        'replys': [],
      };
      messenger.setMockMethodCallHandler(channel, (call) async {
        final request = jsonDecode(call.arguments as String) as Map;
        final params = jsonDecode(request['params'] as String) as Map;
        if (request['method'] == 'forum') {
          final page = params['page'] as int;
          pages.add(page);
          return jsonReply({
            'total': 2,
            'list': [comment(page)],
          });
        }
        expect(request['method'], 'child_comment');
        replies.add(Map<String, dynamic>.from(params));
        if (success) {
          final pending = Completer<String>();
          pendingReplies.add(pending);
          return pending.future;
        }
        return jsonReply({
          'msg': success ? '' : 'test rejection',
          'status': success ? 'ok' : 'fail',
          'aid': 1,
          'cid': 3,
          'spoiler': '',
        });
      });
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ComicCommentsList(mode: 'manhua', aid: 1),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('下一页'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Page 2 parent'));
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsOneWidget);

      await tester.tap(find.text('我有话要讲'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(replies, isEmpty);
      expect(pages, [1, 2]);
      expect(find.byType(BackButton), findsOneWidget);

      Future<void> post() async {
        await tester.tap(find.text('我有话要讲'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'New reply');
        await tester.tap(find.text('确认'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
      }

      await post();
      expect(pages, [1, 2]);
      expect(find.byType(BackButton), findsOneWidget);

      success = true;
      await post();
      await post();
      expect(pendingReplies, hasLength(2));
      for (final pending in pendingReplies) {
        pending.complete(
          jsonReply({
            'msg': '',
            'status': 'ok',
            'aid': 1,
            'cid': 3,
            'spoiler': '',
          }),
        );
      }
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      expect(replies, [
        {'aid': 1, 'comment': 'New reply', 'comment_id': 2},
        {'aid': 1, 'comment': 'New reply', 'comment_id': 2},
        {'aid': 1, 'comment': 'New reply', 'comment_id': 2},
      ]);
      expect(pages, [1, 2, 2]);
      expect(find.byType(BackButton), findsNothing);
      expect(find.text('Page 2 refreshed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
