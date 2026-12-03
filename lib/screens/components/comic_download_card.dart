import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/configs/content_convert.dart';
import 'package:jasmine/configs/theme_colors.dart';

import '../../basic/methods.dart';
import 'images.dart';

class ComicDownloadCard extends StatelessWidget {
  final DownloadAlbum comic;
  final bool offlineOnly;

  const ComicDownloadCard(this.comic, {Key? key, this.offlineOnly = false})
    : super(key: key);

  @override
  Widget build(BuildContext context) {
    const titleStyle = TextStyle(fontWeight: FontWeight.bold);
    final colors = Theme.of(context).colorScheme;
    final download = JasmineColors.of(context).download.foreground;
    final authorStyle = TextStyle(fontSize: 13, color: colors.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.only(top: 5, bottom: 5, left: 10, right: 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: Row(
        children: [
          Card(
            child: offlineOnly
                ? const SizedBox(
                    width: 75,
                    height: 100,
                    child: Center(child: Icon(TablerIcons.book)),
                  )
                : JM3x4Cover(comicId: comic.id, width: 75, height: 100),
          ),
          Container(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CcText(comic.name, style: titleStyle),
                Container(height: 4),
                CcText(_author(comic.author), style: authorStyle),
                Container(height: 4),
                _buildCategoryRow(),
                Container(height: 4),
                Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Icon(
                          TablerIcons.download,
                          size: 12,
                          color: download,
                        ),
                      ),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(width: 3),
                      ),
                      TextSpan(
                        text: "${comic.dledImageCount} / ${comic.imageCount}",
                        style: TextStyle(fontSize: 10, color: download),
                      ),
                    ],
                  ),
                ),
                ...(comic.dlStatus == 0)
                    ? [
                        Text(
                          "队列中",
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ]
                    : [],
                ...(comic.dlStatus == 1)
                    ? [Text("已下载", style: TextStyle(color: download))]
                    : [],
                ...(comic.dlStatus == 2)
                    ? [Text("已失败", style: TextStyle(color: colors.error))]
                    : [],
                ...(comic.dlStatus == 3)
                    ? [
                        Text(
                          "删除中",
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ]
                    : [],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryRow() {
    if (comic is ComicSimple) {
      var _comic = comic as ComicSimple;
      return Row(children: [..._c(_comic.category), ..._c(_comic.categorySub)]);
    }
    return Container();
  }

  List<Widget> _c(ComicSimpleCategory? category) {
    if (category == null || category.title == null) {
      return [];
    }
    return [CcText(category.title!), Container(width: 15)];
  }
}

String _author(String author) {
  try {
    return List.of(jsonDecode(author)).cast<String>().join(", ");
  } catch (e) {
    return author;
  }
}
