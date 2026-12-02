import 'package:flutter/material.dart';

typedef AccentColors = ({Color foreground, Color background});

/// Application-specific roles that complement Material's ColorScheme.
class JasmineColors extends ThemeExtension<JasmineColors> {
  const JasmineColors({
    required this.download,
    required this.favorite,
    required this.comment,
  });

  final AccentColors download;
  final AccentColors favorite;
  final AccentColors comment;

  static const light = JasmineColors(
    download: (foreground: Color(0xFF36665B), background: Color(0xFFE4F0EC)),
    favorite: (foreground: Color(0xFF755830), background: Color(0xFFF6EEDD)),
    comment: (foreground: Color(0xFF64557D), background: Color(0xFFF0ECF5)),
  );

  static const dark = JasmineColors(
    download: (foreground: Color(0xFF9FC4B7), background: Color(0xFF253B35)),
    favorite: (foreground: Color(0xFFDDC29E), background: Color(0xFF3B3226)),
    comment: (foreground: Color(0xFFC3B6D6), background: Color(0xFF332D42)),
  );

  static JasmineColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<JasmineColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  JasmineColors copyWith({
    AccentColors? download,
    AccentColors? favorite,
    AccentColors? comment,
  }) => JasmineColors(
    download: download ?? this.download,
    favorite: favorite ?? this.favorite,
    comment: comment ?? this.comment,
  );

  @override
  JasmineColors lerp(JasmineColors? other, double t) {
    if (other == null) return this;
    return JasmineColors(
      download: _mix(download, other.download, t),
      favorite: _mix(favorite, other.favorite, t),
      comment: _mix(comment, other.comment, t),
    );
  }

  static AccentColors _mix(AccentColors a, AccentColors b, double t) => (
    foreground: Color.lerp(a.foreground, b.foreground, t)!,
    background: Color.lerp(a.background, b.background, t)!,
  );
}

/// Reader chrome sits over unknown images and uses the same dark palette in
/// either app appearance.
abstract final class ReaderColors {
  static const canvas = Color(0xFF101318);
  static const overlay = Color(0xCC11151B);
  static const panel = Color(0xFF1B2028);
  static const divider = Color(0xFF303641);
  static const foreground = Color(0xFFEBEEF4);
  static const secondary = Color(0xFFA8B3C3);
  static const accent = Color(0xFFB3C6E3);
  static const selection = Color(0xFF26354A);
}
