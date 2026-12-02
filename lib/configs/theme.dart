import 'package:jasmine/basic/ui_action.dart';
import 'package:event/event.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../basic/commons.dart';
import '../basic/methods.dart';
import 'theme_colors.dart';

const _lightColorScheme = ColorScheme(
  brightness: Brightness.light,
  primary: Color(0xFF3D567F),
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: Color(0xFFE7EDF6),
  onPrimaryContainer: Color(0xFF3D567F),
  secondary: Color(0xFF606A79),
  onSecondary: Color(0xFFFFFFFF),
  secondaryContainer: Color(0xFFEEF1F5),
  onSecondaryContainer: Color(0xFF202631),
  error: Color(0xFF934655),
  onError: Color(0xFFFFFFFF),
  errorContainer: Color(0xFFF8E9EB),
  onErrorContainer: Color(0xFF934655),
  surface: Color(0xFFFFFFFF),
  surfaceTint: Colors.transparent,
  onSurface: Color(0xFF202631),
  onSurfaceVariant: Color(0xFF606A79),
  outline: Color(0xFF828D9D),
  outlineVariant: Color(0xFFE3E7ED),
  surfaceContainerLowest: Color(0xFFF7F8FA),
  surfaceContainerLow: Color(0xFFF7F8FA),
  surfaceContainer: Color(0xFFEEF1F5),
  surfaceContainerHigh: Color(0xFFE9EDF2),
  surfaceContainerHighest: Color(0xFFE3E7ED),
  inverseSurface: Color(0xFF1B2028),
  onInverseSurface: Color(0xFFEBEEF4),
  inversePrimary: Color(0xFFB3C6E3),
);

const _darkColorScheme = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xFFB3C6E3),
  onPrimary: Color(0xFF182337),
  primaryContainer: Color(0xFF26354A),
  onPrimaryContainer: Color(0xFFB3C6E3),
  secondary: Color(0xFFA8B3C3),
  onSecondary: Color(0xFF182337),
  secondaryContainer: Color(0xFF232A34),
  onSecondaryContainer: Color(0xFFEBEEF4),
  error: Color(0xFFDFA5AF),
  onError: Color(0xFF31141C),
  errorContainer: Color(0xFF422C35),
  onErrorContainer: Color(0xFFDFA5AF),
  surface: Color(0xFF1B2028),
  surfaceTint: Colors.transparent,
  onSurface: Color(0xFFEBEEF4),
  onSurfaceVariant: Color(0xFFA8B3C3),
  outline: Color(0xFF727F92),
  outlineVariant: Color(0xFF303641),
  surfaceContainerLowest: Color(0xFF11151B),
  surfaceContainerLow: Color(0xFF181D24),
  surfaceContainer: Color(0xFF232A34),
  surfaceContainerHigh: Color(0xFF29313D),
  surfaceContainerHighest: Color(0xFF303641),
  inverseSurface: Color(0xFFF7F8FA),
  onInverseSurface: Color(0xFF202631),
  inversePrimary: Color(0xFF3D567F),
);

final ThemeData _lightTheme = _buildAppTheme(
  _lightColorScheme,
  JasmineColors.light,
);
final ThemeData _darkTheme = _buildAppTheme(
  _darkColorScheme,
  JasmineColors.dark,
);

ThemeData get lightTheme => theme != "2" ? _lightTheme : _darkTheme;

ThemeData get darkTheme => theme != "1" ? _darkTheme : _lightTheme;

ThemeData get readerControlsTheme => _darkTheme;

const _propertyName = "theme";
late String theme = "0";

Map<String, String> _nameMap = {"0": "自动 (如果设备支持)", "1": "保持亮色", "2": "保持暗色"};

ThemeData _buildAppTheme(ColorScheme scheme, JasmineColors accents) {
  final brightness = scheme.brightness;
  final typography = Typography.material2021();
  final textTheme =
      (brightness == Brightness.light ? typography.black : typography.white)
          .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
  final navLabelStyle =
      (textTheme.labelSmall ??
              const TextStyle(fontSize: 11, fontWeight: FontWeight.w600))
          .copyWith(fontWeight: FontWeight.w600);
  final statusBarIconBrightness = brightness == Brightness.light
      ? Brightness.dark
      : Brightness.light;
  final statusBarBrightness = statusBarIconBrightness;
  final statusBarOverlay = SystemUiOverlayStyle(
    statusBarColor: scheme.surface,
    statusBarIconBrightness: statusBarIconBrightness,
    statusBarBrightness: statusBarBrightness,
  );
  final primaryButtonStyle = ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled) ? null : scheme.primary,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.disabled) ? null : scheme.onPrimary,
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    textStyle: WidgetStatePropertyAll(
      (textTheme.labelLarge ?? const TextStyle()).copyWith(
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    extensions: [accents],
    typography: typography,
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    scaffoldBackgroundColor: scheme.surfaceContainerLowest,
    dialogBackgroundColor: scheme.surface,
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (context) => Icon(
        Directionality.of(context) == TextDirection.rtl
            ? TablerIcons.arrowRight
            : TablerIcons.arrowLeft,
      ),
      closeButtonIconBuilder: (_) => const Icon(TablerIcons.x),
      drawerButtonIconBuilder: (_) => const Icon(TablerIcons.menu2),
      endDrawerButtonIconBuilder: (_) => const Icon(TablerIcons.menu2),
    ),
    appBarTheme: AppBarTheme(
      systemOverlayStyle: statusBarOverlay,
      backgroundColor: scheme.surface,
      surfaceTintColor: scheme.surfaceTint,
      foregroundColor: scheme.onSurface,
      elevation: 1,
      centerTitle: true,
      titleTextStyle: textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w600,
      ),
    ),
    bottomAppBarTheme: BottomAppBarThemeData(
      color: scheme.surface,
      elevation: 1,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: scheme.surfaceTint,
      indicatorColor: scheme.primaryContainer,
      elevation: 3,
      height: 70,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => navLabelStyle.copyWith(
          color: states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      elevation: 4,
    ),
    cardTheme: CardThemeData(
      color: scheme.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      surfaceTintColor: scheme.surfaceTint,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      contentTextStyle: textTheme.bodyMedium,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: scheme.surfaceContainer,
      contentTextStyle: textTheme.bodyMedium?.copyWith(
        color: scheme.onSurface,
        fontWeight: FontWeight.w500,
      ),
      behavior: SnackBarBehavior.floating,
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.primary),
      ),
      labelStyle: textTheme.bodyMedium?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(style: primaryButtonStyle),
    elevatedButtonTheme: ElevatedButtonThemeData(style: primaryButtonStyle),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.disabled) ? null : scheme.primary,
        ),
        shape: WidgetStatePropertyAll<RoundedRectangleBorder>(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.disabled) ? null : scheme.primary,
        ),
        textStyle: WidgetStatePropertyAll(
          textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainer,
      selectedColor: scheme.primaryContainer,
      secondarySelectedColor: scheme.primaryContainer,
      labelStyle: textTheme.bodyMedium,
      secondaryLabelStyle: textTheme.bodyMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: scheme.primary,
      unselectedLabelColor: scheme.onSurfaceVariant,
      indicatorColor: scheme.primary,
      dividerColor: scheme.outlineVariant,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.outlineVariant,
      thumbColor: scheme.primary,
      overlayColor: scheme.primary.withValues(alpha: .16),
      trackHeight: 3,
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: 0.8,
    ),
  );
}

Future initTheme() async {
  SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.edgeToEdge,
    overlays: SystemUiOverlay.values,
  );
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(statusBarColor: Colors.transparent),
  );
  theme = await methods.loadProperty(_propertyName);
  if (theme == "") {
    theme = "0";
  }
  themeEvent.broadcast();
}

String themeName() {
  return _nameMap[theme] ?? "-";
}

Future chooseTheme(BuildContext context) async {
  String? choose = await chooseMapDialog(
    context,
    title: "选择主题",
    values: _nameMap.map((key, value) => MapEntry(value, key)),
  );
  if (choose != null) {
    await methods.saveProperty(_propertyName, choose);
    theme = choose;
    themeEvent.broadcast();
  }
}

final themeEvent = Event();

Widget themeSetting(BuildContext context) {
  return SettingsBuilder(
    builder: (BuildContext context, void Function(void Function()) setState) {
      return ListTile(
        onTap: () => runUiAction(context, () async {
          await chooseTheme(context);
          setState(() => {});
        }),
        title: const Text("主题"),
        subtitle: Text(_nameMap[theme] ?? ""),
      );
    },
  );
}
