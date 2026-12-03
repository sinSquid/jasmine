import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/screens/components/images.dart';

import 'fading_reader_image.dart';

const double _avatarMargin = 5;
const double _avatarBorderSize = 1.5;

// 头像
class Avatar extends StatelessWidget {
  final String photoName;
  final double size;

  const Avatar(this.photoName, {this.size = 50, Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    var theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.all(_avatarMargin),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: theme.colorScheme.outlineVariant,
          style: BorderStyle.solid,
          width: _avatarBorderSize,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.all(Radius.circular(size)),
        child: photoName == "?v=0?v="
            ? SizedBox.square(
                dimension: size,
                child: Center(
                  child: Icon(
                    TablerIcons.clock,
                    color: theme.colorScheme.onSurfaceVariant,
                    size: imageStatusIconSize(size),
                  ),
                ),
              )
            : JMPhotoImage(photoName: photoName, width: size, height: size),
      ),
    );
  }
}
