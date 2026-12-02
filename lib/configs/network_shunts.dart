import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/basic/commons.dart';
import 'package:jasmine/basic/methods.dart';
import 'package:jasmine/basic/ui_action.dart';

final ValueNotifier<int> shuntListsRevision = ValueNotifier(0);

String _apiHost = "";
String _cdnHost = "";
int _apiRevision = 0;
int _cdnRevision = 0;

String get currentApiHostName => _apiHost;

String get currentCdnHostName => _cdnHost;

Future<void> initApiHost() async {
  await reloadApiHosts();
}

Future<void> initCdnHost() async {
  await reloadCdnHosts();
}

Future<void> reloadApiHosts() async {
  final revision = ++_apiRevision;
  final host = await methods.loadApiHost();
  if (revision == _apiRevision) _apiHost = host;
}

Future<void> reloadCdnHosts() async {
  final revision = ++_cdnRevision;
  final host = await methods.loadCdnHost();
  if (revision == _cdnRevision) _cdnHost = host;
}

Future<void> refreshShuntLists() async {
  await reloadApiHosts();
  await reloadCdnHosts();
  shuntListsRevision.value++;
}

Future<void> chooseApiHost(BuildContext context) async {
  final choose = await showHostDialog(
    context: context,
    title: "API分流",
    manualTitle: "自定义 API 域名",
    load: methods.loadApiHostOptions,
    ping: methods.ping,
    addCustom: methods.addApiHostCustom,
    removeCustom: methods.removeApiHostCustom,
  );
  if (choose != null && choose.isNotEmpty) {
    await methods.saveApiHost(choose);
    await reloadApiHosts();
  }
}

Future<void> chooseCdnHost(BuildContext context) async {
  final choose = await showHostDialog(
    context: context,
    title: "图片分流",
    manualTitle: "自定义图片域名",
    load: methods.loadCdnHostOptions,
    ping: methods.pingCdn,
    addCustom: methods.addCdnHostCustom,
    removeCustom: methods.removeCdnHostCustom,
  );
  if (choose != null && choose.isNotEmpty) {
    await methods.saveCdnHost(choose);
    await reloadCdnHosts();
  }
}

Widget apiHostSetting() {
  return ValueListenableBuilder<int>(
    valueListenable: shuntListsRevision,
    builder: (context, value, child) {
      return ListTile(
        onTap: () => runUiAction(context, () async {
          await chooseApiHost(context);
          shuntListsRevision.value++;
        }),
        title: const Text("API分流"),
        subtitle: Text(_apiHost),
      );
    },
  );
}

Widget cdnHostSetting() {
  return ValueListenableBuilder<int>(
    valueListenable: shuntListsRevision,
    builder: (context, value, child) {
      return ListTile(
        onTap: () => runUiAction(context, () async {
          await chooseCdnHost(context);
          shuntListsRevision.value++;
        }),
        title: const Text("图片分流"),
        subtitle: Text(_cdnHost),
      );
    },
  );
}

Widget updateShuntsSetting() {
  return const UpdateShuntsTile();
}

class UpdateShuntsTile extends StatefulWidget {
  const UpdateShuntsTile({Key? key}) : super(key: key);

  @override
  State<UpdateShuntsTile> createState() => _UpdateShuntsTileState();
}

class _UpdateShuntsTileState extends State<UpdateShuntsTile> {
  bool _busy = false;

  Future<void> _update() async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
    });
    try {
      final result = await methods.updateShunts();
      await refreshShuntLists();
      if (!mounted) {
        return;
      }
      defaultToast(context, result.message);
    } catch (e) {
      if (!mounted) {
        return;
      }
      defaultToast(context, "$e");
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: _busy ? null : _update,
      title: const Text("更新分流"),
      subtitle: Text(_busy ? "正在更新 API 和图片域名" : "刷新 API 和图片域名"),
      trailing: _busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(TablerIcons.refresh),
    );
  }
}

Future<String?> showHostDialog({
  required BuildContext context,
  required String title,
  required String manualTitle,
  required Future<HostOptions> Function() load,
  required Future<int> Function(String host) ping,
  required Future<String> Function(String host) addCustom,
  required Future<void> Function(String host) removeCustom,
}) {
  return showDialog<String>(
    context: context,
    builder: (context) {
      return _HostDialog(
        title: title,
        manualTitle: manualTitle,
        load: load,
        ping: ping,
        addCustom: addCustom,
        removeCustom: removeCustom,
      );
    },
  );
}

class _HostDialog extends StatefulWidget {
  final String title;
  final String manualTitle;
  final Future<HostOptions> Function() load;
  final Future<int> Function(String host) ping;
  final Future<String> Function(String host) addCustom;
  final Future<void> Function(String host) removeCustom;

  const _HostDialog({
    required this.title,
    required this.manualTitle,
    required this.load,
    required this.ping,
    required this.addCustom,
    required this.removeCustom,
  });

  @override
  State<_HostDialog> createState() => _HostDialogState();
}

class _HostDialogState extends State<_HostDialog> {
  HostOptions? _options;
  List<String> _hosts = const [];
  final _pings = <String, Future<int>>{};
  final _lanes = [Future<void>.value(), Future<void>.value()];
  int _nextLane = 0;
  bool _mutating = false;

  Future<int> _ping(String host) => _pings.putIfAbsent(host, () {
    final lane = _nextLane++ % _lanes.length;
    final task = _lanes[lane].then((_) {
      if (!mounted || !_pings.containsKey(host)) throw StateError('测速已取消');
      return widget.ping(host);
    });
    _lanes[lane] = task.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return task;
  });
  Object? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final options = await widget.load();
      if (!mounted) {
        return;
      }
      setState(() {
        _options = options;
        _hosts = options.visible;
        final available = _hosts.toSet();
        _pings.removeWhere((host, _) => !available.contains(host));
        _error = null;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = error;
      });
    }
  }

  Future<void> _add() async {
    if (!mounted || _mutating) return;
    setState(() => _mutating = true);
    try {
      final host = await _inputHost(context, widget.manualTitle);
      if (host == null || host.isEmpty || !mounted) return;
      final saved = await widget.addCustom(host);
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(saved);
    } catch (error) {
      if (!mounted) {
        return;
      }
      defaultToast(context, "$error");
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _remove(String host) async {
    if (!mounted || _mutating) return;
    setState(() => _mutating = true);
    try {
      await widget.removeCustom(host);
      await refreshShuntLists();
      await _reload();
    } catch (error) {
      if (!mounted) {
        return;
      }
      defaultToast(context, "$error");
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = _options;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: double.maxFinite,
        height: MediaQuery.of(context).size.height * 0.45,
        child: options == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Text("$_error"),
              )
            : ListView.builder(
                itemCount: _hosts.length,
                itemBuilder: (context, i) {
                  final host = _hosts[i];
                  return _HostOptionRow(
                    host: host,
                    custom: options.isCustom(host),
                    ping: _ping(host),
                    onTap: _mutating
                        ? null
                        : () => Navigator.of(context).pop(host),
                    onDelete: !_mutating && options.isCustom(host)
                        ? () => _remove(host)
                        : null,
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: _mutating ? null : _add,
          child: const Text("自定义域名"),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text("取消"),
        ),
      ],
    );
  }
}

Future<String?> _inputHost(BuildContext context, String title) async {
  final result = (await displayTextInputDialog(
    context,
    title: title,
    hint: "www.example.com",
  ))?.trim();
  if (result == null || result.isEmpty) {
    return null;
  }
  return result;
}

class _HostOptionRow extends StatelessWidget {
  final String host;
  final bool custom;
  final Future<int> ping;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  const _HostOptionRow({
    required this.host,
    required this.custom,
    required this.ping,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(host)),
            FutureBuilder<int>(
              future: ping,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return _PingStatus(
                    "测速中",
                    Theme.of(context).colorScheme.primary,
                  );
                }
                if (snapshot.hasError) {
                  return _PingStatus("失败", Theme.of(context).colorScheme.error);
                }
                final latency = snapshot.requireData;
                if (latency <= 200) {
                  return _PingStatus(
                    "${latency}ms",
                    Theme.of(context).colorScheme.onSurface,
                  );
                }
                if (latency <= 500) {
                  return _PingStatus(
                    "${latency}ms",
                    Theme.of(context).colorScheme.onSurfaceVariant,
                  );
                }
                return _PingStatus(
                  "${latency}ms",
                  Theme.of(context).colorScheme.onSurfaceVariant,
                );
              },
            ),
            if (onDelete != null)
              IconButton(
                tooltip: custom ? "删除自定义域名" : null,
                onPressed: onDelete,
                icon: const Icon(TablerIcons.x, size: 18),
              ),
          ],
        ),
      ),
    );
  }
}

class _PingStatus extends StatelessWidget {
  final String title;
  final Color color;

  const _PingStatus(this.title, this.color);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('\u2022', style: TextStyle(color: color)),
        Text(" $title"),
      ],
    );
  }
}
