import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/comment_seal.dart';
import 'package:jasmine/basic/entities.dart';
import 'package:jasmine/configs/categories_sort.dart';
import 'package:jasmine/configs/display_jmcode.dart';
import 'package:jasmine/configs/recommend_links.dart';
import 'package:jasmine/configs/search_title_words.dart';
import 'package:jasmine/configs/versions.dart';
import 'package:jasmine/screens/about_screen.dart';
import 'package:jasmine/screens/comment_seal_words_screen.dart';
import 'package:jasmine/screens/comic_info_screen.dart';
import 'package:jasmine/screens/pro_screen.dart';
import 'package:jasmine/screens/pro_oh_screen.dart';
import 'package:jasmine/screens/week_screen.dart';

String reply(String data) =>
    jsonEncode({'error_message': '', 'response_data': data});
String failure() =>
    jsonEncode({'error_message': 'test failure', 'response_data': ''});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() => updateCommentSealWords([]));
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMessageHandler('flutter/assets', null);
    rootBundle.evict('lib/assets/version.txt');
    updateCommentSealWords([]);
  });

  testWidgets('comment keyword edits cannot overwrite an unfinished add', (
    tester,
  ) async {
    updateCommentSealWords(['keep']);
    final pending = Completer<String>();
    final writes = <List<dynamic>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String) as Map;
      final params = jsonDecode(request['params'] as String) as Map;
      writes.add(jsonDecode(params['v'] as String) as List);
      return writes.length == 1 ? pending.future : reply('');
    });
    await tester.pumpWidget(const MaterialApp(home: CommentSealWordsScreen()));
    await tester.enterText(find.byType(TextField), 'added');
    final add = tester
        .widget<IconButton>(find.widgetWithIcon(IconButton, TablerIcons.plus))
        .onPressed!;
    final remove = tester
        .widget<IconButton>(find.widgetWithIcon(IconButton, TablerIcons.trash))
        .onPressed!;
    add();
    remove();
    await tester.pump();
    pending.complete(reply(''));
    await tester.pumpAndSettle();
    expect(writes, [
      ['keep', 'added'],
    ]);
    expect(currentCommentSealWords(), ['keep', 'added']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'comment keyword save may complete after its controller is disposed',
    (tester) async {
      final pending = Completer<String>();
      messenger.setMockMethodCallHandler(channel, (_) => pending.future);
      await tester.pumpWidget(
        const MaterialApp(home: CommentSealWordsScreen()),
      );
      await tester.enterText(find.byType(TextField), 'saved');
      await tester.tap(find.byIcon(TablerIcons.plus));
      await tester.pumpWidget(const SizedBox());
      pending.complete(reply(''));
      await tester.pumpAndSettle();
      expect(currentCommentSealWords(), ['saved']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed comment keyword save keeps input and permits retry', (
    tester,
  ) async {
    var attempts = 0;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => ++attempts == 1 ? failure() : reply(''),
    );
    await tester.pumpWidget(const MaterialApp(home: CommentSealWordsScreen()));
    await tester.enterText(find.byType(TextField), 'retry');
    await tester.tap(find.byIcon(TablerIcons.plus));
    await tester.pumpAndSettle();
    expect(currentCommentSealWords(), isEmpty);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'retry',
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(TablerIcons.plus));
    await tester.pumpAndSettle();
    expect(currentCommentSealWords(), ['retry']);
    await tester.pump(const Duration(seconds: 5));
  });

  for (final oldFails in [false, true]) {
    test(
      'late recommendation response cannot replace the newest links ($oldFails)',
      () async {
        final pending = Completer<String>();
        var requests = 0;
        messenger.setMockMethodCallHandler(
          channel,
          (_) async => ++requests == 1
              ? pending.future
              : reply(jsonEncode({'new': 'https://example.test/new'})),
        );
        final old = initRecommendLinks();
        await pumpEventQueue();
        await initRecommendLinks();
        pending.complete(
          oldFails
              ? failure()
              : reply(jsonEncode({'old': 'https://example.test/old'})),
        );
        await old;
        expect(currentRecommendLinks(), {'new': 'https://example.test/new'});
      },
    );
  }

  for (final category in [false, true]) {
    testWidgets(
      '${category ? 'category sort' : 'weekly list'} owns immediate retry errors',
      (tester) async {
        var requests = 0;
        messenger.setMockMethodCallHandler(channel, (_) async {
          requests++;
          return failure();
        });
        await tester.pumpWidget(
          MaterialApp(
            home: category ? const CategoriesSortScreen() : const WeekScreen(),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('(点击刷新)'));
        await tester.pumpAndSettle();
        expect(requests, 2);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('server setting ignores a successful response after disposal', (
    tester,
  ) async {
    final pending = Completer<String>();
    messenger.setMockMethodCallHandler(channel, (_) => pending.future);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ProServerNameWidget())),
    );
    await tester.pumpWidget(const SizedBox());
    pending.complete(reply('ORI'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('referral username failure has an error owner', (tester) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String) as Map;
      return request['method'] == 'loadLastLoginUsername'
          ? failure()
          : reply('{}');
    });
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ReferralTiles())),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('late referral snapshot cannot erase a newer confirmed result', (
    tester,
  ) async {
    final old = Completer<String>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String) as Map;
      if (request['method'] == 'loadLastLoginUsername') return reply('reader');
      final params = jsonDecode(request['params'] as String) as Map;
      return params['action'] == 'local'
          ? old.future
          : reply(jsonEncode({'referrer': 'new-referrer'}));
    });
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ReferralTiles())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('推荐人'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'new-referrer');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(find.text('new-referrer'), findsOneWidget);
    old.complete(reply('{}'));
    await tester.pumpAndSettle();
    expect(find.text('new-referrer'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets(
    'detail history refresh owns errors while the comments tab is visible',
    (tester) async {
      var history = 0;
      final album = AlbumResponse(
        id: 1,
        name: 'Detail',
        author: [],
        images: [],
        description: '',
        totalViews: 0,
        likes: 0,
        series: [],
        seriesId: 1,
        commentTotal: 0,
        tags: [],
        works: [],
        relatedList: [],
        liked: false,
        isFavorite: false,
      );
      messenger.setMockMethodCallHandler(channel, (call) async {
        final method = jsonDecode(call.arguments as String)['method'];
        switch (method) {
          case 'load_property':
            return reply('');
          case 'album':
            return reply(jsonEncode(album.toJson()));
          case 'find_view_log':
            return ++history == 1 ? reply('null') : failure();
          case 'forum':
            return reply('{"total":0,"list":[]}');
          case 'jm_3x4_cover':
            return reply(File('lib/assets/0.png').absolute.path);
          default:
            return reply('');
        }
      });
      await initDisplayJmcode();
      await initSearchTitleWords();
      await tester.pumpWidget(
        const MaterialApp(home: ComicInfoScreen(1, null)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('评论 (0)'));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(ComicInfoScreen)) as RouteAware;
      state.didPopNext();
      await tester.pumpAndSettle();
      expect(history, 2);
      expect(find.text('评论 (0)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'about screen updates when the background version check completes',
    (tester) async {
      messenger.setMockMessageHandler('flutter/assets', (data) async {
        if (utf8.decode(data!.buffer.asUint8List()) != 'lib/assets/version.txt')
          return null;
        return ByteData.sublistView(Uint8List.fromList(utf8.encode('1.0.0')));
      });
      final pending = Completer<String>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        final method = jsonDecode(call.arguments as String)['method'];
        return method == 'app_config' ? pending.future : reply('');
      });
      await initVersion();
      await tester.pumpWidget(const MaterialApp(home: AboutScreen()));
      expect(
        tester.getSize(find.byIcon(TablerIcons.abc)).width,
        lessThanOrEqualTo(88),
      );
      final checking = autoCheckNewVersion();
      await tester.pump();
      pending.complete(
        reply(
          jsonEncode({'latestVersion': '2.0.0', 'changeLog': 'new changes'}),
        ),
      );
      await checking;
      await tester.pumpAndSettle();
      expect(find.textContaining('2.0.0'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.text('去下载地址'), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        contains('new changes'),
      );
      await tester.pumpWidget(const SizedBox());
      versionEvent.broadcast();
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('support screens bound their status icons on wide layouts', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(channel, (_) async => reply(''));
    for (final screen in [const ProScreen(), const ProOhScreen()]) {
      await tester.pumpWidget(MaterialApp(home: screen));
      await tester.pumpAndSettle();
      final icon = find.byIcon(TablerIcons.bolt);
      expect(tester.getSize(icon).width, lessThanOrEqualTo(72));
      expect(tester.takeException(), isNull);
    }
  });
}
