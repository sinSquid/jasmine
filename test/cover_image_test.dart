import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/screens/components/images.dart';
import 'package:jasmine/screens/components/fading_reader_image.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('a failed cover keeps the error icon smaller than the tile', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      return jsonEncode({
        'error_message': 'fixture unavailable',
        'response_data': '',
      });
    });
    for (final (width, height) in [
      (160.0, 210.0),
      (96.0, 96.0),
      (28.0, 38.0),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: width == height
                  ? JMSquareCover(comicId: 802, width: width, height: height)
                  : JM3x4Cover(comicId: 801, width: width, height: height),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final icon = find.byIcon(TablerIcons.alertCircle);
      expect(icon, findsOneWidget);
      final size = tester.getSize(icon).width;
      expect(size, lessThanOrEqualTo(24));
      expect(size, lessThanOrEqualTo(width / 2));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('covers decode at display size and refresh when cells are reused', (
    tester,
  ) async {
    final directory = (await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('jasmine-cover-');
      final file = File('${directory.path}/cover.png');
      await file.writeAsBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
        ),
      );
      return directory;
    }))!;
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/cover.png');

    final requested = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String) as Map;
      expect(request['method'], 'jm_3x4_cover');
      requested.add(request['params'] as String);
      return jsonEncode({'error_message': '', 'response_data': file.path});
    });

    Widget cover(int id) => MaterialApp(
      home: Scaffold(body: JM3x4Cover(comicId: id, width: 100, height: 133)),
    );

    await tester.pumpWidget(cover(1));
    await tester.pumpAndSettle();
    final image = tester.widget<FadingReaderImage>(
      find.byType(FadingReaderImage),
    );
    expect(image.image, isA<BoundedFileImage>());
    expect(
      (image.image as BoundedFileImage).targetWidth,
      (100 * tester.view.devicePixelRatio).ceil().clamp(1, 2048),
    );

    await tester.pumpWidget(cover(2));
    await tester.pumpAndSettle();
    expect(requested, ['1', '2']);

    // Going back to an evicted list cell should reuse the resolved path.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(cover(1));
    await tester.runAsync(() => pumpEventQueue());
    await tester.pumpAndSettle();
    expect(requested, ['1', '2']);
    expect(tester.takeException(), isNull);
  });
}
