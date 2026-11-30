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

  test('spreadsheet export preserves nested native request encoding', () async {
    final rows = [
      {'title': '测试漫画', 'jm_code': 'JM123'},
    ];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String);
      expect(request['method'], 'write_favorites_xlsx');
      expect(jsonDecode(request['params']), {'dir': '/tmp', 'rows': rows});
      return jsonEncode({
        'response_data': jsonEncode('/tmp/export.xlsx'),
        'error_message': '',
      });
    });
    expect(await methods.writeFavoritesXlsx('/tmp', rows), '/tmp/export.xlsx');
  });

  test('queued spreadsheet export keeps the submitted row values', () async {
    final busy = Completer<String>();
    final started = Completer<void>();
    late List<dynamic> received;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String);
      if (request['method'] == 'sync_webdav') {
        started.complete();
        return busy.future;
      }
      received = jsonDecode(request['params'])['rows'];
      return jsonEncode({
        'response_data': jsonEncode('/tmp/x.xlsx'),
        'error_message': '',
      });
    });
    final blocker = methods.webDavSync({});
    await started.future;
    final row = <String, dynamic>{'title': 'original'};
    final rows = [row];
    final export = methods.writeFavoritesXlsx('/tmp', rows);
    row['title'] = 'later';
    rows.clear();
    busy.complete(jsonEncode({'response_data': '', 'error_message': ''}));
    await blocker;
    await export;
    expect(received, [
      {'title': 'original'},
    ]);
  });

  test('large download history decodes ordered complete albums', () async {
    final base = DownloadAlbum(
      id: 1,
      name: '大图',
      author: '[]',
      tags: '[]',
      works: '[]',
      description: 'x' * 70000,
      dlSquareCoverStatus: 1,
      dl_3x4CoverStatus: 1,
      dlStatus: 1,
      imageCount: 7,
      dledImageCount: 7,
    ).toJson();
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => jsonEncode({
        'response_data': jsonEncode([
          base,
          {...base, 'id': 2, 'dl_status': 0},
        ]),
        'error_message': '',
      }),
    );
    final result = await methods.allDownloads();
    expect(result.map((e) => e.id), [1, 2]);
    expect(result.last.description.length, 70000);
    expect(result.last.dlStatus, 0);
  });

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
