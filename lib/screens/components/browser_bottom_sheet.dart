import 'package:jasmine/basic/ui_action.dart';
import 'package:jasmine/basic/commons.dart';
import 'package:jasmine/basic/log.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/configs/auto_clean.dart';
import 'package:jasmine/configs/network_api_host.dart';
import 'package:jasmine/configs/network_cdn_host.dart';
import 'package:jasmine/configs/pager_column_number.dart';
import 'package:jasmine/configs/pager_controller_mode.dart';
import 'package:jasmine/configs/pager_cover_rate.dart';
import 'package:jasmine/configs/pager_view_mode.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

class BrowserBottomSheetAction extends StatelessWidget {
  const BrowserBottomSheetAction({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: () {
        _displayBrowserBottomSheet(context);
      },
      icon: const Icon(TablerIcons.menu2),
    );
  }
}

Future _displayBrowserBottomSheet(BuildContext context) async {
  await showMaterialModalBottomSheet(
    context: context,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (context) {
      return SizedBox(
        height: MediaQuery.of(context).size.height * (.45),
        child: _BrowserBottomSheet(),
      );
    },
  );
}

class _BrowserBottomSheet extends StatefulWidget {
  @override
  State<StatefulWidget> createState() => _BrowserBottomSheetState();
}

class _BrowserBottomSheetState extends State<_BrowserBottomSheet> {
  @override
  void initState() {
    currentPagerControllerModeEvent.subscribe(_setState);
    currentPagerViewModeEvent.subscribe(_setState);
    super.initState();
  }

  @override
  void dispose() {
    currentPagerControllerModeEvent.unsubscribe(_setState);
    currentPagerViewModeEvent.unsubscribe(_setState);
    super.dispose();
  }

  _setState(_) {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        Row(
          children: [
            Expanded(child: Container()),
            _bottomIcon(
              icon: TablerIcons.layoutDashboard,
              title: currentPagerViewModeName,
              onPressed: () => runUiAction(context, () async {
                await choosePagerViewMode(context);
                if (mounted) setState(() {});
              }),
            ),
            Expanded(child: Container()),
            _bottomIcon(
              icon: TablerIcons.layoutRows,
              title: currentPagerControllerModeName,
              onPressed: () => runUiAction(context, () async {
                await choosePagerControllerMode(context);
                if (mounted) setState(() {});
              }),
            ),
            Expanded(child: Container()),
            _bottomIcon(
              icon: TablerIcons.gridDots,
              title: pagerCoverRateName(currentPagerCoverRate),
              onPressed: () => runUiAction(context, () async {
                await choosePagerCoverRate(context);
                if (mounted) setState(() {});
              }),
            ),
            Expanded(child: Container()),
            _bottomIcon(
              icon: TablerIcons.columns,
              title: "$pagerColumnNumber 列",
              onPressed: () => runUiAction(context, () async {
                await choosePagerColumnCount(context);
                if (mounted) setState(() {});
              }),
            ),
            Expanded(child: Container()),
          ],
        ),
        Row(
          children: [
            Expanded(child: Container()),
            _bottomIcon(
              icon: TablerIcons.eraser,
              title: "清理",
              onPressed: () => runUiAction(context, () async {
                defaultToast(context, "清理中");
                try {
                  await methods.cleanAllCache();
                  if (mounted) defaultToast(context, "清理成功");
                } catch (e) {
                  debugPrient("$e");
                  if (mounted) defaultToast(context, "清理失败");
                }
                if (mounted) setState(() {});
              }),
            ),
            Expanded(child: Container()),
            _bottomIcon(
              icon: TablerIcons.clockCog,
              title: autoCleanName(),
              onPressed: () => runUiAction(context, () async {
                await chooseAutoClean(context);
                if (mounted) setState(() {});
              }),
            ),
            Expanded(child: Container()),
            _bottomIcon(
              icon: TablerIcons.route,
              title: currentApiHostName,
              onPressed: () => runUiAction(context, () async {
                await chooseApiHost(context);
                if (mounted) setState(() {});
              }),
            ),
            Expanded(child: Container()),
            _bottomIcon(
              icon: TablerIcons.server,
              title: currentCdnHostName,
              onPressed: () => runUiAction(context, () async {
                await chooseCdnHost(context);
                if (mounted) setState(() {});
              }),
            ),
            Expanded(child: Container()),
          ],
        ),
      ],
    );
  }

  Widget _bottomIcon({
    required IconData icon,
    required String title,
    required void Function() onPressed,
  }) {
    return Expanded(
      child: Center(
        child: Column(
          children: [
            IconButton(
              iconSize: 55,
              icon: Column(
                children: [
                  Container(height: 3),
                  Icon(
                    icon,
                    size: 25,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                  Container(height: 3),
                  Text(
                    title,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 10,
                    ),
                    maxLines: 1,
                    textAlign: TextAlign.center,
                  ),
                  Container(height: 3),
                ],
              ),
              onPressed: onPressed,
            ),
          ],
        ),
      ),
    );
  }
}
