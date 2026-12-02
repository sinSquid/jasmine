import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/entities.dart';
import 'package:jasmine/configs/display_jmcode.dart';
import 'package:jasmine/configs/pager_column_number.dart';
import 'package:jasmine/configs/pager_cover_rate.dart';
import 'package:jasmine/configs/pager_view_mode.dart';
import 'package:jasmine/configs/search_title_words.dart';
import 'package:jasmine/screens/components/comic_info_card.dart';
import 'package:jasmine/screens/components/comic_list.dart';
import 'package:jasmine/screens/components/images.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('large comic lists build visible cells on demand', (
    tester,
  ) async {
    var viewMode = 'PagerViewMode.cover';
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String) as Map;
      expect(request['method'], 'load_property');
      final values = {
        'pager_column_number': '3',
        'pager_cover_rate': 'PagerCoverRate.rate3x4',
        'pager_view_mode': viewMode,
      };
      return jsonEncode({
        'error_message': '',
        'response_data': values[request['params']] ?? '',
      });
    });

    await initPagerColumnCount();
    await initPagerCoverRate();
    final category = ComicSimpleCategory(id: '1', title: 'Test');
    final comics = List<ComicBasic>.generate(
      500,
      (index) => ComicSimple(
        id: index,
        author: '',
        description: '',
        name: 'Comic $index',
        image: '',
        category: category,
        categorySub: category,
        sealed: true,
      ),
    );

    for (final mode in PagerViewMode.values) {
      viewMode = mode.toString();
      await initPagerViewMode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ComicList(key: ValueKey(mode), data: comics),
          ),
        ),
      );
      await tester.pump();
      if (mode == PagerViewMode.info) {
        final list = tester.widget<ListView>(find.byType(ListView));
        expect(list.childrenDelegate, isA<SliverChildBuilderDelegate>());
      } else {
        final grid = tester.widget<GridView>(find.byType(GridView));
        expect(grid.childrenDelegate, isA<SliverChildBuilderDelegate>());
      }
      expect(find.text('Comic 499'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a failed detail reuses the square cover from its list', (
    tester,
  ) async {
    final requests = <String>[];
    final cover = File('lib/assets/ic_launcher.png').absolute.path;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String) as Map;
      final method = request['method'] as String;
      if (method == 'jm_square_cover' || method == 'jm_3x4_cover') {
        requests.add(method);
      }
      final settings = {
        'pager_column_number': '3',
        'pager_cover_rate': 'PagerCoverRate.rateSquare',
        'pager_view_mode': 'PagerViewMode.cover',
      };
      return jsonEncode({
        'error_message': method == 'album' || method == 'jm_3x4_cover'
            ? 'fixture unavailable'
            : '',
        'response_data': switch (method) {
          'load_property' => settings[request['params']] ?? '',
          'jm_square_cover' => cover,
          _ => '',
        },
      });
    });
    await initPagerColumnCount();
    await initPagerCoverRate();
    await initPagerViewMode();
    await initDisplayJmcode();
    await initSearchTitleWords();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ComicList(
            data: [
              ComicBasic(
                id: 832,
                author: 'List author',
                description: '',
                name: 'Square cover',
                image: '',
              ),
            ],
          ),
        ),
      ),
    );
    Future<void> expectDecoded(Finder cover) async {
      final frames = find.descendant(
        of: cover,
        matching: find.byType(RawImage),
      );
      bool hasImage() => tester
          .widgetList<RawImage>(frames)
          .any((frame) => frame.image != null);
      for (var i = 0; i < 30 && !hasImage(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(hasImage(), isTrue);
    }

    await tester.pumpAndSettle();
    final square = find.byType(JMSquareCover);
    await expectDecoded(square);
    await tester.tap(square);
    await tester.pumpAndSettle();
    expect(find.byIcon(TablerIcons.refreshAlert), findsOneWidget);
    final detailCover = find.descendant(
      of: find.byType(ComicInfoCard),
      matching: square,
    );
    expect(detailCover, findsOneWidget);
    await expectDecoded(detailCover);
    expect(requests, ['jm_square_cover']);
    expect(tester.takeException(), isNull);
  });
}
