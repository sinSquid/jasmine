import 'package:jasmine/basic/ui_action.dart';
import 'package:event/event.dart';
import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/configs/daily_sign.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'package:jasmine/basic/commons.dart';
import 'package:jasmine/basic/log.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/configs/content_convert.dart';
import 'package:jasmine/configs/is_pro.dart';

enum LoginStatus { notSet, logging, loginField, loginSuccess }

late SelfInfo _selfInfo;
LoginStatus _status = LoginStatus.notSet;
String _loginMessage = "";
final Event _event = Event();
final Event favoriteBooksChanged = Event();

SelfInfo get selfInfo => _selfInfo;

Event get loginEvent => _event;

LoginStatus get loginStatus => _status;

String get loginMessage => _loginMessage;
int _sessionRevision = 0;
int get sessionRevision => _sessionRevision;
int _favoriteRevision = 0;
int _beginSession() {
  final revision = ++_sessionRevision;
  favData = [];
  resetDailySignStatus();
  resetProInfo();
  _loginMessage = '';
  _loginState = LoginStatus.logging;
  return revision;
}

set _loginState(LoginStatus value) {
  _status = value;
  _event.broadcast();
}

Future initLogin(BuildContext context) async {
  final revision = _beginSession();
  try {
    final preLogin = await methods.preLogin();
    if (revision != _sessionRevision) return;
    _loginMessage = preLogin.message ?? "";
    if (!preLogin.preSet) {
      _loginState = LoginStatus.notSet;
    } else if (preLogin.preLogin) {
      _selfInfo = preLogin.selfInfo!;
      _loginState = LoginStatus.loginSuccess;
      checkDailySignStatus(context);
      fav(context);
    } else {
      _loginState = LoginStatus.loginField;
    }
  } catch (_) {
    if (revision != _sessionRevision) return;
    _loginMessage = '登录失败，请检查账号或网络';
    _loginState = LoginStatus.loginField;
  } finally {
    if (revision == _sessionRevision) await _refreshPro();
  }
}

List<FavoriteFolderItem> favData = [];

Widget createFavoriteFolderItemTile(BuildContext context) {
  return ListTile(
    title: const Text("创建收藏文件夹"),
    onTap: () => runUiAction(context, () async {
      if (loginStatus != LoginStatus.loginSuccess) {
        defaultToast(context, "请先登录");
        return;
      }
      final revision = sessionRevision;
      var name = await displayTextInputDialog(
        context,
        title: "创建收藏文件夹",
        hint: "文件夹名称",
      );
      if (!context.mounted ||
          revision != sessionRevision ||
          name == null ||
          name.trim().isEmpty)
        return;
      await methods.createFavoriteFolder(name.trim());
      await fav(context);
      defaultToast(context, "创建成功");
    }),
  );
}

Widget deleteFavoriteFolderItemTile(BuildContext context) {
  return ListTile(
    title: const Text("删除收藏文件夹"),
    onTap: () => runUiAction(context, () async {
      if (loginStatus != LoginStatus.loginSuccess) {
        defaultToast(context, "请先登录");
        return;
      }
      final revision = sessionRevision;
      var v = await chooseMapDialog<int>(
        context,
        title: "删除资料夹",
        values: favoriteFolderChoices(defaultLabel: '默认 / 不删除'),
      );
      if (context.mounted &&
          revision == sessionRevision &&
          v != null &&
          v != 0) {
        await methods.deleteFavoriteFolder(v);
        await fav(context);
        defaultToast(context, "删除成功");
      }
    }),
  );
}

Widget renameFavoriteFolderItemTile(BuildContext context) {
  return ListTile(
    title: const Text("重命名收藏文件夹"),
    onTap: () => runUiAction(context, () async {
      if (loginStatus != LoginStatus.loginSuccess) {
        defaultToast(context, "请先登录");
        return;
      }
      final revision = sessionRevision;
      var v = await chooseMapDialog<int>(
        context,
        title: "重命名资料夹",
        values: favoriteFolderChoices(defaultLabel: '默认 / 不重命名'),
      );
      if (context.mounted &&
          revision == sessionRevision &&
          v != null &&
          v != 0) {
        var name = await displayTextInputDialog(
          context,
          title: "重命名收藏文件夹",
          hint: "文件夹名称",
        );
        if (!context.mounted ||
            revision != sessionRevision ||
            name == null ||
            name.trim().isEmpty)
          return;
        await methods.renameFavoriteFolder(v, name.trim());
        await fav(context);
        defaultToast(context, "重命名成功");
      }
    }),
  );
}

Map<String, int> favoriteFolderChoices({String defaultLabel = '默认'}) => {
  for (final item in favData)
    '${ccConvert(item.name)} (#${item.fid})': item.fid,
  defaultLabel: 0,
};

Future<void> fav(BuildContext buildContext) async {
  final revision = _sessionRevision;
  final request = ++_favoriteRevision;
  try {
    final result = await methods.favorite();
    if (revision == _sessionRevision &&
        request == _favoriteRevision &&
        loginStatus == LoginStatus.loginSuccess)
      favData = result.folderList;
  } catch (_) {
    if (revision == _sessionRevision) defaultToast(buildContext, '收藏夹刷新失败，请重试');
  }
}

Future<void> _refreshPro() async {
  try {
    await reloadIsPro();
  } catch (_) {
    debugPrient('发电状态刷新失败');
  }
}

Future<void> login(
  String username,
  String password,
  BuildContext context,
) async {
  final revision = _beginSession();
  try {
    final result = await methods.login(username, password);
    if (revision != _sessionRevision) return;
    _selfInfo = result;
    _loginState = LoginStatus.loginSuccess;
    methods.referralCall('{"action":"status"}').catchError((_) => "");
    checkDailySignStatus(context);
    fav(context);
  } catch (_) {
    if (revision != _sessionRevision) return;
    _loginMessage = '登录失败，请检查账号或网络';
    _loginState = LoginStatus.loginField;
  } finally {
    if (revision == _sessionRevision) await _refreshPro();
  }
}

Future loginDialog(BuildContext context) async {
  await showDialog(
    context: context,
    builder: (BuildContext context) {
      return Container(
        width: 30,
        height: 30,
        color: Theme.of(context).colorScheme.scrim.withValues(alpha: .1),
        child: Center(child: _LoginDialog()),
      );
    },
  );
}

Future showLoginAgreementBottomSheet(BuildContext context) async {
  await showMaterialModalBottomSheet(
    context: context,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (context) {
      return SizedBox(
        height: MediaQuery.of(context).size.height * (.6),
        child: const _LoginAgreementSheet(),
      );
    },
  );
}

class LoginAgreementHint extends StatelessWidget {
  final EdgeInsetsGeometry padding;

  const LoginAgreementHint({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 8),
  });

  @override
  Widget build(BuildContext context) {
    final agreeStyle = Theme.of(context).textTheme.bodyMedium
    //        ?.copyWith(color: Colors.grey)
    ;
    final agreeLinkStyle = agreeStyle?.copyWith(
      decoration: TextDecoration.underline,
      // decorationColor: Colors.grey.shade600,
      // color: Colors.grey.shade600,
    );
    return Padding(
      padding: padding,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text("登录即为同意 ", style: agreeStyle),
          InkWell(
            onTap: () => showLoginAgreementBottomSheet(context),
            child: Text("使用协议", style: agreeLinkStyle),
          ),
        ],
      ),
    );
  }
}

class _LoginAgreementSheet extends StatelessWidget {
  const _LoginAgreementSheet();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final bodyStyle = textTheme.bodyMedium;
    final captionStyle = textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(TablerIcons.x),
                ),
                Expanded(
                  child: Text(
                    "使用协议",
                    style: textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 48),
              ],
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                children: [
                  Text("继续登录/使用即表示您已阅读并同意以下内容：", style: bodyStyle),
                  const SizedBox(height: 10),
                  Text(
                    "1. 为保障安全与改进服务，您的登录、浏览、搜索、下载等操作记录（含必要的设备与网络信息）可能会被供应商或服务器保存与分析。",
                    style: bodyStyle,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    "2. 请勿上传、传播或利用本服务从事任何违法违规行为；如涉及敏感内容，请自行审慎判断并遵守当地法律法规。；因此产生的后果由您自行承担。",
                    style: bodyStyle,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    "3. 本应用展示的任何信息仅供参考与交流，不构成医疗/诊断/治疗建议；因此产生的后果（含生理、病理等）由您自行承担。",
                    style: bodyStyle,
                  ),
                  const SizedBox(height: 8),
                  Text("4. 我们可能在必要时更新协议内容；更新后继续使用视为您接受更新。", style: bodyStyle),
                  const SizedBox(height: 12),
                  Text("* 若您不同意上述条款，请停止登录并退出使用。", style: captionStyle),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: MaterialButton(
                  color: Theme.of(context).colorScheme.primary,
                  textColor: Theme.of(context).colorScheme.onPrimary,
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Padding(
                    padding: EdgeInsets.all(10),
                    child: Text("我知道了"),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoginDialog extends StatefulWidget {
  @override
  State<StatefulWidget> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  var _username = "";
  var _password = "";

  bool _loading = true, _saving = false, _loadFailed = false;
  bool _credentialsLoading = false;

  @override
  void initState() {
    super.initState();
    _loadCredentials();
  }

  Future<void> _loadCredentials() async {
    if (!mounted || _credentialsLoading) return;
    _credentialsLoading = true;
    try {
      final username = await methods.loadUsername();
      final password = await methods.loadPassword();
      if (!mounted) return;
      _username = username;
      _password = password;
      _loadFailed = false;
    } catch (_) {
      _loadFailed = true;
    } finally {
      _credentialsLoading = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 250,
      width: MediaQuery.of(context).size.width - 90,
      margin: const EdgeInsets.all(30),
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(10)),
        color: Theme.of(context).scaffoldBackgroundColor,
      ),
      child: Material(
        color: Colors.transparent,
        child: ListView(
          children: [
            if (_loading) const LinearProgressIndicator(),
            if (_loadFailed)
              TextButton(
                onPressed: () {
                  if (!mounted || _credentialsLoading) return;
                  setState(() {
                    _loading = true;
                    _loadFailed = false;
                  });
                  _loadCredentials();
                },
                child: const Text('凭据读取失败，点击重试'),
              ),
            Row(
              children: [
                IconButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                  },
                  icon: const BackButtonIcon(),
                ),
                Expanded(child: Container()),
              ],
            ),
            ListTile(
              title: Text("账号"),
              subtitle: Text(_username == "" ? "未设置" : _username),
              enabled: !_loading && !_saving && !_loadFailed,
              onTap: () => runUiAction(context, () async {
                String? input = await displayTextInputDialog(
                  context,
                  src: _username,
                  title: '账号',
                  hint: '请输入账号',
                );
                if (mounted && input != null) {
                  setState(() {
                    _username = input;
                  });
                }
              }),
            ),
            ListTile(
              title: const Text("密码"),
              subtitle: Text(_password == "" ? "未设置" : '\u2022' * 10),
              enabled: !_loading && !_saving && !_loadFailed,
              onTap: () => runUiAction(context, () async {
                String? input = await displayTextInputDialog(
                  context,
                  src: _password,
                  title: '密码',
                  hint: '请输入密码',
                  isPasswd: true,
                );
                if (mounted && input != null) {
                  setState(() {
                    _password = input;
                  });
                }
              }),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Container(
                  margin: const EdgeInsets.all(10),
                  child: MaterialButton(
                    color: Theme.of(context).colorScheme.primary,
                    textColor: Theme.of(context).colorScheme.onPrimary,
                    onPressed: () => runUiAction(context, () async {
                      if (_loading || _saving || _loadFailed) return;
                      setState(() => _saving = true);
                      try {
                        await login(_username, _password, context);
                        if (!mounted) return;
                        if (loginStatus == LoginStatus.loginSuccess) {
                          Navigator.of(context).pop();
                        } else {
                          defaultToast(context, loginMessage);
                        }
                      } finally {
                        if (mounted) setState(() => _saving = false);
                      }
                    }),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      child: const Text("保存"),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
