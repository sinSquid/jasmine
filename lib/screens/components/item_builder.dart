import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/basic/log.dart';

// 非全屏FutureBuilder封装
class ItemBuilder<T> extends StatelessWidget {
  final Future<T> future;
  final AsyncWidgetBuilder<T> successBuilder;
  final Future<dynamic> Function() onRefresh;
  final double? loadingHeight;
  final double? height;

  const ItemBuilder({
    Key? key,
    required this.future,
    required this.successBuilder,
    required this.onRefresh,
    this.height,
    this.loadingHeight,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        var _maxWidth = constraints.maxWidth;
        var _loadingHeight = height ?? loadingHeight ?? _maxWidth / 2;
        return FutureBuilder(
          future: future,
          builder: (BuildContext context, AsyncSnapshot<T> snapshot) {
            if (snapshot.hasError) {
              debugPrient("${snapshot.error}");
              debugPrient("${snapshot.stackTrace}");
              return InkWell(
                onTap: onRefresh,
                child: Container(
                  width: _maxWidth,
                  height: _loadingHeight,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            TablerIcons.refreshAlert,
                            color: colors.error,
                            size: 28,
                          ),
                          const SizedBox(height: 6),
                          Text('重试', style: TextStyle(color: colors.error)),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return SizedBox(
                width: _maxWidth,
                height: _loadingHeight,
                child: Center(
                  child: Icon(
                    TablerIcons.loader2,
                    color: colors.onSurfaceVariant,
                    size: 28,
                  ),
                ),
              );
            }
            return SizedBox(
              width: _maxWidth,
              height: height,
              child: successBuilder(context, snapshot),
            );
          },
        );
      },
    );
  }
}
