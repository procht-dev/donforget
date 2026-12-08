import 'package:material_ui/material_ui.dart';

/// Semantic color tokens generated from `md/design-system/tokens.json`
/// following UI/UX Pro Max WCAG AA/AAA light and dark contrast pairs.
@immutable
final class DonforgetColors extends ThemeExtension<DonforgetColors> {
  const DonforgetColors({
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondary,
    required this.onSecondary,
    required this.accent,
    required this.onAccent,
    required this.accentContainer,
    required this.onAccentContainer,
    required this.background,
    required this.foreground,
    required this.card,
    required this.cardForeground,
    required this.muted,
    required this.mutedForeground,
    required this.border,
    required this.destructive,
    required this.onDestructive,
    required this.warning,
    required this.onWarning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.success,
    required this.onSuccess,
    required this.ring,
  });

  final Color primary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color secondary;
  final Color onSecondary;
  final Color accent;
  final Color onAccent;
  final Color accentContainer;
  final Color onAccentContainer;
  final Color background;
  final Color foreground;
  final Color card;
  final Color cardForeground;
  final Color muted;
  final Color mutedForeground;
  final Color border;
  final Color destructive;
  final Color onDestructive;
  final Color warning;
  final Color onWarning;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color success;
  final Color onSuccess;
  final Color ring;

  static const light = DonforgetColors(
    primary: Color(0xFF0F766E),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFCCFBF1),
    onPrimaryContainer: Color(0xFF115E59),
    secondary: Color(0xFF0D9488),
    onSecondary: Color(0xFFFFFFFF),
    accent: Color(0xFFC2410C),
    onAccent: Color(0xFFFFFFFF),
    accentContainer: Color(0xFFFFEDD5),
    onAccentContainer: Color(0xFF9A3412),
    background: Color(0xFFF4FAF9),
    foreground: Color(0xFF0F172A),
    card: Color(0xFFFFFFFF),
    cardForeground: Color(0xFF0F172A),
    muted: Color(0xFFE2EEEC),
    mutedForeground: Color(0xFF475569),
    border: Color(0xFFB8D8D3),
    destructive: Color(0xFFB91C1C),
    onDestructive: Color(0xFFFFFFFF),
    warning: Color(0xFFB45309),
    onWarning: Color(0xFFFFFFFF),
    warningContainer: Color(0xFFFEF3C7),
    onWarningContainer: Color(0xFF78350F),
    success: Color(0xFF15803D),
    onSuccess: Color(0xFFFFFFFF),
    ring: Color(0xFF0F766E),
  );

  static const dark = DonforgetColors(
    primary: Color(0xFF2DD4BF),
    onPrimary: Color(0xFF042F2E),
    primaryContainer: Color(0xFF115E59),
    onPrimaryContainer: Color(0xFFCCFBF1),
    secondary: Color(0xFF14B8A6),
    onSecondary: Color(0xFF042F2E),
    accent: Color(0xFFFB923C),
    onAccent: Color(0xFF1C0A00),
    accentContainer: Color(0xFF7C2D12),
    onAccentContainer: Color(0xFFFFEDD5),
    background: Color(0xFF0B1315),
    foreground: Color(0xFFF1F5F9),
    card: Color(0xFF111D20),
    cardForeground: Color(0xFFF1F5F9),
    muted: Color(0xFF1B2A2E),
    mutedForeground: Color(0xFFCBD5E1),
    border: Color(0xFF2A4146),
    destructive: Color(0xFFF87171),
    onDestructive: Color(0xFF450A0A),
    warning: Color(0xFFFBBF24),
    onWarning: Color(0xFF451A03),
    warningContainer: Color(0xFF451A03),
    onWarningContainer: Color(0xFFFEF3C7),
    success: Color(0xFF4ADE80),
    onSuccess: Color(0xFF052E16),
    ring: Color(0xFF2DD4BF),
  );

  @override
  DonforgetColors copyWith({
    Color? primary,
    Color? onPrimary,
    Color? primaryContainer,
    Color? onPrimaryContainer,
    Color? secondary,
    Color? onSecondary,
    Color? accent,
    Color? onAccent,
    Color? accentContainer,
    Color? onAccentContainer,
    Color? background,
    Color? foreground,
    Color? card,
    Color? cardForeground,
    Color? muted,
    Color? mutedForeground,
    Color? border,
    Color? destructive,
    Color? onDestructive,
    Color? warning,
    Color? onWarning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? success,
    Color? onSuccess,
    Color? ring,
  }) {
    return DonforgetColors(
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      primaryContainer: primaryContainer ?? this.primaryContainer,
      onPrimaryContainer: onPrimaryContainer ?? this.onPrimaryContainer,
      secondary: secondary ?? this.secondary,
      onSecondary: onSecondary ?? this.onSecondary,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      accentContainer: accentContainer ?? this.accentContainer,
      onAccentContainer: onAccentContainer ?? this.onAccentContainer,
      background: background ?? this.background,
      foreground: foreground ?? this.foreground,
      card: card ?? this.card,
      cardForeground: cardForeground ?? this.cardForeground,
      muted: muted ?? this.muted,
      mutedForeground: mutedForeground ?? this.mutedForeground,
      border: border ?? this.border,
      destructive: destructive ?? this.destructive,
      onDestructive: onDestructive ?? this.onDestructive,
      warning: warning ?? this.warning,
      onWarning: onWarning ?? this.onWarning,
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
      success: success ?? this.success,
      onSuccess: onSuccess ?? this.onSuccess,
      ring: ring ?? this.ring,
    );
  }

  @override
  DonforgetColors lerp(DonforgetColors? other, double t) {
    if (other is! DonforgetColors) return this;
    return DonforgetColors(
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      primaryContainer:
          Color.lerp(primaryContainer, other.primaryContainer, t)!,
      onPrimaryContainer:
          Color.lerp(onPrimaryContainer, other.onPrimaryContainer, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      onSecondary: Color.lerp(onSecondary, other.onSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      accentContainer: Color.lerp(accentContainer, other.accentContainer, t)!,
      onAccentContainer:
          Color.lerp(onAccentContainer, other.onAccentContainer, t)!,
      background: Color.lerp(background, other.background, t)!,
      foreground: Color.lerp(foreground, other.foreground, t)!,
      card: Color.lerp(card, other.card, t)!,
      cardForeground: Color.lerp(cardForeground, other.cardForeground, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      mutedForeground: Color.lerp(mutedForeground, other.mutedForeground, t)!,
      border: Color.lerp(border, other.border, t)!,
      destructive: Color.lerp(destructive, other.destructive, t)!,
      onDestructive: Color.lerp(onDestructive, other.onDestructive, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      onWarning: Color.lerp(onWarning, other.onWarning, t)!,
      warningContainer:
          Color.lerp(warningContainer, other.warningContainer, t)!,
      onWarningContainer:
          Color.lerp(onWarningContainer, other.onWarningContainer, t)!,
      success: Color.lerp(success, other.success, t)!,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t)!,
      ring: Color.lerp(ring, other.ring, t)!,
    );
  }
}

/// Consistent 4/8dp spacing rhythm tokens.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

/// Flat design corner radius tokens.
abstract final class AppRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double pill = 999;
}

/// Motion timing tokens respecting system reduced-motion preferences.
abstract final class AppMotion {
  static Duration fast(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 150);

  static Duration standard(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220);

  static Duration exit(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 140);
}

abstract final class DonforgetTheme {
  static ThemeData light() => _build(Brightness.light, DonforgetColors.light);
  static ThemeData dark() => _build(Brightness.dark, DonforgetColors.dark);

  static ThemeData _build(Brightness brightness, DonforgetColors c) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.primary,
      onPrimary: c.onPrimary,
      primaryContainer: c.primaryContainer,
      onPrimaryContainer: c.onPrimaryContainer,
      secondary: c.secondary,
      onSecondary: c.onSecondary,
      secondaryContainer: c.muted,
      onSecondaryContainer: c.foreground,
      tertiary: c.accent,
      onTertiary: c.onAccent,
      tertiaryContainer: c.accentContainer,
      onTertiaryContainer: c.onAccentContainer,
      error: c.destructive,
      onError: c.onDestructive,
      surface: c.background,
      onSurface: c.foreground,
      surfaceContainerHighest: c.muted,
      onSurfaceVariant: c.mutedForeground,
      outline: c.border,
      outlineVariant: c.border,
    );

    const fontFallback = <String>['SF Pro Text', 'Roboto', 'sans-serif'];

    final textTheme = TextTheme(
      headlineMedium: TextStyle(
        fontFamily: 'Inter',
        fontFamilyFallback: fontFallback,
        fontSize: 28,
        fontWeight: FontWeight.w700,
        height: 1.2,
        color: c.foreground,
      ),
      headlineSmall: TextStyle(
        fontFamily: 'Inter',
        fontFamilyFallback: fontFallback,
        fontSize: 22,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: c.foreground,
      ),
      titleMedium: TextStyle(
        fontFamily: 'Inter',
        fontFamilyFallback: fontFallback,
        fontSize: 18,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: c.foreground,
      ),
      bodyLarge: TextStyle(
        fontFamily: 'Inter',
        fontFamilyFallback: fontFallback,
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: c.foreground,
      ),
      bodyMedium: TextStyle(
        fontFamily: 'Inter',
        fontFamilyFallback: fontFallback,
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: c.mutedForeground,
      ),
      labelLarge: TextStyle(
        fontFamily: 'Inter',
        fontFamilyFallback: fontFallback,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: c.foreground,
      ),
      bodySmall: TextStyle(
        fontFamily: 'Inter',
        fontFamilyFallback: fontFallback,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 1.4,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: c.mutedForeground,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.background,
      textTheme: textTheme,
      extensions: [c],
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        foregroundColor: c.foreground,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.headlineSmall,
      ),
      cardTheme: CardThemeData(
        color: c.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: c.border, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: c.border,
        thickness: 1,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          side: BorderSide(color: c.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? c.muted : c.card,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: BorderSide(color: c.ring, width: 2),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? c.muted : c.foreground,
        contentTextStyle: textTheme.bodyLarge?.copyWith(
          color: isDark ? c.foreground : Colors.white,
        ),
      ),
    );
  }
}

extension DonforgetThemeContext on BuildContext {
  DonforgetColors get dfColors =>
      Theme.of(this).extension<DonforgetColors>() ?? DonforgetColors.light;
}
