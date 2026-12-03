import 'package:jasmine/configs/is_pro.dart';
import 'package:jasmine/basic/ui_action.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/configs/app_font_size.dart';
import 'package:jasmine/configs/app_orientation.dart';
import 'package:jasmine/configs/drag_region_lock.dart';
import 'package:jasmine/configs/gesture_speed.dart';
import 'package:jasmine/configs/network_shunts.dart';
import 'package:jasmine/configs/reader_side_inset.dart';
import 'package:jasmine/configs/reader_wheel.dart';
import 'package:jasmine/configs/reader_zoom_scale.dart';
import 'package:jasmine/screens/downloads_exports_screen2.dart';
import 'package:jasmine/screens/favorites_export_screen.dart';
import 'package:jasmine/screens/user_screen.dart';

import '../basic/commons.dart';
import '../basic/web_dav_sync.dart';
import '../configs/Authentication.dart';
import '../configs/android_display_mode.dart';
import '../configs/categories_sort.dart';
import '../configs/comic_seal.dart';
import '../configs/comment_seal.dart';
import '../configs/content_convert.dart';
import '../configs/display_jmcode.dart';
import '../configs/download_and_export_to.dart';
import '../configs/download_ongoing_notification.dart';
import '../configs/esc_to_pop.dart';
import '../configs/disable_recommend_content.dart';
import '../configs/export_rename.dart';
import '../configs/hide_announcement.dart';
import '../configs/ignore_upgrade_pop.dart';
import '../configs/ignore_view_log.dart';
import '../configs/login.dart';
import '../configs/no_animation.dart';
import '../configs/proxy.dart';
import '../configs/search_title_words.dart';
import '../configs/theme.dart';
import '../configs/two_page_direction.dart';
import '../configs/using_right_click_pop.dart';
import '../configs/versions.dart';
import '../configs/volume_key_control.dart';
import '../configs/web_dav_password.dart';
import '../configs/web_dav_sync_switch.dart';
import '../configs/web_dav_url.dart';
import '../configs/web_dav_username.dart';
import 'components/right_click_pop.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() {
    return _SettingsState();
  }
}

class _SettingsState extends State<SettingsScreen> {
  bool _startupImageExists = false;

  @override
  void initState() {
    super.initState();
    _loadStartupImageState();
  }

  Future<void> _loadStartupImageState() async {
    try {
      final startupImagePath = await methods.getStartupImagePath();
      if (!mounted) {
        return;
      }
      setState(() {
        _startupImageExists = startupImagePath.isNotEmpty;
      });
    } catch (_) {}
  }

  Future<String> _renderPngBase64WithinScreen(
    Uint8List imageBytes,
    Size screenSize,
  ) async {
    if (imageBytes.length > 32 * 1024 * 1024) {
      throw StateError('启动图片不能超过32MB');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(imageBytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final scale = math.min(
        1.0,
        math.min(
          screenSize.width / descriptor.width,
          screenSize.height / descriptor.height,
        ),
      );
      codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (descriptor.width * scale).round()),
        targetHeight: math.max(1, (descriptor.height * scale).round()),
      );
      image = (await codec.getNextFrame()).image;
      final pngData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (pngData == null) throw StateError('图片编码失败');
      return base64Encode(
        pngData.buffer.asUint8List(
          pngData.offsetInBytes,
          pngData.lengthInBytes,
        ),
      );
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  Future<void> _pickAndSaveStartupImage(BuildContext context) async {
    try {
      Uint8List? imageBytes;
      if (Platform.isAndroid || Platform.isIOS) {
        final picker = ImagePicker();
        final picked = await picker.pickImage(source: ImageSource.gallery);
        if (picked == null) {
          return;
        }
        if (await picked.length() > 32 * 1024 * 1024) {
          throw StateError('启动图片不能超过32MB');
        }
        imageBytes = await picked.readAsBytes();
      } else {
        final picked = await FilePicker.platform.pickFiles(
          dialogTitle: "选择启动图",
          type: FileType.custom,
          allowedExtensions: ["png", "jpg", "jpeg", "bmp", "webp"],
        );
        if (picked == null || picked.files.isEmpty) {
          return;
        }
        final file = picked.files.first;
        if (file.bytes != null) {
          imageBytes = file.bytes!;
        } else if (file.path != null) {
          final imageFile = File(file.path!);
          if (await imageFile.length() > 32 * 1024 * 1024) {
            throw StateError('启动图片不能超过32MB');
          }
          imageBytes = await imageFile.readAsBytes();
        }
      }

      if (!context.mounted) return;
      if (imageBytes == null) {
        defaultToast(context, "未读取到图片");
        return;
      }

      final size = MediaQuery.of(context).size;
      final base64Data = await _renderPngBase64WithinScreen(imageBytes, size);
      await methods.saveStartupImage(base64Data);
      if (!context.mounted) return;
      defaultToast(context, _startupImageExists ? "替换启动图成功" : "设置启动图成功");
      await _loadStartupImageState();
    } catch (e) {
      if (context.mounted) defaultToast(context, "设置启动图失败 : $e");
      print("设置启动图失败 : $e");
    }
  }

  Future<void> _deleteStartupImage(BuildContext context) async {
    if (!await confirmDialog(
      context,
      "删除启动图",
      "确定删除当前启动图吗?",
      destructive: true,
    )) {
      return;
    }
    try {
      await methods.deleteStartupImage();
      defaultToast(context, "删除启动图成功");
      await _loadStartupImageState();
    } catch (e) {
      defaultToast(context, "删除启动图失败 : $e");
    }
  }

  Widget _startupImageSettingTile(BuildContext context) {
    return ListTile(
      onTap: () => runUiAction(context, () async {
        await _pickAndSaveStartupImage(context);
      }),
      title: Text(_startupImageExists ? "替换启动图" : "设置启动图"),
    );
  }

  Widget _deleteStartupImageTile(BuildContext context) {
    return ListTile(
      onTap: () => runUiAction(context, () async {
        await _deleteStartupImage(context);
      }),
      title: const Text("删除启动图"),
    );
  }

  @override
  Widget build(BuildContext context) {
    return rightClickPop(child: buildScreen(context), context: context);
  }

  Widget buildScreen(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("设置")),
      body: SingleChildScrollView(
        child: Column(
          children: [
            ListTile(
              leading: const Icon(TablerIcons.userCog),
              title: const Text('账号与服务'),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const UserScreen()),
              ),
            ),
            ExpansionTile(
              leading: const Icon(TablerIcons.palette),
              title: const Text('界面'),
              children: [
                const Divider(),
                disableRecommendContentSetting(),
                const Divider(),
                appOrientationWidget(),
                const Divider(),
                categoriesSortSetting(context),
                themeSetting(context),
                const Divider(),
                displayJmcodeSetting(),
                contentConvertSetting(),
                searchTitleWordsSetting(),
                const Divider(),
                ...fontSizeAdjustSettings(),
                const Divider(),
                _startupImageSettingTile(context),
                if (_startupImageExists) _deleteStartupImageTile(context),
                const Divider(),
              ],
            ),
            ExpansionTile(
              leading: const Icon(TablerIcons.userCog),
              title: const Text('用户和网络'),
              children: [
                const Divider(),
                apiHostSetting(),
                cdnHostSetting(),
                updateShuntsSetting(),
                proxySetting(),
                commentSealWordsSetting(),
                const Divider(),
                createFavoriteFolderItemTile(context),
                deleteFavoriteFolderItemTile(context),
                renameFavoriteFolderItemTile(context),
                ListTile(
                  title: const Text("导出收藏夹到表格文件"),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const FavoritesExportScreen(),
                      ),
                    );
                  },
                ),
                const Divider(),
                ListTile(
                  onTap: () => runUiAction(context, () async {
                    if (await confirmDialog(
                      context,
                      "清除账号信息",
                      "您确定要清除账号信息并退出APP吗?",
                    )) {
                      await methods.logout();
                      exit(0);
                    }
                  }),
                  title: const Text("清除账号信息"),
                ),
                const Divider(),
              ],
            ),
            ExpansionTile(
              leading: Icon(TablerIcons.book),
              title: Text('阅读'),
              children: [
                const Divider(),
                volumeKeyControlSetting(),
                noAnimationSetting(),
                const Divider(),
                gestureSpeedSetting(),
                dragRegionLockSetting(),
                const ReaderSideInsetSettings(),
                const ReaderWheelSettings(),
                readerZoomMinScaleSetting(),
                readerZoomMaxScaleSetting(),
                readerZoomDoubleTapScaleSetting(),
                const Divider(),
                twoGalleryDirectionSetting(context),
                const Divider(),
              ],
            ),
            ExpansionTile(
              leading: const Icon(TablerIcons.download),
              title: const Text('下载和导出'),
              children: [
                const Divider(),
                exportRenameSetting(),
                downloadAndExportToSetting(),
                downloadOngoingNotificationSetting(),
                const Divider(),
                ListTile(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (c) => const DownloadsExportScreen2(),
                      ),
                    );
                  },
                  title: const Text("导出下载到目录(即使没有下载完)"),
                ),
                const Divider(),
              ],
            ),
            ExpansionTile(
              leading: Icon(TablerIcons.cloud),
              title: Text('同步'),
              children: [
                const Divider(),
                webDavSyncSwitchSetting(),
                webDavUrlSetting(),
                webDavUserNameSetting(),
                webDavPasswordSetting(),
                webDavSyncClick(context),
                webDavSyncUploadClick(context),
                webDavSyncDownloadClick(context),
                const Divider(),
              ],
            ),
            ExpansionTile(
              leading: Icon(TablerIcons.deviceMobile),
              title: Text('系统和应用程序'),
              children: [
                _startupImageSettingTile(context),
                if (_startupImageExists) _deleteStartupImageTile(context),
                const Divider(),
                disableRecommendContentSetting(),
                const Divider(),
                autoUpdateCheckSetting(),
                ignoreUpgradePopSetting(),
                if (isPro) hideAnnouncementSetting(),
                const Divider(),
                ignoreVewLogSetting(),
                const Divider(),
                androidDisplayModeSetting(),
                const Divider(),
                usingRightClickPopSetting(),
                escToPopSetting(),
                const Divider(),
                comicSealCategorySetting(),
                comicSealTitleWordsSetting(),
                const Divider(),
                authenticationSetting(),
                const Divider(),
              ],
            ),
            SafeArea(top: false, child: Container(height: 50)),
          ],
        ),
      ),
    );
  }
}
