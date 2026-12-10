import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _themeKey = 'lightyear.theme_mode';
const _seed = Color(0xFF5C4EE5);
final appThemeMode = ValueNotifier<ThemeMode>(ThemeMode.system);

Future<void> loadAppTheme() async {
  try {
    final stored = await SharedPreferencesAsync().getString(_themeKey);
    for (final mode in ThemeMode.values) {
      if (mode.name == stored) {
        appThemeMode.value = mode;
        break;
      }
    }
  } catch (_) {
    debugPrint('No se pudo cargar la apariencia guardada.');
  }
}

Future<void> setAppTheme(ThemeMode mode) async {
  appThemeMode.value = mode;
  try {
    await SharedPreferencesAsync().setString(_themeKey, mode.name);
  } catch (_) {
    debugPrint('No se pudo guardar la apariencia.');
  }
}

ThemeData buildAppTheme(Brightness brightness) {
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: brightness,
    ),
    useMaterial3: true,
  );
}
