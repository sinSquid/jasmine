import 'package:flutter/material.dart';
import 'package:jasmine/basic/log.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/basic/offline_downloads.dart';

import 'comic_reader_screen.dart';

ComicBasic downloadedComic(DownloadCreateAlbum album) => ComicBasic(
  id: album.id,
  author: album.author.join(' / '),
  description: album.description,
  name: album.name,
  image: '',
);

Future<void> openOfflineBook(
  BuildContext context,
  OfflineDownloads downloads,
  OfflineBook book, {
  ViewLog? resume,
  bool Function()? isActive,
}) async {
  final album = book.selection.album;
  final chapters = downloads.series(book);
  if (chapters.isEmpty) throw StateError('此漫画暂无已完成章节');
  final Series? chapter;
  if (resume != null && book.finished.contains(resume.lastViewChapterId)) {
    chapter = chapters.firstWhere(
      (item) => item.id == resume!.lastViewChapterId,
    );
  } else if (chapters.length == 1) {
    chapter = chapters.single;
  } else {
    chapter = await showDialog<Series>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('选择章节'),
        children: [
          for (final item in chapters)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, item),
              child: Text(item.name.isEmpty ? '第 ${item.sort} 章' : item.name),
            ),
        ],
      ),
    );
  }
  if (chapter == null || !context.mounted) return;
  final chapterId = chapter.id;
  if (resume == null) {
    try {
      resume = await methods.findViewLog(album.id);
    } catch (_) {
      debugPrient('离线阅读进度读取失败，从头打开');
    }
  }
  if (!context.mounted ||
      isActive?.call() == false ||
      ModalRoute.isCurrentOf(context) == false)
    return;
  if (!identical(downloads.books[album.id], book) ||
      !book.finished.contains(chapterId)) {
    throw StateError('下载记录已变更，请重新打开');
  }
  final page = resume?.lastViewChapterId == chapterId
      ? resume!.lastViewPage
      : 0;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => ComicReaderScreen(
        comic: downloadedComic(album),
        series: chapters,
        chapterId: chapterId,
        initRank: page,
        offline: true,
        loadChapter: (id) => downloads.chapter(book, id),
      ),
    ),
  );
}
