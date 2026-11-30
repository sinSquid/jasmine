import 'package:jasmine/basic/ui_action.dart';
import 'package:flutter/material.dart';
import 'package:jasmine/basic/methods.dart';

const _propertyName = "dragRegionLock";
const _defaultDragRegionLock = true;

bool _dragRegionLock = false;

Future<void> initDragRegionLock() async {
  final value = await methods.loadProperty(_propertyName);
  if (value == "") {
    _dragRegionLock = _defaultDragRegionLock;
  } else {
    _dragRegionLock = value == "true";
  }
}

bool currentDragRegionLock() => _dragRegionLock;

Future<void> setDragRegionLock(bool value) async {
  _dragRegionLock = value;
  await methods.saveProperty(_propertyName, "$value");
}

Widget dragRegionLockSetting() {
  return SettingsBuilder(
    builder: (BuildContext context, void Function(void Function()) setState) {
      return SwitchListTile(
        value: _dragRegionLock,
        onChanged: (value) => runUiAction(context, () async {
          await methods.saveProperty(_propertyName, "$value");
          setState(() {
            _dragRegionLock = value;
          });
        }),
        title: const Text("拖拽区域锁定"),
        subtitle: const Text("避免缩放时误触滚动"),
      );
    },
  );
}
