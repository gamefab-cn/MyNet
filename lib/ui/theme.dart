import 'package:material_ui/material_ui.dart';

class MyNetColors {
  static const background = Color(0xFF0A0E15);
  static const sidebar = Color(0xFF0D131D);
  static const panel = Color(0xFF131B27);
  static const panelElevated = Color(0xFF182333);
  static const border = Color(0xFF263346);
  static const text = Color(0xFFE8EEF7);
  static const textMuted = Color(0xFF8E9CB2);
  static const accent = Color(0xFF7B6CFF);
  static const cyan = Color(0xFF4CC9F0);
  static const green = Color(0xFF3DDC97);
  static const orange = Color(0xFFFFB454);
  static const red = Color(0xFFFF6B81);
}

ThemeData buildMyNetTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: MyNetColors.accent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: MyNetColors.accent,
        secondary: MyNetColors.cyan,
        surface: MyNetColors.panel,
        error: MyNetColors.red,
        onSurface: MyNetColors.text,
      );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: MyNetColors.background,
    visualDensity: VisualDensity.standard,
    fontFamilyFallback: const ['Microsoft YaHei UI', 'Segoe UI'],
    dividerColor: MyNetColors.border,
    dialogTheme: const DialogThemeData(
      backgroundColor: MyNetColors.panelElevated,
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: MyNetColors.panelElevated,
      contentTextStyle: TextStyle(color: MyNetColors.text),
    ),
  );
}
