import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import '../basic/commons.dart';
import '../configs/versions.dart';
import 'components/content_loading.dart';
import '../configs/login.dart';
import '../configs/network_shunts.dart';
import 'app_screen.dart';
import 'bookshelf_screen.dart';
import 'components/recommend_links_panel.dart';

const firstLoginScreen = FirstLoginScreen();

class FirstLoginScreen extends StatefulWidget {
  const FirstLoginScreen({Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() => _FirstLoginScreenState();
}

class _FirstLoginScreenState extends State<FirstLoginScreen> {
  bool _logging = false;
  String _username = "";
  String _password = "";
  int _onClickVersion = 0;

  Widget _usernameField() {
    return ListTile(
      title: const Text("账号"),
      subtitle: Text(_username),
      onTap: () async {
        final input = await displayTextInputDialog(
          context,
          hint: "请输入账号",
          title: "账号",
          src: _username,
        );
        if (mounted && input != null) {
          setState(() {
            _username = input;
          });
        }
      },
    );
  }

  Widget _passwordField() {
    return ListTile(
      title: const Text("密码"),
      subtitle: Text(_password.isEmpty ? "" : '********'),
      onTap: () async {
        final input = await displayTextInputDialog(
          context,
          hint: "请输入密码",
          title: "密码",
          isPasswd: true,
          src: _password,
        );
        if (mounted && input != null) {
          setState(() {
            _password = input;
          });
        }
      },
    );
  }

  late final _saveButton = IconButton(
    onPressed: () async {
      if (_logging) return;
      setState(() => _logging = true);
      try {
        await login(_username, _password, context);
        if (!mounted) return;
        if (loginStatus != LoginStatus.loginSuccess) {
          defaultToast(context, loginMessage);
        } else {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const AppScreen()),
          );
        }
      } finally {
        if (mounted) setState(() => _logging = false);
      }
    },
    icon: const Icon(TablerIcons.deviceFloppy),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("登录"),
        actions: _logging
            ? []
            : [
                IconButton(
                  onPressed: () {
                    setState(() {
                      _onClickVersion++;
                    });
                    if (_onClickVersion >= 7) {
                      openUrl(
                        String.fromCharCodes(
                          base64Decode(
                            "aHR0cHM6Ly9qbWNvbWljMS5yb2Nrcy9zaWdudXA=",
                          ),
                        ),
                      );
                    }
                  },
                  icon: Text(currentVersion()),
                ),
                _saveButton,
              ],
      ),
      body: _logging ? _loading() : _form(),
    );
  }

  Widget _loading() {
    return const Center(child: ContentLoading());
  }

  Widget _form() {
    return ListView(
      children: [
        _usernameField(),
        _passwordField(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OutlinedButton.icon(
            icon: const Icon(TablerIcons.library),
            label: const Text('打开离线书架'),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => const BookshelfScreen.offline(),
              ),
            ),
          ),
        ),
        apiHostSetting(),
        cdnHostSetting(),
        updateShuntsSetting(),
        Container(
          padding: const EdgeInsets.all(15),
          child: const LoginAgreementHint(padding: EdgeInsets.zero),
        ),
        const RecommendLinksPanel(),
      ],
    );
  }
}
