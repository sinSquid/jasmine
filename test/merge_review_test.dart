import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/screens/favorites_export_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('methods');
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets(
    'export locks before username lookup and tolerates route disposal',
    (tester) async {
      final login = Completer<String>();
      var reads = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        reads++;
        return jsonEncode({
          'response_data': await login.future,
          'error_message': '',
        });
      });
      await tester.pumpWidget(const MaterialApp(home: FavoritesExportScreen()));
      final start = tester
          .widget<MaterialButton>(find.widgetWithText(MaterialButton, '开始导出'))
          .onPressed!;
      start();
      start();
      await tester.pump();
      expect(reads, 1);
      await tester.pumpWidget(const SizedBox());
      login.complete('reader');
      await tester.pump();
      expect(reads, 1);
      expect(tester.takeException(), isNull);
    },
  );

  test('download progress ignores completed albums', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => jsonEncode({
        'response_data': jsonEncode([
          {'dl_status': 1},
          {'dl_status': 0, 'image_count': 8, 'dled_image_count': 2},
          {'dl_status': 0, 'image_count': 12, 'dled_image_count': 4},
        ]),
        'error_message': '',
      }),
    );
    expect(await methods.downloadProgress(), (
      count: 2,
      downloaded: 6,
      total: 20,
    ));
  });
}
