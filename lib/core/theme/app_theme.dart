import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import '../../features/state/settings_controller.dart';

/// Index 0 is the black-and-white default.
const accentPalette = <(String, Color?)>[
  ('Mono', null),
  ('Blue', Color(0xFF2563EB)),
  ('Red', Color(0xFFDC2626)),
  ('Yellow', Color(0xFFEAB308)),
  ('Green', Color(0xFF16A34A)),
  ('Purple', Color(0xFF9333EA)),
  ('Orange', Color(0xFFEA580C)),
  ('Pink', Color(0xFFDB2777)),
  ('Cyan', Color(0xFF0891B2)),
];

const fontFamilies = <String, String>{
  'Inter': FTypeface.defaultFontFamily,
  'System': 'Roboto',
  'Serif': 'serif',
  'Monospace': 'monospace',
};

/// Accent settings store 0 for mono, 1..8 for a palette entry, or an ARGB value
/// for a custom colour.
Color? accentColor(int value) {
  if (value > 0 && value < accentPalette.length) return accentPalette[value].$2;
  return value > 0xFFFFFF ? Color(value) : null;
}

Color onColor(Color c) => c.computeLuminance() > 0.45 ? const Color(0xFF000000) : const Color(0xFFFFFFFF);

class AppColors {
  AppColors(this.colors, this.secondaryAccent, this.userBubble);
  final FColors colors;
  final Color secondaryAccent;
  final Color userBubble;
}

AppColors resolveColors(SettingsController s, Brightness platform) {
  final mode = s.str('themeMode');
  Color? custom(String key) => mode == 'Custom' && s.integer(key) != 0 ? Color(s.integer(key)) : null;
  final customBg = custom('customBg');
  final dark = switch (mode) {
    'Light' => false,
    'Dark' || 'OLED' => true,
    'Custom' => customBg == null ? platform == Brightness.dark : customBg.computeLuminance() < 0.4,
    _ => platform == Brightness.dark,
  };
  var colors = dark ? FColors.neutralDark : FColors.neutralLight;
  if (mode == 'OLED') {
    colors = colors.copyWith(
        background: const Color(0xFF000000), card: const Color(0xFF000000), border: const Color(0xFF1F1F1F));
  }
  final surface = custom('customSurface');
  colors = colors.copyWith(
    background: customBg,
    card: surface,
    secondary: surface,
    muted: surface,
    foreground: custom('customText'),
    secondaryForeground: custom('customText'),
    border: custom('customBorder'),
  );
  final accent = accentColor(s.integer('accent'));
  if (accent != null) colors = colors.copyWith(primary: accent, primaryForeground: onColor(accent));
  final bubble = s.integer('userBubble');
  return AppColors(
    colors,
    accentColor(s.integer('accent2')) ?? accent ?? colors.foreground,
    bubble != 0 ? Color(bubble) : colors.secondary,
  );
}

bool get isTouchPlatform =>
    defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

FThemeData buildTheme(SettingsController s, Brightness platform) {
  final colors = resolveColors(s, platform).colors;
  final touch = isTouchPlatform;
  final typeface = FTypeface.inherit(colors: colors, touch: touch, fontFamily: fontFamilies[s.str('fontFamily')]!);
  return FThemeData(
    colors: colors,
    touch: touch,
    typography: FTypography(display: typeface, body: typeface),
  );
}

FontWeight messageWeight(SettingsController s) => switch (s.str('fontWeight')) {
      'Light' => FontWeight.w300,
      'Medium' => FontWeight.w500,
      _ => FontWeight.w400,
    };
