import 'package:material_ui/material_ui.dart';

const brandBlue = Color(0xFF1D4ED8);
const sidebarColor = Color(0xFFEEF1F5);

/// Font family for commands and hostnames.
const monoFont = 'UbuntuMono';

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: brandBlue,
    brightness: Brightness.light,
  ).copyWith(primary: brandBlue);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Ubuntu',
    scaffoldBackgroundColor: Colors.white,
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
    ),
  );
}
