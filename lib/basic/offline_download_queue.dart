import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

/// Stable page keys are in reading order. The adapter must return only after
/// the complete, decoded image file is written, or throw on any failure.
typedef SaveOfflinePage = Future<void> Function(String pageKey, File temporary);

/// Existing image indices cannot be safely associated with the requested plan.
class OfflineChapterPlanError extends StateError {
  OfflineChapterPlanError(super.message);
}

class OfflineChapterJob {
  OfflineChapterJob(this.albumId, this.chapterId, Iterable<String> pages)
    : pages = List.unmodifiable(pages) {
    if (albumId <= 0 ||
        chapterId <= 0 ||
        this.pages.isEmpty ||
        this.pages.any((page) => page.isEmpty)) {
      throw ArgumentError('Invalid offline chapter');
    }
  }

  final int albumId;
  final int chapterId;
  final List<String> pages;
}

/// One queue per application. At most two albums run, each using two workers.
/// Jobs for the same album run sequentially. An interrupted caller may enqueue
/// the persisted plan again; only atomically committed pages count as complete.
class OfflineDownloadQueue {
  OfflineDownloadQueue(this.directory, this.savePage, {this.onPageCommitted});
  final void Function(OfflineChapterJob, int)? onPageCommitted;
  final Directory directory;
  final SaveOfflinePage savePage;
  final _waiting = Queue<_OfflineTask>();
  final _runningAlbums = <int>{};
  final _jobs = <(int, int), _OfflineTask>{};

  Future<Directory> enqueue(OfflineChapterJob job) {
    final key = (job.albumId, job.chapterId);
    final previous = _jobs[key];
    if (previous != null) {
      if (jsonEncode(previous.job.pages) != jsonEncode(job.pages)) {
        return Future.error(StateError('Chapter page order changed'));
      }
      return previous.done.future;
    }
    final canStart =
        _runningAlbums.length < 2 && !_runningAlbums.contains(job.albumId);
    if (_waiting.length >= 128 && !canStart) {
      return Future.error(StateError('Offline queue is full'));
    }
    final task = _OfflineTask(job);
    _jobs[key] = task;
    _waiting.add(task);
    _drain();
    return task.done.future;
  }

  void _drain() {
    while (_runningAlbums.length < 2) {
      final eligible = _waiting.where(
        (t) => !_runningAlbums.contains(t.job.albumId),
      );
      if (eligible.isEmpty) return;
      final task = eligible.first;
      _waiting.remove(task);
      _runningAlbums.add(task.job.albumId);
      unawaited(_run(task));
    }
  }

  Future<void> _run(_OfflineTask task) async {
    final job = task.job;
    try {
      final dir = Directory(
        '${directory.path}/${job.albumId}/${job.chapterId}',
      );
      await dir.create(recursive: true);
      final manifest = File('${dir.path}/pages.json');
      final plan = jsonEncode(job.pages);
      if (await manifest.exists()) {
        if (await manifest.readAsString() != plan) {
          throw OfflineChapterPlanError(
            'Saved pages belong to a different chapter revision',
          );
        }
      } else {
        if (await dir
            .list(followLinks: false)
            .any((file) => file is File && file.path.endsWith('.img'))) {
          throw OfflineChapterPlanError('Committed pages have no saved order');
        }
        final staging = File('${manifest.path}.part');
        await staging.writeAsString(plan, flush: true);
        await staging.rename(manifest.path);
      }
      var next = 0;
      var stopped = false;
      Future<void> worker() async {
        try {
          while (!stopped && next < job.pages.length) {
            final index = next++;
            final page = File('${dir.path}/$index.img');
            if (await page.exists() && await page.length() > 0) continue;
            final tmp = File('${page.path}.part');
            if (await tmp.exists()) await tmp.delete();
            await savePage(job.pages[index], tmp);
            if (await tmp.length() == 0) throw StateError('Empty image');
            await tmp.rename(page.path);
            onPageCommitted?.call(job, index);
          }
        } catch (_) {
          stopped = true;
          rethrow;
        }
      }

      // Wait for both workers, including when one fails, before allowing retry.
      await Future.wait([worker(), worker()]);
      task.done.complete(dir);
    } catch (e, st) {
      task.done.completeError(e, st);
    } finally {
      _runningAlbums.remove(job.albumId);
      _jobs.remove((job.albumId, job.chapterId));
      _drain();
    }
  }
}

class _OfflineTask {
  _OfflineTask(this.job);
  final OfflineChapterJob job;
  final done = Completer<Directory>();
}
