import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/entities.dart';
import 'package:jasmine/configs/categories_sort.dart';
import 'package:jasmine/configs/login.dart';
import 'package:jasmine/screens/comic_info_screen.dart';
import 'package:jasmine/screens/components/comic_info_card.dart';

String reply(String data) =>
    jsonEncode({'error_message': '', 'response_data': data});
String failure() =>
    jsonEncode({'error_message': 'test failure', 'response_data': ''});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets(
    'credential retry cannot start a second read before the first finishes',
    (tester) async {
      var reads = 0;
      final pending = Completer<String>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        final method = jsonDecode(call.arguments as String)['method'];
        if (method == 'load_username') {
          reads++;
          if (reads == 1) return failure();
          return reads == 2 ? pending.future : failure();
        }
        return reply('test password');
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => loginDialog(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final retry = tester
          .widget<TextButton>(find.widgetWithText(TextButton, '凭据读取失败，点击重试'))
          .onPressed!;
      retry();
      retry();
      await tester.pump();
      pending.complete(reply('saved user'));
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(find.text('saved user'), findsOneWidget);
      expect(find.text('凭据读取失败，点击重试'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'category selection cannot change while its saved snapshot is pending',
    (tester) async {
      final pending = Completer<String>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        final method = jsonDecode(call.arguments as String)['method'];
        return method == 'save_property' ? pending.future : reply('[]');
      });
      await initCategoriesSort();
      await tester.pumpWidget(
        MaterialApp(
          home: CategoriesSortPanel([
            Categories(id: 1, name: 'Alpha', slug: 'a', totalAlbums: 0),
            Categories(id: 2, name: 'Beta', slug: 'b', totalAlbums: 0),
          ]),
        ),
      );
      await tester.tap(find.text('Alpha'));
      await tester.tap(find.byIcon(Icons.save));
      await tester.pump();
      await tester.tap(find.text('Beta'));
      await tester.pump();
      final changedWhileSaving = find.text('2').evaluate().isNotEmpty;
      pending.complete(failure());
      await tester.pumpAndSettle();
      expect(changedWhileSaving, isFalse);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets(
    'detail album retry owns an immediate failure before rebuilding',
    (tester) async {
      var requests = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final method = jsonDecode(call.arguments as String)['method'];
        expect(method, 'album');
        requests++;
        return failure();
      });
      await tester.pumpWidget(
        const MaterialApp(home: ComicInfoScreen(1, null)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.sync_problem));
      await tester.pumpAndSettle();
      expect(requests, 2);
      expect(find.byIcon(Icons.sync_problem), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('finishing category save after Back keeps the underlying page', (
    tester,
  ) async {
    final pending = Completer<String>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      final method = jsonDecode(call.arguments as String)['method'];
      return method == 'save_property' ? pending.future : reply('[]');
    });
    await initCategoriesSort();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const Scaffold(body: Text('Home')),
      ),
    );
    navigator.currentState!.push<void>(
      MaterialPageRoute(
        builder: (_) => const Scaffold(body: Text('Categories')),
      ),
    );
    await tester.pumpAndSettle();
    navigator.currentState!.push<void>(
      MaterialPageRoute(
        builder: (_) => CategoriesSortPanel([
          Categories(id: 1, name: 'Alpha', slug: 'a', totalAlbums: 0),
        ]),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.save));
    await tester.binding.handlePopRoute();
    pending.complete(reply(''));
    await tester.pumpAndSettle();
    expect(find.text('Categories'), findsOneWidget);
    expect(find.byType(CategoriesSortPanel), findsNothing);
  });

  testWidgets('out of range date metadata cannot break the comic card', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => reply(File('lib/assets/0.png').absolute.path),
    );
    final comic = ComicBasic(
      id: 1,
      author: '',
      description: '',
      name: 'Still readable',
      image: '',
      updateAt: 8640000000000001,
      addtime: -9223372036854775808,
    );
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: ComicInfoCard(comic))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Still readable'), findsOneWidget);
    expect(find.text('更新: 未知  |  发布: 未知'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
