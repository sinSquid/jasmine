import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:jasmine/basic/entities.dart';
import 'package:jasmine/basic/offline_download_queue.dart';
import 'package:jasmine/basic/offline_downloads.dart';

class _LoopbackHttpOverrides extends HttpOverrides {}

DownloadCreate selection(int id, int chapter) => DownloadCreate(
  album: DownloadCreateAlbum(
    id: id,
    name: 'Book $id',
    author: [],
    tags: [],
    works: [],
    description: '',
  ),
  chapters: [DownloadCreateChapter(id: chapter, name: 'Chapter', sort: '1')],
);

Future<void> saveSelection(Directory root, int id, int chapter) async {
  final dir = await Directory('${root.path}/$id').create(recursive: true);
  await File(
    '${dir.path}/selection.json',
  ).writeAsString(jsonEncode(selection(id, chapter).toJson()));
}

Future<void> writePlan(
  Directory root,
  int id,
  int chapter,
  List<String> names,
) async {
  final dir = await Directory(
    '${root.path}/$id/$chapter',
  ).create(recursive: true);
  await File('${dir.path}/pages.json').writeAsString(
    jsonEncode([
      for (var i = 0; i < names.length; i++)
        jsonEncode([id, chapter, i, names[i]]),
    ]),
  );
}

Future<void> waitForBook(OfflineDownloads downloads, int id) async {
  final done = Completer<void>();
  void check() {
    final state = downloads.books[id]?.state;
    if (state != null &&
        state != '等待下载' &&
        state != '下载中' &&
        !done.isCompleted) {
      done.complete();
    }
  }

  downloads.addListener(check);
  try {
    check();
    await done.future.timeout(const Duration(seconds: 5));
  } finally {
    downloads.removeListener(check);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test('two albums transfer in parallel and resume in manifest order', () async {
    final root = await Directory.systemTemp.createTemp('jasmine-queue-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    // The platform-channel tests need Flutter's binding; bypass its fake HTTP
    // client only for this existing loopback-server concurrency check.
    final client = _LoopbackHttpOverrides().createHttpClient(null);
    final release = Completer<void>();
    final four = Completer<void>();
    final calls = <String>[];
    var active = 0, peak = 0;
    final image = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNg+M8AAAICAQB7CYF4AAAAAElFTkSuQmCC',
    );
    server.listen((req) async {
      calls.add(req.uri.path);
      active++;
      if (active > peak) peak = active;
      if (active == 4 && !four.isCompleted) four.complete();
      await release.future;
      req.response.add(image);
      await req.response.close();
      active--;
    });
    var failOnce = true;
    Future<void> fetch(String key, File file) async {
      final req = await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.port}$key'),
      );
      final body = await req.close();
      await body.pipe(file.openWrite());
      if (key == '/a/01' && failOnce) {
        failOnce = false;
        throw StateError('interrupted before commit');
      }
    }

    try {
      final a = OfflineChapterJob(1, 11, ['/a/10', '/a/01', '/a/02']);
      final b = OfflineChapterJob(2, 21, ['/b/2', '/b/1']);
      final q = OfflineDownloadQueue(root, fetch);
      final failed = expectLater(q.enqueue(a), throwsStateError);
      final other = q.enqueue(b);
      await four.future.timeout(const Duration(seconds: 5));
      expect(calls.toSet(), {'/a/10', '/a/01', '/b/2', '/b/1'});
      release.complete();
      await failed;
      await other;
      final committed = await File('${root.path}/1/11/0.img').readAsBytes();
      expect(committed, image);
      final atRestart = calls.length;
      final restarted = OfflineDownloadQueue(root, fetch);
      final dir = await restarted.enqueue(a);
      expect(calls.skip(atRestart), isNot(contains('/a/10')));
      expect(calls.skip(atRestart), contains('/a/01'));
      expect(
        jsonDecode(await File('${dir.path}/pages.json').readAsString()),
        a.pages,
      );
      for (var i = 0; i < 3; i++) {
        expect(await File('${dir.path}/$i.img').readAsBytes(), image);
      }
      expect(peak, 4);
      await expectLater(
        restarted.enqueue(OfflineChapterJob(1, 11, a.pages.reversed)),
        throwsStateError,
      );
    } finally {
      if (!release.isCompleted) release.complete();
      client.close(force: true);
      await server.close(force: true);
      await root.delete(recursive: true);
    }
  });

  test(
    'a full waiting queue does not block a second idle album slot',
    () async {
      final root = await Directory.systemTemp.createTemp('jasmine-admission-');
      final entered = Completer<void>();
      final release = Completer<void>();
      final queue = OfflineDownloadQueue(root, (key, file) async {
        if (key == 'hold') {
          entered.complete();
          await release.future;
        }
        await file.writeAsBytes([1]);
      });
      final running = queue.enqueue(OfflineChapterJob(1, 1, ['hold']));
      await entered.future;
      final waiting = Future.wait([
        for (var i = 2; i < 130; i++)
          queue.enqueue(OfflineChapterJob(1, i, ['page $i'])),
      ]);
      try {
        await expectLater(
          queue.enqueue(OfflineChapterJob(1, 131, ['overflow'])),
          throwsStateError,
        );
        final other = await queue
            .enqueue(OfflineChapterJob(2, 1, ['other']))
            .timeout(const Duration(seconds: 5));
        expect(await File('${other.path}/0.img').exists(), isTrue);
      } finally {
        release.complete();
        await running;
        await waiting;
        await root.delete(recursive: true);
      }
    },
  );

  test(
    'one failed page retains its slot until the other worker finishes',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'jasmine-worker-drain-',
      );
      final secondStarted = Completer<void>();
      final releaseSecond = Completer<void>();
      var failureFinished = false;
      final queue = OfflineDownloadQueue(root, (key, file) async {
        if (key == 'bad') {
          await secondStarted.future;
          throw StateError('failed first page');
        }
        secondStarted.complete();
        await releaseSecond.future;
        await file.writeAsBytes([1]);
      });
      final job = OfflineChapterJob(1, 1, ['bad', 'slow']);
      final running = queue.enqueue(job);
      final observed = running.then<void>(
        (_) {},
        onError: (Object _) {
          failureFinished = true;
        },
      );
      await secondStarted.future;
      await pumpEventQueue();
      expect(failureFinished, isFalse);
      expect(identical(queue.enqueue(job), running), isTrue);
      releaseSecond.complete();
      await observed;
      expect(failureFinished, isTrue);
      expect(await File('${root.path}/1/1/1.img').exists(), isTrue);
      await root.delete(recursive: true);
    },
  );

  test('damaged records cannot hide other completed offline books', () async {
    final root = await Directory.systemTemp.createTemp('jasmine-restore-');
    addTearDown(() => root.delete(recursive: true));
    await saveSelection(root, 1, 11);
    await writePlan(root, 1, 11, ['page']);
    await File('${root.path}/1/11/0.img').writeAsBytes([1]);
    await Directory('${root.path}/2').create();
    await File('${root.path}/2/selection.json').writeAsString('{broken');
    await saveSelection(root, 3, 31);
    await Directory('${root.path}/3/31').create();
    await File('${root.path}/3/31/pages.json').writeAsString('{broken');
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'offlineDownloadDirectory');
      return root.path;
    });
    final downloads = OfflineDownloads(isAndroid: true);
    addTearDown(downloads.dispose);
    await downloads.init();
    expect(downloads.books[1]!.complete, isTrue);
    expect(downloads.books.containsKey(2), isFalse);
    expect(downloads.books[3]!.state, '下载记录损坏，请删除后重下');
    expect(
      await File('${root.path}/2/selection.json').readAsString(),
      '{broken',
    );
    await expectLater(downloads.add(selection(3, 31)), throwsStateError);
    expect(downloads.books[1]!.complete, isTrue);
  });

  test(
    'restart ignores alias and partial files and resumes the missing page',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'jasmine-file-restore-',
      );
      addTearDown(() => root.delete(recursive: true));
      await saveSelection(root, 1, 11);
      await writePlan(root, 1, 11, ['a', 'b']);
      for (final name in ['0.img', '00.img', '0.backup.img', '1.img.part']) {
        await File('${root.path}/1/11/$name').writeAsBytes([1]);
      }
      final saved = <int>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'offlineDownloadDirectory') return root.path;
        if (call.method == 'offlineChapterPages') return jsonEncode(['a', 'b']);
        expect(call.method, 'offlineSavePage');
        final index = (call.arguments as Map)['index'] as int;
        saved.add(index);
        await File('${root.path}/1/11/$index.img.part').writeAsBytes([2]);
        return true;
      });
      final downloads = OfflineDownloads(isAndroid: true);
      addTearDown(downloads.dispose);
      await downloads.init();
      await waitForBook(downloads, 1);
      expect(saved, [1]);
      expect(downloads.books[1]!.downloaded, 2);
      expect(downloads.books[1]!.complete, isTrue);
      expect(await File('${root.path}/1/11/1.img').readAsBytes(), [2]);
    },
  );

  test(
    'a missing page manifest never relabels committed images with a new order',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'jasmine-orphan-pages-',
      );
      addTearDown(() => root.delete(recursive: true));
      await saveSelection(root, 1, 11);
      final dir = await Directory('${root.path}/1/11').create();
      final page = File('${dir.path}/0.img');
      await page.writeAsBytes([7]);
      var writes = 0;
      final queue = OfflineDownloadQueue(root, (_, file) async {
        writes++;
        await file.writeAsBytes([8]);
      });
      await expectLater(
        queue.enqueue(OfflineChapterJob(1, 11, ['new first page'])),
        throwsStateError,
      );
      expect(writes, 0);
      expect(await page.readAsBytes(), [7]);
      expect(await File('${dir.path}/pages.json').exists(), isFalse);

      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'offlineDownloadDirectory');
        return root.path;
      });
      final downloads = OfflineDownloads(isAndroid: true);
      addTearDown(downloads.dispose);
      await downloads.init();
      expect(downloads.books[1]!.state, '下载记录损坏，请删除后重下');
    },
  );

  test(
    'changed source page order preserves saved progress and requires a new download',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'jasmine-changed-plan-',
      );
      addTearDown(() => root.delete(recursive: true));
      await saveSelection(root, 1, 11);
      await writePlan(root, 1, 11, ['old-first', 'old-second']);
      final plan = File('${root.path}/1/11/pages.json');
      final savedPlan = await plan.readAsString();
      final page = File('${root.path}/1/11/0.img');
      await page.writeAsBytes([7]);
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'offlineDownloadDirectory') return root.path;
        expect(call.method, 'offlineChapterPages');
        return jsonEncode(['new-first']);
      });
      final downloads = OfflineDownloads(isAndroid: true);
      addTearDown(downloads.dispose);
      await downloads.init();
      await waitForBook(downloads, 1);
      final book = downloads.books[1]!;
      expect(book.complete, isFalse);
      expect(book.state, '下载页序已变化，请删除后重下');
      expect(book.downloaded, 1);
      expect(book.total, 2);
      expect(await plan.readAsString(), savedPlan);
      expect(await page.readAsBytes(), [7]);
      expect(await File('${root.path}/1/11/1.img').exists(), isFalse);
    },
  );

  test(
    'failed deletion of a waiting book leaves an explicit retryable task',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'jasmine-delete-waiting-',
      );
      addTearDown(() => root.delete(recursive: true));
      final busy = Completer<void>();
      final release = Completer<void>();
      final saved = <int>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'offlineDownloadDirectory') return root.path;
        if (call.method == 'offlineChapterPages') return jsonEncode(['page']);
        expect(call.method, 'offlineSavePage');
        final args = call.arguments as Map;
        final album = args['album'] as int;
        saved.add(album);
        if (saved.length == 2) busy.complete();
        if (album < 3) await release.future;
        await File(
          '${root.path}/$album/${args['chapter']}/${args['index']}.img.part',
        ).writeAsBytes([album]);
        return true;
      });
      final downloads = OfflineDownloads(
        isAndroid: true,
        deleteDirectory: (_) async =>
            throw const FileSystemException('delete denied'),
      );
      addTearDown(downloads.dispose);
      await downloads.add(selection(1, 11));
      await downloads.add(selection(2, 21));
      await busy.future.timeout(const Duration(seconds: 5));
      await downloads.add(selection(3, 31));
      final waiting = downloads.books[3]!;
      expect(waiting.state, '等待下载');
      try {
        await expectLater(
          downloads.remove(waiting),
          throwsA(isA<FileSystemException>()),
        );
        expect(downloads.books[3], same(waiting));
        expect(waiting.state, '下载失败，可重试');
      } finally {
        release.complete();
        await waitForBook(downloads, 1);
        await waitForBook(downloads, 2);
      }
      expect(saved, unorderedEquals([1, 2]));
      await downloads.add(waiting.selection);
      await waitForBook(downloads, 3);
      expect(saved, unorderedEquals([1, 2, 3]));
      expect(saved.last, 3);
      expect(waiting.complete, isTrue);
    },
  );

  test(
    'partial deletion failure rechecks progress and retries only the lost page',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'jasmine-delete-partial-',
      );
      addTearDown(() => root.delete(recursive: true));
      await saveSelection(root, 1, 11);
      await writePlan(root, 1, 11, ['a', 'b']);
      await File('${root.path}/1/11/0.img').writeAsBytes([1]);
      await File('${root.path}/1/11/1.img').writeAsBytes([2]);
      final saved = <int>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'offlineDownloadDirectory') return root.path;
        if (call.method == 'offlineChapterPages') return jsonEncode(['a', 'b']);
        expect(call.method, 'offlineSavePage');
        final index = (call.arguments as Map)['index'] as int;
        saved.add(index);
        await File('${root.path}/1/11/$index.img.part').writeAsBytes([9]);
        return true;
      });
      final downloads = OfflineDownloads(
        isAndroid: true,
        deleteDirectory: (directory) async {
          await File('${directory.path}/11/0.img').delete();
          throw const FileSystemException('stopped midway through deletion');
        },
      );
      addTearDown(downloads.dispose);
      await downloads.init();
      final book = downloads.books[1]!;
      expect(book.complete, isTrue);
      await expectLater(
        downloads.remove(book),
        throwsA(isA<FileSystemException>()),
      );
      expect(book.state, '下载失败，可重试');
      expect(book.downloaded, 1);
      expect(book.total, 2);
      expect(book.finished, isEmpty);
      await expectLater(downloads.chapter(book, 11), throwsStateError);
      await downloads.add(book.selection);
      await waitForBook(downloads, 1);
      expect(saved, [0]);
      expect(book.downloaded, 2);
      expect(book.complete, isTrue);
      expect(await File('${root.path}/1/11/1.img').readAsBytes(), [2]);
    },
  );

  test(
    'an old book reference cannot delete a replacement with the same ID',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'jasmine-delete-stale-',
      );
      addTearDown(() => root.delete(recursive: true));
      var version = 1;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'offlineDownloadDirectory') return root.path;
        if (call.method == 'offlineChapterPages') return jsonEncode(['page']);
        expect(call.method, 'offlineSavePage');
        await File('${root.path}/1/11/0.img.part').writeAsBytes([version]);
        return true;
      });
      final downloads = OfflineDownloads(isAndroid: true);
      addTearDown(downloads.dispose);
      await downloads.add(selection(1, 11));
      await waitForBook(downloads, 1);
      final old = downloads.books[1]!;
      await downloads.remove(old);
      version = 2;
      await downloads.add(selection(1, 11));
      await waitForBook(downloads, 1);
      final replacement = downloads.books[1]!;
      expect(replacement, isNot(same(old)));
      await expectLater(downloads.remove(old), throwsStateError);
      expect(downloads.books[1], same(replacement));
      expect(await File('${root.path}/1/11/0.img').readAsBytes(), [2]);
    },
  );

  test(
    'an old reader cannot resolve a replacement book using its old chapter plan',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'jasmine-stale-reader-',
      );
      addTearDown(() => root.delete(recursive: true));
      var version = 1;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'offlineDownloadDirectory') return root.path;
        if (call.method == 'offlineChapterPages') {
          return jsonEncode(
            version == 1 ? ['old-page'] : ['new-first', 'new-last'],
          );
        }
        expect(call.method, 'offlineSavePage');
        final index = (call.arguments as Map)['index'] as int;
        await File(
          '${root.path}/1/11/$index.img.part',
        ).writeAsBytes([version, index]);
        return true;
      });
      final downloads = OfflineDownloads(isAndroid: true);
      addTearDown(downloads.dispose);
      await downloads.add(selection(1, 11));
      await waitForBook(downloads, 1);
      final old = downloads.books[1]!;
      expect((await downloads.chapter(old, 11)).images, hasLength(1));
      await downloads.remove(old);
      await expectLater(downloads.chapter(old, 11), throwsStateError);
      version = 2;
      await downloads.add(selection(1, 11));
      await waitForBook(downloads, 1);
      final replacement = downloads.books[1]!;
      await expectLater(downloads.chapter(old, 11), throwsStateError);
      final chapter = await downloads.chapter(replacement, 11);
      expect(chapter.images, hasLength(2));
      expect(
        await File(
          await downloads.pageFile(11, chapter.images.last),
        ).readAsBytes(),
        [2, 1],
      );
    },
  );
}
