import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/basic/commons.dart';
import 'package:jasmine/configs/versions.dart';
import 'package:jasmine/screens/components/badge.dart';
import 'components/right_click_pop.dart';

class AboutScreen extends StatefulWidget {
  const AboutScreen({Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() {
    return _AboutState();
  }
}

class _AboutState extends State<AboutScreen> {
  @override
  void initState() {
    super.initState();
    versionEvent.subscribe(_versionChanged);
  }

  void _versionChanged(_) {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    versionEvent.unsubscribe(_versionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return rightClickPop(child: buildScreen(context), context: context);
  }

  Widget buildScreen(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("关于")),
      body: ListView(
        children: [
          const Divider(),
          _buildLogo(),
          const Divider(),
          _buildCurrentVersion(),
          const Divider(),
          _buildNewestVersion(),
          if (latestVersion != null) _buildGotoGithub(),
          const Divider(),
          _buildVersionText(),
          const Divider(),
        ],
      ),
    );
  }

  Widget _buildLogo() {
    return LayoutBuilder(
      builder: (context, constraints) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Icon(
            TablerIcons.abc,
            size: (constraints.biggest.shortestSide / 3)
                .clamp(0.0, 88.0)
                .toDouble(),
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentVersion() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
      child: Text("当前版本 : ${currentVersion()}"),
    );
  }

  Widget _buildNewestVersion() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
      child: Text.rich(
        TextSpan(
          children: [
            const TextSpan(text: "最新版本 : "),
            _buildNewestVersionSpan(),
          ],
        ),
      ),
    );
  }

  InlineSpan _buildNewestVersionSpan() {
    return WidgetSpan(
      child: Container(
        padding: const EdgeInsets.only(right: 20),
        child: VersionBadged(child: Text("${latestVersion ?? "没有检测到新版本"}    ")),
      ),
    );
  }

  Widget _buildGotoGithub() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
      child: GestureDetector(
        child: Text(
          "去下载地址",
          style: TextStyle(color: Theme.of(context).colorScheme.primary),
        ),
        onTap: () async {
          await openUrl(latestDownloadUrl());
        },
      ),
    );
  }

  Widget _buildVersionText() {
    var info = latestVersionInfo();
    if (info != null) {
      info = "更新内容\n\n$info";
    }
    return Container(
      padding: const EdgeInsets.all(20),
      child: SelectableText(info ?? ""),
    );
  }
}
