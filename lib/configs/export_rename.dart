import 'package:jasmine/configs/is_pro.dart';
import 'package:jasmine/basic/ui_action.dart';
import 'package:flutter/material.dart';

import '../basic/methods.dart';

const _propertyName = "exportRename";
bool _exportRename = false;

Future<void> initExportRename() async {
  _exportRename = (await methods.loadProperty(_propertyName)) == "true";
}

bool currentExportRename() {
  return _exportRename;
}

Widget exportRenameSetting() {
  return SettingsBuilder(
    builder: (BuildContext context, void Function(void Function()) setState) {
      return SwitchListTile(
        value: _exportRename,
        onChanged: !isPro
            ? null
            : (value) => runUiAction(context, () async {
                await methods.saveProperty(_propertyName, "$value");
                _exportRename = value;
                setState(() {});
              }),
        title: Text(
          "导出的时候重新命名",
          style: TextStyle(
            color: !isPro
                ? Theme.of(context).colorScheme.onSurfaceVariant
                : null,
          ),
        ),
      );
    },
  );
}
