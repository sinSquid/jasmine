import '../basic/offline_downloads.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/basic/ui_action.dart';
import 'package:jasmine/configs/android_version.dart';
import 'package:permission_handler/permission_handler.dart';

const _propertyName = "downloadOngoingNotification";
bool _downloadOngoingNotification = false;

Timer? _timer;
bool _syncing = false;
bool _resync = false;
String? _lastPayload;
bool _visible = false;
int _hideRetries = 0;
bool _askedPermission = false;
Future<void>? _permissionRequest;

Future<void> _requestPermission() => _permissionRequest ??= Permission
    .notification
    .request()
    .then<void>((_) {
      _askedPermission = true;
    })
    .whenComplete(() {
      _permissionRequest = null;
    });

bool get _supportDownloadNotification {
  final os = Platform.operatingSystem;
  return os == 'android' || os == 'ohos';
}

Future<void> initDownloadOngoingNotification() async {
  if (!_supportDownloadNotification) {
    _downloadOngoingNotification = false;
    return;
  }
  final raw = await methods.loadProperty(_propertyName);
  if (raw.isEmpty) {
    _downloadOngoingNotification = true;
    await methods.saveProperty(_propertyName, "true");
  } else {
    _downloadOngoingNotification = raw == "true";
  }
  if (Platform.operatingSystem == 'ohos') {
    try {
      await methods.cancelDownloadNotification();
    } catch (_) {}
  }
  _timer?.cancel();

  unawaited(syncDownloadOngoingNotification());
}

Future<void> setDownloadOngoingNotification(bool value) async {
  if (value && Platform.isAndroid && androidVersion >= 33) {
    await _requestPermission();
  }
  await methods.saveProperty(_propertyName, "$value");
  _downloadOngoingNotification = value;
  _hideRetries = 0;
  _lastPayload = null;
  await syncDownloadOngoingNotification();
}

Future<void> syncDownloadOngoingNotification() async {
  if (!_supportDownloadNotification) {
    return;
  }
  if (_syncing) {
    _resync = true;
    return;
  }
  _timer?.cancel();
  _syncing = true;
  try {
    do {
      _resync = false;
      final delay = await _syncOnce();
      if (!_resync &&
          (_downloadOngoingNotification || (_visible && _hideRetries <= 3))) {
        _timer = Timer(delay, syncDownloadOngoingNotification);
      }
    } while (_resync);
  } finally {
    _syncing = false;
  }
}

Future<({int count, int downloaded, int total})>
loadDownloadNotificationProgress() async {
  var progress = (count: 0, downloaded: 0, total: 0);
  try {
    progress = await methods.downloadProgress();
  } catch (_) {
    if (!offlineDownloads.books.values.any(
      (book) => book.state == '下载中' || book.state == '等待下载',
    )) {
      rethrow;
    }
  }
  final parallel = offlineDownloads.books.values.where(
    (book) => book.state == '下载中' || book.state == '等待下载',
  );
  return (
    count: progress.count + parallel.length,
    downloaded: parallel.fold(progress.downloaded, (n, b) => n + b.downloaded),
    total: parallel.fold(progress.total, (n, b) => n + b.total),
  );
}

Future<Duration> _syncOnce() async {
  const idle = Duration(minutes: 1);
  const active = Duration(seconds: 2);
  try {
    if (!_downloadOngoingNotification) {
      await _hide();
      return idle;
    }
    final progress = await loadDownloadNotificationProgress();
    final count = progress.count;
    if (count == 0) {
      await _hide();
      return idle;
    }
    if (!_downloadOngoingNotification) return idle;
    if (!_askedPermission && Platform.isAndroid && androidVersion >= 33) {
      await _requestPermission();
      if (!_downloadOngoingNotification) return idle;
    }
    final dled = progress.downloaded, total = progress.total;
    const title = "正在下载";
    final text = "$count 个任务未完成，$dled / $total";
    final payload = "$title|$text|$dled|$total";
    if (payload == _lastPayload) {
      return active;
    }
    final shown = await methods.showDownloadNotification(
      title: title,
      text: text,
      progress: dled,
      max: total,
    );
    if (!shown) {
      return active;
    }
    _lastPayload = payload;
    _visible = true;
    return active;
  } catch (_) {
    return idle;
  }
}

Future<void> _hide() async {
  _lastPayload = null;
  if (!_visible) {
    return;
  }
  try {
    await methods.cancelDownloadNotification();
    _visible = false;
    _hideRetries = 0;
  } catch (_) {
    _hideRetries++;
    rethrow;
  }
}

Widget downloadOngoingNotificationSetting() {
  if (!_supportDownloadNotification) {
    return Container();
  }
  return StatefulBuilder(
    builder: (BuildContext context, void Function(void Function()) setState) {
      return SwitchListTile(
        title: const Text("下载时使用常驻提醒"),
        value: _downloadOngoingNotification,
        onChanged: (value) => runUiAction(context, () async {
          await setDownloadOngoingNotification(value);
          if (context.mounted) {
            setState(() {});
          }
        }),
      );
    },
  );
}
