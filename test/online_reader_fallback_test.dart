import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/basic/native_call_scheduler.dart';
import 'package:jasmine/configs/display_jmcode.dart';
import 'package:jasmine/configs/ignore_view_log.dart';
import 'package:jasmine/configs/reader_direction.dart';
import 'package:jasmine/configs/reader_type.dart';
import 'package:jasmine/configs/search_title_words.dart';
import 'package:jasmine/screens/comic_info_screen.dart';
import 'package:jasmine/screens/comic_reader_screen.dart';
import 'package:jasmine/screens/components/content_error.dart';
import 'package:jasmine/screens/components/content_loading.dart';

const _album = 405;
const _first = 406;
const _second = 407;
final _series = [
  Series(id: _first, name: '样例一', sort: '1'),
  Series(id: _second, name: '样例二', sort: '2'),
];
const _android = TargetPlatformVariant({TargetPlatform.android});
const _channel = MethodChannel('methods');
final _imagePath = File('lib/assets/ic_launcher.png').absolute.path;

String _reply(Object? data, {String error = ''}) => jsonEncode({
  'error_message': error,
  'response_data': data is String ? data : jsonEncode(data),
});

Map<String, dynamic> _chapter(int id, List<String> images) => {
  'id': id,
  'series': [],
  'tags': '',
  'name': '示例章',
  'images': images,
  'series_id': _album,
  'is_favorite': false,
  'liked': false,
};

AlbumResponse _albumResponse() => AlbumResponse(
  id: _album,
  name: '示例漫画',
  author: [],
  images: [],
  description: '',
  totalViews: 0,
  likes: 0,
  series: _series,
  seriesId: _album,
  commentTotal: 0,
  tags: ['示例标签'],
  works: [],
  relatedList: [],
  liked: false,
  isFavorite: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() {
    methods.invalidatePageOrder(_album, _first);
    methods.invalidatePageOrder(_album, _second);
  });
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  testWidgets(
    'detail starts fallback reading, retries and switches empty core chapters',
    (tester) async {
      final readable = Completer<String>();
      final requestedChapters = <int>[];
      final requestedAlbums = <int>[];
      final requestedPages = <Map<Object?, Object?>>[];
      final album = _albumResponse();
      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'readerChapterPages') {
          final args = call.arguments as Map;
          requestedAlbums.add(args['album'] as int);
          final id = args['chapter'] as int;
          requestedChapters.add(id);
          if (requestedChapters.length <= 2) {
            throw PlatformException(
              code: 'fixture metadata temporarily unavailable',
            );
          }
          return id == _first ? readable.future : '["next.jpg"]';
        }
        if (call.method == 'readerPageFile') {
          requestedPages.add(call.arguments as Map<Object?, Object?>);
          return _imagePath;
        }
        final request = jsonDecode(call.arguments as String) as Map;
        switch (request['method']) {
          case 'load_property' when request['params'] == 'readerType':
            return _reply('ReaderType.gallery');
          case 'album':
            return _reply(album.toJson());
          case 'chapter':
            final id = int.parse(request['params'] as String);
            return id == _first
                ? _reply(_chapter(id, []))
                : _reply(
                    '',
                    error: 'EOF while parsing a value at line 1 column 0',
                  );
          case 'find_view_log':
            return _reply(null);
          case 'jm_3x4_cover':
            return _reply(_imagePath);
          default:
            return _reply('');
        }
      });
      await initReaderType();
      await initReaderDirection();
      await initIgnoreVewLog();
      await initDisplayJmcode();
      await initSearchTitleWords();
      await tester.pumpWidget(
        const MaterialApp(home: ComicInfoScreen(_album, null)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 - 样例一'));
      await tester.pumpAndSettle();
      expect(requestedChapters, [_first]);

      final error = find.byType(ContentError);
      final oldRetry = tester.widget<ContentError>(error).onRefresh;
      await oldRetry();
      await oldRetry();
      await tester.pumpAndSettle();
      expect(requestedChapters, [_first, _first]);
      expect(error, findsOneWidget);

      await tester.widget<ContentError>(error).onRefresh();
      await tester.pump();
      expect(error, findsNothing);
      expect(find.byType(ContentLoading), findsOneWidget);
      readable.complete('["first.jpg"]');
      await tester.pumpAndSettle();
      expect(find.text('下一章'), findsOneWidget);
      expect(requestedPages, [
        {
          'album': _album,
          'chapter': _first,
          'index': 0,
          'name': 'first.jpg',
          'proxy': '',
        },
      ]);

      await tester.tap(find.text('下一章'));
      await tester.pumpAndSettle();
      expect(requestedChapters, [_first, _first, _first, _second]);
      expect(requestedAlbums, everyElement(_album));
      expect(requestedPages.last, {
        'album': _album,
        'chapter': _second,
        'index': 0,
        'name': 'next.jpg',
        'proxy': '',
      });
      expect(
        tester
            .widget<ComicReaderScreen>(find.byType(ComicReaderScreen))
            .chapterId,
        _second,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
    variant: _android,
  );

  testWidgets(
    'populated core pages and core errors do not use the Android fallback',
    (_) async {
      var fallbackCalls = 0;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'readerChapterPages') {
          fallbackCalls++;
          return '[]';
        }
        final request = jsonDecode(call.arguments as String) as Map;
        final id = int.parse(request['params'] as String);
        return id == _first
            ? _reply(_chapter(id, ['core-image.jpg']))
            : _reply('', error: 'core fixture failure');
      });
      final album = _albumResponse();
      final original = await methods.onlineChapter(album, _first);
      expect(original.images, ['core-image.jpg']);
      await expectLater(
        methods.onlineChapter(album, _second),
        throwsStateError,
      );
      expect(fallbackCalls, 0);
    },
    variant: _android,
  );

  testWidgets(
    'fallback follows the initialized and successfully updated app proxy',
    (_) async {
      const initial = 'http://initial.invalid:3128';
      const updated = 'socks5://updated.invalid:1080';
      final chapterProxies = <String>[];
      final imageProxies = <String>[];
      final firstPage = Completer<String>();
      final firstPageStarted = Completer<void>();
      var lookups = 0;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        final args = call.arguments;
        switch (call.method) {
          case 'readerChapterPages':
            chapterProxies.add((args as Map)['proxy'] as String);
            return '["proxy-page.jpg", "proxy-page-2.jpg"]';
          case 'readerPageFile':
            imageProxies.add((args as Map)['proxy'] as String);
            if (imageProxies.length == 1) {
              firstPageStarted.complete();
              return firstPage.future;
            }
            return _imagePath;
        }
        final request = jsonDecode(args as String) as Map;
        switch (request['method']) {
          case 'chapter':
            return _reply(_chapter(_first, []));
          case 'get_proxy':
            lookups++;
            return _reply(initial);
          case 'set_proxy' when request['params'] == 'invalid':
            return _reply('', error: 'fixture proxy rejected');
          default:
            return _reply('');
        }
      });

      expect(await methods.getProxy(), initial);
      final album = _albumResponse();
      final chapter = await methods.onlineChapter(album, _first);
      final pending = methods.jmPageImage(_first, chapter.images.first);
      final failed = expectLater(pending, throwsA(isA<PlatformException>()));
      await firstPageStarted.future;
      await methods.setProxy(updated);
      await expectLater(methods.setProxy('invalid'), throwsStateError);
      final current = methods.jmPageImage(_first, chapter.images.first);
      firstPage.completeError(
        PlatformException(code: 'fixture proxy unavailable'),
      );
      await failed;
      expect(await current, _imagePath);
      await methods.onlineChapter(album, _first);

      await methods.setProxy('');
      await methods.onlineChapter(album, _first);
      await methods.jmPageImage(_first, chapter.images.last);
      expect(lookups, 1);
      expect(chapterProxies, [initial, updated, '']);
      expect(imageProxies, [initial, updated, '']);
    },
    variant: _android,
  );

  testWidgets(
    'warm chapter skips both metadata calls; page retry only refetches its file',
    (tester) async {
      final counts = <String, int>{};
      messenger.setMockMethodCallHandler(_channel, (call) async {
        counts.update(call.method, (n) => n + 1, ifAbsent: () => 1);
        if (call.method == 'readerChapterPages') return '["one.jpg"]';
        if (call.method == 'readerPageFile') {
          if (counts[call.method] == 1)
            throw PlatformException(code: 'reader_failed');
          return _imagePath;
        }
        if (call.method == 'deleteReaderPage') return true;
        return _reply(_chapter(_first, []));
      });
      final album = _albumResponse();
      final first = await methods.onlineChapter(album, _first);
      final warm = await methods.onlineChapter(album, _first);
      expect(warm.images, first.images);
      final key = first.images.single;
      await expectLater(
        methods.jmPageImage(_first, key),
        throwsA(isA<PlatformException>()),
      );
      await methods.deleteJmPageImageCache(_first, key);
      expect(await methods.jmPageImage(_first, key), _imagePath);
      expect(counts, {
        'invoke': 1,
        'readerChapterPages': 1,
        'readerPageFile': 2,
        'deleteReaderPage': 1,
      });
      methods.invalidatePageOrder(_album, _first);
      await methods.onlineChapter(album, _first);
      expect(counts['readerChapterPages'], 2);
    },
    variant: _android,
  );

  testWidgets(
    'slow core, fallback order and image have separate execution budgets',
    (tester) async {
      final album = _albumResponse();
      for (final (stage, seconds) in [
        ('invoke', 15),
        ('readerChapterPages', 25),
        ('readerPageFile', 35),
      ]) {
        final pending = Completer<String>();
        messenger.setMockMethodCallHandler(_channel, (call) async {
          if (call.method == stage) return pending.future;
          if (call.method == 'invoke') return _reply(_chapter(_first, []));
          return '["slow-page.jpg"]';
        });
        final flow = stage == 'readerPageFile'
            ? methods.jmPageImage(
                _first,
                'jasmine-reader:${jsonEncode([_album, _first, 0, "slow-page.jpg"])}',
              )
            : methods.onlineChapter(album, _first);
        final checked = expectLater(flow, throwsA(isA<TimeoutException>()));
        await tester.pump();
        await tester.pump(Duration(seconds: seconds));
        await checked;
        pending.complete(
          stage == 'invoke'
              ? _reply(_chapter(_first, []))
              : stage == 'readerChapterPages'
              ? '[]'
              : _imagePath,
        );
        await tester.pump();
      }
    },
    variant: _android,
  );

  test(
    'visible fallback pages promote queued preload and share its file',
    () async {
      final blocked = Completer<String>();
      final visibleFile = Completer<String>();
      final starts = <int>[];
      messenger.setMockMethodCallHandler(_channel, (call) async {
        expect(call.method, 'readerPageFile');
        final index = (call.arguments as Map)['index'] as int;
        starts.add(index);
        return index == 0 ? blocked.future : visibleFile.future;
      });
      String key(int i) =>
          'jasmine-reader:${jsonEncode([_album, _first, i, "queue-$i.jpg"])}';
      Future<String> preload(int i) => NativeCallScheduler.speculative(
        () => methods.jmPageImage(_first, key(i)),
        isCancelled: () => false,
      );
      final active = preload(0);
      final queued = preload(1);
      await pumpEventQueue();
      expect(starts, [0]);
      final visible = methods.jmPageImage(_first, key(1));
      await pumpEventQueue();
      expect(starts, [0, 1]);
      visibleFile.complete(_imagePath);
      expect(await visible, _imagePath);
      expect(await queued, _imagePath);
      blocked.complete(_imagePath);
      expect(await active, _imagePath);
      expect(starts, [0, 1]);
    },
  );
}
