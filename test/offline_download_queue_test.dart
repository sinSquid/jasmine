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
}
