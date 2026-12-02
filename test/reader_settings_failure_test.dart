import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/configs/reader_type.dart';
import 'package:jasmine/configs/reader_direction.dart';
import 'package:jasmine/configs/reader_side_inset.dart';
import 'package:jasmine/configs/reader_wheel.dart';
import 'package:jasmine/screens/comic_reader_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('methods');
  final stored = <String, String>{};
  String? failKey;
  Completer<void>? pending;
  var writes = 0;
  setUp(() async {
    stored.clear();
    failKey = null;
    pending = null;
    writes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String) as Map;
      if (request['method'] == 'load_property') {
        return jsonEncode({
          'error_message': '',
          'response_data': stored[request['params']] ?? '',
        });
      }
      if (request['method'] != 'save_property') {
        return jsonEncode({'error_message': '', 'response_data': ''});
      }
      final params = jsonDecode(request['params'] as String) as Map;
      writes++;
      await pending?.future;
      if (params['k'] == failKey) {
        return jsonEncode({
          'error_message': 'test save failed',
          'response_data': '',
        });
      }
      stored[params['k'] as String] = params['v'] as String;
      return jsonEncode({'error_message': '', 'response_data': ''});
    });
    await initReaderWheel();
    await initReaderSideInset();
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('failed wheel switch save preserves its effective value', () async {
    failKey = 'readerWheelNoAnimation';
    await expectLater(setReaderWheelNoAnimation(true), throwsStateError);
    expect(readerWheelNoAnimation(), isFalse);
    failKey = null;
    await setReaderWheelNoAnimation(true);
    expect(readerWheelNoAnimation(), isTrue);
    expect(stored['readerWheelNoAnimation'], 'true');
  });

  test(
    'partially saved inset mode stays consistent after reinitialization',
    () async {
      await setReaderSideInsetMode(ReaderSideInsetMode.size);
      await setReaderSideInsetPortrait(100);
      await setReaderSideInsetLandscape(120);
      failKey = 'readerSideInsetPortrait';
      final notifications = readerSideInsetListenable.value;
      await expectLater(
        setReaderSideInsetMode(ReaderSideInsetMode.percent),
        throwsStateError,
      );
      expect(readerSideInsetMode, ReaderSideInsetMode.percent);
      expect(readerSideInsetPortrait, 30);
      expect(readerSideInsetLandscape, 30);
      expect(readerSideInsetListenable.value, notifications + 1);
      await initReaderSideInset();
      expect(readerSideInsetMode, ReaderSideInsetMode.percent);
      expect(readerSideInsetPortrait, 30);
      expect(readerSideInsetLandscape, 30);
    },
  );

  test(
    'failed side-inset mode save preserves mode and both dimensions',
    () async {
      await setReaderSideInsetMode(ReaderSideInsetMode.size);
      await setReaderSideInsetPortrait(100);
      await setReaderSideInsetLandscape(120);
      failKey = 'readerSideInsetMode';
      await expectLater(
        setReaderSideInsetMode(ReaderSideInsetMode.percent),
        throwsStateError,
      );
      expect(readerSideInsetMode, ReaderSideInsetMode.size);
      expect(readerSideInsetPortrait, 100);
      expect(readerSideInsetLandscape, 120);
    },
  );

  testWidgets('failed wheel mode selection is handled and keeps the old mode', (
    tester,
  ) async {
    failKey = 'readerWheelMode';
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ReaderWheelSettings())),
    );
    await tester.tap(find.text('滚轮翻页方式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('按距离'));
    await tester.pumpAndSettle();
    expect(readerWheelMode, ReaderWheelMode.page);
    expect(find.text('滚轮设置保存失败，请重试'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wheel save blocks duplicate actions and handles disposal', (
    tester,
  ) async {
    pending = Completer<void>();
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ReaderWheelSettings())),
    );
    final callback = tester
        .widget<SwitchListTile>(find.byType(SwitchListTile))
        .onChanged!;
    callback(true);
    callback(true);
    await tester.pump();
    expect(writes, 1);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
      isNull,
    );
    await tester.pumpWidget(const SizedBox());
    pending!.complete();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  for (final switchControl in [false, true]) {
    testWidgets(
      'reader panel handles failed ${switchControl ? "switch" : "choice"} save',
      (tester) async {
        stored['readerType'] = '${ReaderType.gallery}';
        await initReaderType();
        await initReaderDirection();
        failKey = switchControl ? 'readerWheelNoAnimation' : 'readerDirection';
        pending = Completer<void>();
        await tester.pumpWidget(
          MaterialApp(
            home: ComicReaderScreen(
              comic: ComicBasic(
                id: 901,
                author: '',
                description: '',
                name: '',
                image: '',
              ),
              series: const [],
              chapterId: 901,
              initRank: 0,
              loadChapter: (_) async => ChapterResponse(
                id: 901,
                series: const [],
                tags: '',
                name: '',
                images: ['one'],
                seriesId: 901,
                isFavorite: false,
                liked: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(TablerIcons.dots));
        await tester.pumpAndSettle();
        if (switchControl) {
          await tester.scrollUntilVisible(
            find.text('取消滚轮翻页动画'),
            200,
            scrollable: find.descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            ),
          );
          final toggle = find.descendant(
            of: find.widgetWithText(ListTile, '取消滚轮翻页动画'),
            matching: find.byType(Switch),
          );
          final save = tester.widget<Switch>(toggle).onChanged!;
          save(true);
          save(true);
        } else {
          await tester.tap(find.text('阅读方向'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('从左到右'));
        }
        await tester.pump();
        expect(writes, 1);
        pending!.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('设置保存失败，请重试'), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(readerWheelNoAnimation(), isFalse);
        expect(currentReaderDirection, ReaderDirection.topToBottom);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      },
    );
  }

  testWidgets('side-inset mode failure is handled and keeps the panel usable', (
    tester,
  ) async {
    failKey = 'readerSideInsetMode';
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ReaderSideInsetSettings())),
    );
    await tester.tap(find.text('两侧留白方式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('固定尺寸'));
    await tester.pumpAndSettle();
    expect(readerSideInsetMode, ReaderSideInsetMode.percent);
    expect(find.text('留白保存失败，请重试'), findsOneWidget);
    expect(
      tester
          .widgetList<Slider>(find.byType(Slider))
          .every((slider) => slider.onChanged != null),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
}
