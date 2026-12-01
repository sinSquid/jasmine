import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/configs/app_font_size.dart';
import 'package:jasmine/configs/hide_announcement.dart';
import 'package:jasmine/configs/pager_column_number.dart';
import 'package:jasmine/configs/versions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('invalid saved settings use safe startup defaults', (
    tester,
  ) async {
    final values = <String, String>{
      'checkVersionPeriod': 'invalid',
      'pager_column_number': 'invalid',
      'FontSizeAdjustType.fontSizeAdjustCommentContent': 'invalid',
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String) as Map;
      expect(request['method'], 'load_property');
      return jsonEncode({
        'error_message': '',
        'response_data': values[request['params']] ?? '',
      });
    });

    await initVersion();
    await initPagerColumnCount();
    await initFontSizeAdjust();
    expect(pagerColumnNumber, 4);
    expect(
      currentFontSizeAdjust(FontSizeAdjustType.fontSizeAdjustCommentContent),
      0,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              autoUpdateCheckSetting(),
              fontSizeAdjustSetting(
                FontSizeAdjustType.fontSizeAdjustCommentContent,
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('自动检查更新已开启'), findsOneWidget);
    expect(tester.takeException(), isNull);

    values['pager_column_number'] = '99';
    values['FontSizeAdjustType.fontSizeAdjustCommentContent'] = '-99';
    await initPagerColumnCount();
    await initFontSizeAdjust();
    expect(pagerColumnNumber, 10);
    expect(
      currentFontSizeAdjust(FontSizeAdjustType.fontSizeAdjustCommentContent),
      -5,
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  test(
    'update configuration rejects non-web links and invalid version numbers',
    () async {
      rootBundle.clear();
      messenger.setMockMessageHandler(
        'flutter/assets',
        (_) async =>
            ByteData.sublistView(Uint8List.fromList(utf8.encode('v1.7.27'))),
      );
      addTearDown(() {
        messenger.setMockMessageHandler('flutter/assets', null);
        rootBundle.clear();
      });
      var remote = '1.8.1';
      var link = 'https://updates.example.invalid/jasmine';
      messenger.setMockMethodCallHandler(channel, (call) async {
        final request = jsonDecode(call.arguments as String) as Map;
        final data = request['method'] == 'app_config'
            ? jsonEncode({'latestVersion': remote, 'downloadUrl': link})
            : '';
        return jsonEncode({'error_message': '', 'response_data': data});
      });
      await initVersion();
      await autoCheckNewVersion();
      expect(latestVersion, '1.8.1');
      expect(latestDownloadUrl(), link);

      remote = '9999999999999999999999.0.0';
      link = 'file:///tmp/update-placeholder';
      await autoCheckNewVersion();
      expect(latestVersion, isNull);
      expect(Uri.parse(latestDownloadUrl()).scheme, 'https');
    },
  );

  testWidgets('saving announcement preference tolerates leaving settings', (
    tester,
  ) async {
    final save = Completer<String>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String) as Map;
      if (request['method'] == 'save_property') return save.future;
      return jsonEncode({'error_message': '', 'response_data': ''});
    });
    await initHideAnnouncement();
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: hideAnnouncementSetting())),
    );
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpWidget(const SizedBox.shrink());
    save.complete(jsonEncode({'error_message': '', 'response_data': ''}));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
