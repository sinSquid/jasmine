import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/basic/log.dart';
import 'error_types.dart';

class ContentError extends StatelessWidget {
  final Object? error;
  final StackTrace? stackTrace;
  final Future<void> Function() onRefresh;

  const ContentError({
    Key? key,
    required this.error,
    required this.stackTrace,
    required this.onRefresh,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    var type = errorType("$error");
    late String message;
    late IconData iconData;
    switch (type) {
      case ERROR_TYPE_NETWORK:
        iconData = TablerIcons.wifiOff;
        message = "连接不上啦, 请检查网络";
        break;
      case ERROR_TYPE_PERMISSION:
        iconData = TablerIcons.circleX;
        message = "没有权限或路径不可用";
        break;
      case ERROR_TYPE_TIME:
        iconData = TablerIcons.clockOff;
        message = "请检查设备时间";
        break;
      case ERROR_TYPE_UNDER_REVIEW:
        iconData = TablerIcons.circleX;
        message = "资源未审核或不可用";
        break;
      default:
        iconData = TablerIcons.circleX;
        message = "啊哦, 被玩坏了";
        break;
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        debugPrient("$error");
        debugPrient("$stackTrace");
        var width = constraints.maxWidth;
        var height = constraints.maxHeight;
        var min = width < height ? width : height;
        final iconSize = (min * .18).clamp(0.0, 48.0).toDouble();
        var textSize = min / 16;
        var tipSize = min / 20;
        var infoSize = min / 30;
        return GestureDetector(
          onTap: onRefresh,
          child: ListView(
            children: [
              Container(
                height: height,
                child: Column(
                  children: [
                    Expanded(child: Container()),
                    Container(
                      child: Icon(
                        iconData,
                        size: iconSize,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    Container(height: min / 10),
                    Container(
                      padding: const EdgeInsets.only(left: 30, right: 30),
                      child: Text(
                        message,
                        style: TextStyle(fontSize: textSize),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    Text('(点击刷新)', style: TextStyle(fontSize: tipSize)),
                    Container(height: min / 15),
                    Text('$error', style: TextStyle(fontSize: infoSize)),
                    Expanded(child: Container()),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
