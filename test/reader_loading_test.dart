import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/configs/reader_type.dart';
import 'package:jasmine/configs/reader_direction.dart';
import 'package:jasmine/configs/ignore_view_log.dart';
import 'package:jasmine/screens/comic_reader_screen.dart';
import 'package:jasmine/screens/components/fading_reader_image.dart';
import 'package:jasmine/screens/components/images.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  String reply(String value) =>
      jsonEncode({'error_message': '', 'response_data': value});
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  for (final mode in [ReaderType.webtoon, ReaderType.webToonFreeZoom]) {
    testWidgets(
      '$mode updates only its image cell and preloads outside the viewport',
      (tester) async {
        // Fit two portrait placeholders so a sibling rebuild can be observed.
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(400, 900);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final directory = (await tester.runAsync(() async {
          final directory = await Directory.systemTemp.createTemp(
            'jasmine-reader-loading-',
          );
          final pixels = base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
          );
          // Only nearby files exist; a 1000-page chapter must remain lazy.
          for (var index = 0; index < 20; index++) {
            await File('${directory.path}/$index.png').writeAsBytes(pixels);
          }
          return directory;
        }))!;
        addTearDown(() => directory.delete(recursive: true));
        final dimensions = <String, Completer<String>>{};
        final requested = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          final request = jsonDecode(call.arguments as String) as Map;
          switch (request['method']) {
            case 'load_property':
              return reply(
                {
                      'readerType': '$mode',
                      'readerDirection': 'ReaderDirection.topToBottom',
                      'ignoreVewLog': 'true',
                    }[request['params']] ??
                    '',
              );
            case 'jm_page_image':
              final name =
                  jsonDecode(request['params'] as String)['image_name']
                      as String;
              requested.add(name);
              return reply('${directory.path}/$name.png');
            case 'image_size':
              return dimensions
                  .putIfAbsent(
                    request['params'] as String,
                    Completer<String>.new,
                  )
                  .future;
            default:
              return reply('');
          }
        });
        await methods.init();
        await initReaderType();
        await initReaderDirection();
        await initIgnoreVewLog();
        await tester.pumpWidget(
          MaterialApp(
            home: ComicReaderScreen(
              comic: ComicBasic(
                id: 1,
                author: '',
                description: '',
                name: '',
                image: '',
              ),
              series: [],
              chapterId: 1,
              initRank: 0,
              loadChapter: (_) async => ChapterResponse(
                id: 1,
                series: [],
                tags: '',
                name: '',
                images: List.generate(1000, (i) => '$i'),
                seriesId: 1,
                isFavorite: false,
                liked: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final cells = tester
            .widgetList<JMPageImage>(find.byType(JMPageImage))
            .toList();
        expect(cells.length, greaterThan(1));
        expect(cells.length, lessThan(20));
        expect(cells.first.height, closeTo(cells.first.width! / 0.75, 0.001));
        final second = cells[1];
        cells.first.onTrueSize!(const Size(1000, 500));
        await tester.pump();
        final secondAfter = tester
            .widgetList<JMPageImage>(find.byType(JMPageImage))
            .firstWhere((image) => image.imageName == second.imageName);
        expect(
          identical(second, secondAfter),
          isTrue,
          reason: 'A size update must not rebuild neighboring image widgets',
        );
        for (var step = 0; step < 20; step++) {
          for (final pending in dimensions.values.toList()) {
            if (!pending.isCompleted)
              pending.complete(reply('{"w":1000,"h":500}'));
          }
          await tester.pump();
          // Cache hits validate files asynchronously. FakeAsync pumps alone do
          // not deliver real file-system work or the subsequent decoder events.
          await tester.runAsync(() => pumpEventQueue());
        }
        // Warmup reaches the sixth following image while the 1000-page chapter
        // still builds and requests only a small neighborhood.
        expect(requested.toSet().contains('6'), isTrue);
        expect(requested.toSet().length, lessThan(20));
        await tester.pumpWidget(const SizedBox());
        for (final pending in dimensions.values) {
          if (!pending.isCompleted)
            pending.complete(reply('{"w":1000,"h":500}'));
        }
        await tester.runAsync(() => pumpEventQueue());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('free zoom decodes for the screen before sharpening a zoom', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final directory = (await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('jasmine-zoom-');
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.orange, BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(1600, 5000);
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      image.dispose();
      picture.dispose();
      await File('${directory.path}/long.png').writeAsBytes(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      );
      return directory;
    }))!;
    addTearDown(() => directory.delete(recursive: true));
    var fileRequests = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String) as Map;
      switch (request['method']) {
        case 'load_property':
          return reply(switch (request['params']) {
            'readerType' => '${ReaderType.webToonFreeZoom}',
            'readerDirection' => 'ReaderDirection.topToBottom',
            'ignoreVewLog' => 'true',
            _ => '',
          });
        case 'jm_page_image':
          fileRequests++;
          return reply('${directory.path}/long.png');
        case 'image_size':
          return reply('{"w":1600,"h":5000}');
        default:
          return reply('');
      }
    });
    await methods.init();
    await initReaderType();
    await initReaderDirection();
    await initIgnoreVewLog();
    await tester.pumpWidget(
      MaterialApp(
        home: ComicReaderScreen(
          comic: ComicBasic(
            id: 909,
            author: '',
            description: '',
            name: '',
            image: '',
          ),
          series: const [],
          chapterId: 909,
          initRank: 0,
          loadChapter: (_) async => ChapterResponse(
            id: 909,
            series: [],
            tags: '',
            name: '',
            images: ['long.png'],
            seriesId: 909,
            isFavorite: false,
            liked: false,
          ),
        ),
      ),
    );
    final faded = find.descendant(
      of: find.byType(JMPageImage),
      matching: find.byType(FadingReaderImage),
    );
    final frame = find.descendant(of: faded, matching: find.byType(RawImage));
    Future<void> waitForWidth(int width) async {
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 16));
        if (frame.evaluate().isNotEmpty &&
            tester.widget<RawImage>(frame).image?.width == width) {
          return;
        }
      }
      expect(tester.widget<RawImage>(frame).image?.width, width);
    }

    await tester.pumpAndSettle();
    final provider =
        tester.widget<FadingReaderImage>(faded).image! as BoundedFileImage;
    expect(provider.targetWidth, 400);
    await waitForWidth(400);
    expect(tester.widget<RawImage>(frame).image?.height, 1250);
    const tap = Offset(200, 450);
    await tester.tapAt(tap);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(tap);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 260));
    await waitForWidth(800);
    expect(tester.widget<RawImage>(frame).image?.height, 2500);
    expect(
      (tester.widget<FadingReaderImage>(faded).image! as BoundedFileImage)
          .targetWidth,
      800,
    );
    expect(fileRequests, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
