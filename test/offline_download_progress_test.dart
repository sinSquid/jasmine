import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/basic/entities.dart';
import 'package:jasmine/basic/offline_downloads.dart';

DownloadCreate _book(int id) => DownloadCreate(
  album: DownloadCreateAlbum(
    id: id,
    name: 'Book $id',
    author: [],
    tags: [],
    works: [],
    description: '',
  ),
  chapters: [
    for (var n = 1; n <= 2; n++)
      DownloadCreateChapter(id: id * 10 + n, name: 'Chapter $n', sort: '$n'),
  ],
);

Future<void> _settled(OfflineDownloads service, int id) async {
  final done = Completer<void>();
  void check() {
    final book = service.books[id];
    if (book != null &&
        book.state != '下载中' &&
        book.state != '等待下载' &&
        !done.isCompleted) {
      done.complete();
    }
  }

  service.addListener(check);
  try {
    check();
    await done.future.timeout(const Duration(seconds: 5));
  } finally {
    service.removeListener(check);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('methods');
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'three multi-chapter books stay bounded and restore exact completed progress',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'jasmine-book-progress-',
      );
      final gates = {for (var id = 1; id <= 3; id++) id: Completer<void>()};
      final fourActive = Completer<void>();
      final thirdStarted = Completer<void>();
      final activeByBook = <int, int>{};
      final started = <int>{};
      var active = 0, peak = 0, saves = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'offlineDownloadDirectory') return root.path;
        if (call.method == 'offlineChapterPages') {
          return jsonEncode(['a', 'b', 'c']);
        }
        expect(call.method, 'offlineSavePage');
        final args = call.arguments as Map;
        final id = args['album'] as int;
        started.add(id);
        active++;
        activeByBook[id] = (activeByBook[id] ?? 0) + 1;
        peak = active > peak ? active : peak;
        expect(activeByBook[id], lessThanOrEqualTo(2));
        if (active == 4 && !fourActive.isCompleted) fourActive.complete();
        if (started.length == 3 && !thirdStarted.isCompleted) {
          thirdStarted.complete();
        }
        try {
          await gates[id]!.future;
          await File(
            '${root.path}/$id/${args['chapter']}/${args['index']}.img.part',
          ).writeAsBytes([id, args['index'] as int]);
          saves++;
          return true;
        } finally {
          active--;
          activeByBook[id] = activeByBook[id]! - 1;
        }
      });
      final service = OfflineDownloads(isAndroid: true);
      try {
        await Future.wait([
          for (var id = 1; id <= 3; id++) service.add(_book(id)),
        ]);
        await fourActive.future.timeout(const Duration(seconds: 5));
        expect(started, hasLength(2));
        final waiting = ({1, 2, 3}..removeAll(started)).single;
        expect(service.books[waiting]!.state, '等待下载');
        final first = started.first;
        gates[first]!.complete();
        await _settled(service, first);
        await thirdStarted.future.timeout(const Duration(seconds: 5));
        for (final gate in gates.values) {
          if (!gate.isCompleted) gate.complete();
        }
        await Future.wait([
          for (var id = 1; id <= 3; id++) _settled(service, id),
        ]);
        expect(peak, 4);
        expect(saves, 18);
        for (final book in service.books.values) {
          expect(book.complete, isTrue);
          expect(book.finished, hasLength(2));
          expect(book.downloaded, 6);
          expect(book.total, 6);
        }
        final restored = OfflineDownloads(isAndroid: true);
        try {
          await restored.init();
          expect(restored.books, hasLength(3));
          for (final book in restored.books.values) {
            expect(book.complete, isTrue);
            expect(book.downloaded, 6);
            expect(book.total, 6);
            expect(book.finished, hasLength(2));
          }
          expect(
            saves,
            18,
            reason: 'Completed pages must not be fetched again on restart',
          );
        } finally {
          restored.dispose();
        }
      } finally {
        for (final gate in gates.values) {
          if (!gate.isCompleted) gate.complete();
        }
        await Future.wait([
          for (final id in service.books.keys) _settled(service, id),
        ]);
        service.dispose();
        await root.delete(recursive: true);
      }
    },
  );

  test(
    'a failed book retries only missing pages without double-counting other books',
    () async {
      final root = await Directory.systemTemp.createTemp('jasmine-book-retry-');
      var fail = true;
      final saved = <String, int>{};
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'offlineDownloadDirectory') return root.path;
        if (call.method == 'offlineChapterPages') {
          return jsonEncode(['a', 'b', 'c']);
        }
        expect(call.method, 'offlineSavePage');
        final args = call.arguments as Map;
        final key = '${args['album']}/${args['chapter']}/${args['index']}';
        if (fail && key == '1/11/1') {
          throw PlatformException(code: 'controlled_failure');
        }
        await File('${root.path}/$key.img.part').writeAsBytes([1]);
        saved.update(key, (count) => count + 1, ifAbsent: () => 1);
        return true;
      });
      final service = OfflineDownloads(isAndroid: true);
      try {
        await Future.wait([service.add(_book(1)), service.add(_book(2))]);
        await Future.wait([_settled(service, 1), _settled(service, 2)]);
        expect(service.books[1]!.state, '下载失败，可重试');
        expect(service.books[2]!.complete, isTrue);
        expect(service.books[2]!.downloaded, 6);
        final committed = saved.keys.toSet();
        fail = false;
        await service.add(_book(1));
        await _settled(service, 1);
        for (final book in service.books.values) {
          expect(book.complete, isTrue);
          expect(book.downloaded, 6);
          expect(book.total, 6);
        }
        for (final key in committed) {
          expect(saved[key], 1);
        }
        expect(saved, hasLength(12));
      } finally {
        await Future.wait([
          for (final id in service.books.keys) _settled(service, id),
        ]);
        service.dispose();
        await root.delete(recursive: true);
      }
    },
  );
}
