import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/basic/commons.dart';
import 'package:jasmine/basic/entities.dart';

Widget buildOrderSwitch(
  BuildContext context,
  SortBy value,
  ValueChanged<SortBy> valueChanged,
) {
  final iconColor = Theme.of(context).appBarTheme.iconTheme?.color;
  return MaterialButton(
    onPressed: () async {
      final target = await chooseSortBy(context);
      if (context.mounted && target != null) {
        valueChanged(target);
      }
    },
    child: Column(
      children: [
        Expanded(child: Container()),
        Icon(TablerIcons.arrowsSort, color: iconColor),
        Expanded(child: Container()),
        Text(value.toString(), style: TextStyle(color: iconColor)),
        Expanded(child: Container()),
      ],
    ),
  );
}
