import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/entities.dart';
import 'package:jasmine/basic/offline_downloads.dart';
import 'package:jasmine/configs/ignore_view_log.dart';
import 'package:jasmine/configs/reader_direction.dart';
import 'package:jasmine/configs/reader_type.dart';
import 'package:jasmine/screens/bookshelf_screen.dart';
import 'package:jasmine/screens/comic_reader_screen.dart';
import 'package:jasmine/screens/comic_search_screen.dart';
import 'package:jasmine/screens/download_album_screen.dart';
import 'package:jasmine/screens/downloads_screen.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

class _EmptyDownloads extends OfflineDownloads {
  @override
  Future<void> init() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('methods');

  testWidgets('offline shelf keeps legacy downloads and management local', (
    tester,
  ) async {
    const bookId = 72;
    const chapterId = 73;
    const title = '旧下载示例';
    const tag = '本地分类';
    final requests = <String>[];
    final downloads = _EmptyDownloads();
    addTearDown(downloads.dispose);
    final album = DownloadAlbum(
      id: bookId,
      name: title,
      author: '[]',
      tags: jsonEncode([tag]),
      works: '[]',
      description: '',
      dlSquareCoverStatus: 0,
      dl_3x4CoverStatus: 0,
      dlStatus: 1,
      imageCount: 1,
      dledImageCount: 1,
    );
    final selection = DownloadCreate(
      album: DownloadCreateAlbum(
        id: bookId,
        name: title,
        author: [],
        tags: [tag],
        works: [],
        description: '',
      ),
      chapters: [DownloadCreateChapter(id: chapterId, name: '样例章', sort: '1')],
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = jsonDecode(call.arguments as String) as Map;
      final method = request['method'] as String;
      requests.add(method);
      final String data = switch (method) {
        'all_downloads' => jsonEncode([album.toJson()]),
        'download_by_id' => jsonEncode(selection.toJson()),
        'find_view_log' => 'null',
        'dl_image_by_chapter_id' => jsonEncode([
          DlImage(
            albumId: bookId,
            chapterId: chapterId,
            imageIndex: 0,
            name: 'offline-boundary.png',
            key: '',
            dlStatus: 1,
            width: 192,
            height: 192,
          ).toJson(),
        ]),
        'jm_page_image' => File('lib/assets/ic_launcher.png').absolute.path,
        'image_size' => '{"w":192,"h":192}',
        'load_property' when request['params'] == 'ignoreVewLog' => 'true',
        _ => '',
      };
      return jsonEncode({'error_message': '', 'response_data': data});
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await initIgnoreVewLog();
    await initReaderDirection();
    await initReaderType();

    await tester.pumpWidget(
      MaterialApp(home: BookshelfScreen.offline(offline: downloads)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shelf-72')));
    await tester.pumpAndSettle();
    expect(find.byType(DownloadAlbumScreen), findsOneWidget);
    expect(find.byIcon(TablerIcons.world), findsNothing);
    await tester.tap(find.text(tag));
    await tester.pumpAndSettle();
    expect(find.byType(ComicSearchScreen), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('管理下载'));
    await tester.pumpAndSettle();
    expect(find.byType(DownloadsScreen), findsOneWidget);
    expect(find.byIcon(TablerIcons.fileImport), findsOneWidget);
    expect(find.byIcon(TablerIcons.fileExport), findsOneWidget);

    await tester.tap(find.byIcon(TablerIcons.fileExport));
    await tester.pumpAndSettle();
    expect(find.text('批量导出'), findsOneWidget);
    expect(find.text(title), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('DOWNLOAD:72')));
    await tester.pumpAndSettle();
    expect(find.byType(DownloadAlbumScreen), findsOneWidget);
    expect(find.byIcon(TablerIcons.world), findsNothing);
    await tester.tap(find.text('从头开始'));
    await tester.pumpAndSettle();
    final reader = tester.widget<ComicReaderScreen>(
      find.byType(ComicReaderScreen),
    );
    expect(reader.chapterId, chapterId);
    expect(reader.offline, isTrue);
    expect(requests, contains('dl_image_by_chapter_id'));
    expect(requests, isNot(contains('jm_3x4_cover')));
    expect(requests, isNot(contains('album')));
    expect(requests, isNot(contains('chapter')));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
