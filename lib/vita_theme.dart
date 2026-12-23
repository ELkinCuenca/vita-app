import 'package:flutter/material.dart';

abstract class VC {
  static const primary   = Color(0xFF2D6A4F);
  static const secondary = Color(0xFF3A6EA5);
  static const bgDark    = Color(0xFF0A0F0D);
  static const bgLight   = Color(0xFFF2F6F3);
}

// Card/elevated surface token — differs between dark (#1A2420) and light (#FFFFFF).
// colorScheme.surface is reserved for scaffold background; this extension carries
// the card-level surface so widgets don't need to hard-code theme-specific values.
@immutable
class VitaColors extends ThemeExtension<VitaColors> {
  final Color cardSurface;

  const VitaColors({required this.cardSurface});

  static VitaColors of(BuildContext context) =>
      Theme.of(context).extension<VitaColors>()!;

  @override
  VitaColors copyWith({Color? cardSurface}) =>
      VitaColors(cardSurface: cardSurface ?? this.cardSurface);

  @override
  VitaColors lerp(ThemeExtension<VitaColors>? other, double t) {
    if (other is! VitaColors) return this;
    return VitaColors(cardSurface: Color.lerp(cardSurface, other.cardSurface, t)!);
  }
}

ThemeData get vitaDarkTheme  => _buildTheme(Brightness.dark);
ThemeData get vitaLightTheme => _buildTheme(Brightness.light);

ThemeData _buildTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;

  // Palette — light values verified for WCAG AA contrast
  final bg           = isDark ? const Color(0xFF0A0F0D) : const Color(0xFFF2F6F3);
  final cardSurface  = isDark ? const Color(0xFF1A2420) : const Color(0xFFFFFFFF);
  final onSurface    = isDark ? const Color(0xFFE8ECEA) : const Color(0xFF0F1C17);
  final onSurfaceVar = isDark ? const Color(0xFF8B958F) : const Color(0xFF4D5E56);
  final outline      = isDark ? const Color(0xFF2A3830) : const Color(0xFFC8D8CE);

  final cs = isDark
      ? ColorScheme.dark(
          primary: VC.primary,
          onPrimary: Colors.white,
          secondary: VC.secondary,
          onSecondary: Colors.white,
          surface: bg,
          onSurface: onSurface,
          onSurfaceVariant: onSurfaceVar,
          outline: outline,
        )
      : ColorScheme.light(
          primary: VC.primary,
          onPrimary: Colors.white,
          secondary: VC.secondary,
          onSecondary: Colors.white,
          surface: bg,
          onSurface: onSurface,
          onSurfaceVariant: onSurfaceVar,
          outline: outline,
        );

  return ThemeData(
    brightness: brightness,
    colorScheme: cs,
    scaffoldBackgroundColor: bg,
    extensions: [VitaColors(cardSurface: cardSurface)],
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      elevation: 0,
      centerTitle: false,
      iconTheme: IconThemeData(color: onSurface),
      titleTextStyle: TextStyle(
        color: onSurface,
        fontSize: 18,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cardSurface,
      hintStyle: TextStyle(color: onSurfaceVar, fontSize: 14),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(28),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(28),
        borderSide: BorderSide(color: outline, width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(28),
        borderSide: const BorderSide(color: VC.primary, width: 1.5),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: VC.primary,
      inactiveTrackColor: outline,
      thumbColor: VC.primary,
      overlayColor: VC.primary.withValues(alpha: 0.18),
      valueIndicatorColor: VC.primary,
      valueIndicatorTextStyle: const TextStyle(color: Colors.white),
    ),
    dividerColor: outline,
  );
}
