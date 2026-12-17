import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Couleurs de l'interface (maquette : voir CLAUDE.md).
/// Le rouge est réservé au cercle du fugitif et au danger.
abstract final class AppColors {
  static const background = Color(0xFF141617);
  static const surface = Color(0xFF212526);
  static const ink = Color(0xFFF4F2EC);
  static const muted = Color(0xFFB9BDBC);
  static const line = Color(0xFF5B6265);
  static const hunter = Color(0xFFFFB23E);
  static const onHunter = Color(0xFF1B1406);
  static const fugitive = Color(0xFF86CCFF);
  static const danger = Color(0xFFD42A1C);
  static const dangerDark = Color(0xFF8F1A10);
  static const circle = Color(0xFFFF5A48);
  static const error = Color(0xFFFF9C90);

  static Color role({required bool isFugitive}) => isFugitive ? fugitive : hunter;
}

/// Titres et comptes à rebours : condensé, chiffres de largeur fixe.
TextStyle displayStyle(double size) => TextStyle(
      fontFamily: 'BarlowCondensed',
      fontWeight: FontWeight.w700,
      fontSize: size,
      height: 1,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: AppColors.hunter,
    onPrimary: AppColors.onHunter,
    secondary: AppColors.fugitive,
    onSecondary: AppColors.background,
    surface: AppColors.background,
    onSurface: AppColors.ink,
    onSurfaceVariant: AppColors.muted,
    surfaceContainerLow: AppColors.surface,
    surfaceContainer: AppColors.surface,
    surfaceContainerHigh: AppColors.surface,
    surfaceContainerHighest: AppColors.surface,
    outline: AppColors.line,
    outlineVariant: AppColors.line,
    error: AppColors.error,
    onError: AppColors.background,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  const label = TextStyle(fontFamily: 'Barlow', fontSize: 18, fontWeight: FontWeight.w600);
  const minSize = Size(64, 56);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Barlow',
    scaffoldBackgroundColor: AppColors.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.background,
      systemOverlayStyle: SystemUiOverlayStyle.light,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: minSize, shape: shape, textStyle: label),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: minSize,
        shape: shape,
        textStyle: label,
        side: const BorderSide(color: AppColors.line, width: 2),
      ),
    ),
  );
}
