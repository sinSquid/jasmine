import 'package:flutter/material.dart';

class ContentLoading extends StatelessWidget {
  final String label;

  const ContentLoading({Key? key, this.label = "加载中"}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        var width = constraints.maxWidth;
        var height = constraints.maxHeight;
        var min = width < height ? width : height;
        final indicatorSize = (min / 2).clamp(0.0, 36.0).toDouble();
        var theme = Theme.of(context);
        return Center(
          child: Column(
            children: [
              Expanded(child: Container()),
              SizedBox(
                width: indicatorSize,
                height: indicatorSize,
                child: CircularProgressIndicator(
                  color: theme.colorScheme.secondary,
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHigh,
                ),
              ),
              SizedBox(height: (min / 10).clamp(0.0, 12.0).toDouble()),
              Text(label, style: theme.textTheme.bodyMedium),
              Expanded(child: Container()),
            ],
          ),
        );
      },
    );
  }
}
