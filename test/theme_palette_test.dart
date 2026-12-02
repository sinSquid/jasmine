import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jasmine/configs/theme.dart' as app;
import 'package:jasmine/configs/theme_colors.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final previous = app.theme;
    app.theme = '0';
    addTearDown(() => app.theme = previous);
  });

  test('each palette keeps text and functional accents readable', () {
    double contrast(Color a, Color b) {
      final first = a.computeLuminance();
      final second = b.computeLuminance();
      return first > second
          ? (first + .05) / (second + .05)
          : (second + .05) / (first + .05);
    }

    for (final theme in [app.lightTheme, app.darkTheme]) {
      final scheme = theme.colorScheme;
      final accent = theme.extension<JasmineColors>()!;
      for (final (foreground, background) in [
        (scheme.onSurface, scheme.surface),
        (scheme.onSurfaceVariant, theme.scaffoldBackgroundColor),
        (scheme.onPrimary, scheme.primary),
        (scheme.onPrimaryContainer, scheme.primaryContainer),
        (scheme.onErrorContainer, scheme.errorContainer),
        (accent.download.foreground, accent.download.background),
        (accent.favorite.foreground, accent.favorite.background),
        (accent.comment.foreground, accent.comment.background),
      ]) {
        expect(contrast(foreground, background), greaterThanOrEqualTo(4.5));
      }
      final nav = theme.navigationBarTheme;
      expect(nav.indicatorColor, scheme.primaryContainer);
      expect(
        nav.iconTheme!.resolve({WidgetState.selected})!.color,
        scheme.primary,
      );
      expect(nav.iconTheme!.resolve({})!.color, scheme.onSurfaceVariant);
    }
  });

  test(
    'stored appearance switches surfaces and keeps the reader dark',
    () async {
      const channel = MethodChannel('methods');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var stored = '0';
      messenger.setMockMethodCallHandler(channel, (_) async {
        return '{"error_message":"","response_data":"$stored"}';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await app.initTheme();
      expect(app.lightTheme.scaffoldBackgroundColor, const Color(0xFFF7F8FA));
      expect(app.darkTheme.scaffoldBackgroundColor, const Color(0xFF11151B));
      stored = '1';
      await app.initTheme();
      expect(app.lightTheme.brightness, Brightness.light);
      expect(app.darkTheme.brightness, Brightness.light);
      expect(app.readerControlsTheme.brightness, Brightness.dark);
      stored = '2';
      await app.initTheme();
      expect(app.lightTheme.brightness, Brightness.dark);
      expect(app.darkTheme.brightness, Brightness.dark);
    },
  );

  testWidgets('framework back icons use Tabler and mirror with direction', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: app.lightTheme,
        home: const Scaffold(
          body: Column(
            children: [
              BackButtonIcon(),
              Directionality(
                textDirection: TextDirection.rtl,
                child: BackButtonIcon(),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byIcon(TablerIcons.arrowLeft), findsOneWidget);
    expect(find.byIcon(TablerIcons.arrowRight), findsOneWidget);
  });
}
