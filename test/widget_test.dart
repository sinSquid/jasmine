import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/screens/components/avatar.dart';
import 'package:jasmine/screens/components/content_loading.dart';
import 'package:jasmine/screens/components/content_error.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

void main() {
  testWidgets('loading state shows progress and its label', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ContentLoading(label: '正在加载')),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      tester.getSize(find.byType(CircularProgressIndicator)).width,
      lessThanOrEqualTo(36),
    );
    expect(find.text('正在加载'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('page errors keep the icon bounded and can still refresh', (
    tester,
  ) async {
    var refreshed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ContentError(
            error: 'fixture unavailable',
            stackTrace: null,
            onRefresh: () async {
              refreshed = true;
            },
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(Icon)).width, lessThanOrEqualTo(48));
    await tester.tap(find.text('(点击刷新)'));
    expect(refreshed, isTrue);
  });

  testWidgets('the avatar placeholder leaves space around the status icon', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: Avatar('?v=0?v=', size: 50))),
      ),
    );
    expect(
      tester.getSize(find.byIcon(TablerIcons.clock)).width,
      lessThanOrEqualTo(24),
    );
    expect(tester.getSize(find.byType(ClipRRect)).width, 50);
  });
}
