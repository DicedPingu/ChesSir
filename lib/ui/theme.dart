import 'package:material_ui/material_ui.dart';

/// Colours used by the board and the app around it.
abstract final class Palette {
  static const Color ground = Color(0xFF151D24);
  static const Color surface = Color(0xFF1F2A33);
  static const Color line = Color(0xFF364754);
  static const Color text = Color(0xFFE9EEF0);
  static const Color muted = Color(0xFFA3B4BE);
  static const Color accent = Color(0xFFEBB44A);

  static const Color lightSquare = Color(0xFFDFE5E5);
  static const Color darkSquare = Color(0xFF90A4AE);

  // Land and other marks that belong to a side. Amber and violet stay apart
  // for colour-blind players.
  static const Color whiteLand = Color(0xFFE59E1B);
  static const Color blackLand = Color(0xFF6A4FD0);

  static const Color danger = Color(0xFFD8432F);
  static const Color good = Color(0xFF63B27B);
}

ThemeData buildTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Palette.accent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: Palette.accent,
        onPrimary: const Color(0xFF231A06),
        surface: Palette.ground,
        onSurface: Palette.text,
        onSurfaceVariant: Palette.muted,
        outline: Palette.line,
        outlineVariant: Palette.line,
        secondaryContainer: const Color(0xFF3B4C59),
        onSecondaryContainer: Palette.text,
      );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: Palette.ground,
    dialogTheme: const DialogThemeData(backgroundColor: Palette.surface),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        foregroundColor: Palette.text,
        side: const BorderSide(color: Palette.line),
      ),
    ),
  );
}

/// Headings use the platform serif, like a printed chess column.
const TextStyle headingStyle = TextStyle(
  fontFamily: 'serif',
  fontWeight: FontWeight.w600,
  color: Palette.text,
  height: 1.15,
);
