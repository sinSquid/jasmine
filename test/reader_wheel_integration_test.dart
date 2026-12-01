import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/configs/ignore_view_log.dart';
import 'package:jasmine/configs/reader_direction.dart';
import 'package:jasmine/configs/reader_type.dart';
import 'package:jasmine/configs/reader_wheel.dart';
import 'package:jasmine/screens/comic_reader_screen.dart';
import 'package:photo_view/photo_view_gallery.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  String reply(String value) =>
      jsonEncode({'error_message': '', 'response_data': value});
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  for (final mode in [ReaderType.gallery, ReaderType.twoPageGallery]) {
    testWidgets('$mode wheel paging resumes on a fresh page after zooming', (
      tester,
    ) async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        final request = jsonDecode(call.arguments as String) as Map;
        switch (request['method']) {
          case 'load_property':
            return reply(
              {
                    'readerType': '$mode',
                    'readerDirection': '${ReaderDirection.leftToRight}',
                    'readerWheelNoAnimation': 'true',
                    'readerWheelEventsPerPage': '1',
                  }[request['params']] ??
                  '',
            );
          case 'jm_page_image':
            return reply('/missing-wheel-test-image');
          default:
            return reply('');
        }
      });
      await initReaderType();
      await initReaderDirection();
      await initReaderWheel();
      await initIgnoreVewLog();
      await tester.pumpWidget(
        MaterialApp(
          home: ComicReaderScreen(
            comic: ComicBasic(
              id: 32,
              author: '',
              description: '',
              name: 'test',
              image: '',
            ),
            series: const [],
            chapterId: 32,
            initRank: 0,
            loadChapter: (_) async => ChapterResponse(
              id: 32,
              series: const [],
              tags: '',
              name: 'test',
              images: List.generate(20, (i) => '$i'),
              seriesId: 32,
              isFavorite: false,
              liked: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final finder = find.byType(PhotoViewGallery);
      final controller = tester
          .widget<PhotoViewGallery>(finder)
          .pageController!;
      await tester.tap(finder);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(finder);
      await tester.pumpAndSettle();
      Future<void> wheel() async {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: tester.getCenter(finder),
            kind: PointerDeviceKind.mouse,
            scrollDelta: const Offset(0, 30),
          ),
        );
        await tester.pumpAndSettle();
      }

      await wheel();
      expect(controller.page, 0, reason: 'Zoomed pages keep panning priority');
      controller.jumpToPage(2);
      await tester.pumpAndSettle();
      expect(controller.page, 2);
      await wheel();
      expect(controller.page, 3);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
