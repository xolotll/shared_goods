import 'package:flutter/material.dart';

/// Материал 3, светлая и темная темы, единый seed-цвет.
///
/// Основной цвет настраивается в профиле («Оформление») и хранится
/// в настройках устройства — см. [seedColorPresets] и провайдер
/// themeSeedProvider в core/app_providers.dart.
class AppTheme {
  AppTheme._();

  /// Основной цвет по умолчанию (первый пресет из [seedColorPresets]).
  static const Color defaultSeed = Color(0xFF4F46E5);

  static ThemeData light({Color? seedColor}) =>
      _base(Brightness.light, seedColor ?? defaultSeed);

  static ThemeData dark({Color? seedColor}) =>
      _base(Brightness.dark, seedColor ?? defaultSeed);

  static ThemeData _base(Brightness brightness, Color seedColor) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: brightness == Brightness.light
          ? const Color(0xFFF7F7FB)
          : scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: brightness == Brightness.light
            ? Colors.white
            : scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        elevation: 0,
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

/// Форматирование оценки: 8.33 -> «8,3».
String formatScore(double? score) {
  if (score == null) return '—';
  final rounded = (score * 10).roundToDouble() / 10;
  return rounded.toStringAsFixed(1).replaceAll('.', ',');
}

/// Цвет оценки 0..10: красный -> янтарный -> зеленый.
Color scoreColor(BuildContext context, double? score) {
  if (score == null) return Theme.of(context).colorScheme.outline;
  final clamped = score.clamp(0.0, 10.0);
  final scheme = Theme.of(context).colorScheme;
  if (clamped >= 7.5) return const Color(0xFF2E7D32);
  if (clamped >= 5) return const Color(0xFFF57F17);
  if (clamped >= 2.5) return Colors.orange.shade800;
  return scheme.error;
}

/// Пресет основного цвета для настройки «Оформление» в профиле.
class SeedColorPreset {
  const SeedColorPreset(this.color, this.label);

  final Color color;
  final String label;

  /// ARGB-значение для хранения в настройках (KeyValueStorage).
  int get argb => color.toARGB32();
}

/// Каталог пресетов основного цвета. Первый — стандартный
/// ([AppTheme.defaultSeed]).
const List<SeedColorPreset> seedColorPresets = [
  SeedColorPreset(Color(0xFF4F46E5), 'Индиго'),
  SeedColorPreset(Color(0xFF1565C0), 'Синий'),
  SeedColorPreset(Color(0xFF00897B), 'Бирюзовый'),
  SeedColorPreset(Color(0xFF2E7D32), 'Зелёный'),
  SeedColorPreset(Color(0xFFEF6C00), 'Оранжевый'),
  SeedColorPreset(Color(0xFFD81B60), 'Малиновый'),
  SeedColorPreset(Color(0xFF8E24AA), 'Фиолетовый'),
  SeedColorPreset(Color(0xFF455A64), 'Графит'),
];
