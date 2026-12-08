import 'package:material_ui/material_ui.dart';

/// Zentrales Gestaltungssystem der Ladecockpit-Handy-App.
///
/// Dieses Theme betrifft nur die Darstellung: API-Verhalten und Dashboard-Daten
/// gehören weiter den bestehenden Bildschirmen und dem Client.
/// Die Farben eines Schemas. Dunkel ist das ursprüngliche Erscheinungsbild,
/// Hell kommt für helle Systemeinstellung und Sonnenlicht dazu.
class _Palette {
  const _Palette({
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.accentGreen,
    required this.accentTeal,
    required this.warning,
    required this.error,
    required this.heroGradient,
  });

  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color accentGreen;
  final Color accentTeal;
  final Color warning;
  final Color error;
  final List<Color> heroGradient;
}

const _darkPalette = _Palette(
  background: Color(0xFF070B10),
  surface: Color(0xFF111820),
  surfaceElevated: Color(0xFF182329),
  border: Color(0xFF27333A),
  textPrimary: Color(0xFFF2F6FA),
  textSecondary: Color(0xFF8D9AAF),
  accentGreen: Color(0xFF39E6A5),
  accentTeal: Color(0xFF22C9C3),
  warning: Color(0xFFF5B85B),
  error: Color(0xFFFF6B70),
  heroGradient: [Color(0xFF172B30), Color(0xFF101820), Color(0xFF0D1218)],
);

// Textfarben und Akzente erreichen auf Weiß mindestens 4,5:1.
const _lightPalette = _Palette(
  background: Color(0xFFF3F6F8),
  surface: Color(0xFFFFFFFF),
  surfaceElevated: Color(0xFFE9EFF2),
  border: Color(0xFFC9D3DA),
  textPrimary: Color(0xFF0E1620),
  textSecondary: Color(0xFF4E5C6C),
  accentGreen: Color(0xFF0A7553),
  accentTeal: Color(0xFF0A7674),
  warning: Color(0xFF875800),
  error: Color(0xFFC0262D),
  heroGradient: [Color(0xFFDFF1EC), Color(0xFFEDF4F6), Color(0xFFF7FAFB)],
);

abstract final class AppTheme {
  static _Palette _palette = _darkPalette;

  /// Stellt die Farben auf das gerade aktive Schema um. Die App ruft das im
  /// `builder` von MaterialApp auf, bevor die Bildschirme gebaut werden.
  static void use(Brightness brightness) {
    _palette = brightness == Brightness.dark ? _darkPalette : _lightPalette;
  }

  static Color get background => _palette.background;
  static Color get surface => _palette.surface;
  static Color get surfaceElevated => _palette.surfaceElevated;
  static Color get border => _palette.border;
  static Color get textPrimary => _palette.textPrimary;
  static Color get textSecondary => _palette.textSecondary;
  static Color get accentGreen => _palette.accentGreen;
  static Color get accentTeal => _palette.accentTeal;
  static Color get warning => _palette.warning;
  static Color get error => _palette.error;

  /// Verlauf hinter der Fahrzeugkarte.
  static List<Color> get heroGradient => _palette.heroGradient;

  static ThemeData get dark => _build(_darkPalette, Brightness.dark);

  static ThemeData get light => _build(_lightPalette, Brightness.light);

  static ThemeData _build(_Palette palette, Brightness brightness) {
    final background = palette.background;
    final surface = palette.surface;
    final surfaceElevated = palette.surfaceElevated;
    final border = palette.border;
    final textPrimary = palette.textPrimary;
    final textSecondary = palette.textSecondary;
    final accentGreen = palette.accentGreen;
    final accentTeal = palette.accentTeal;
    final error = palette.error;
    final base = brightness == Brightness.dark
        ? ThemeData.dark().textTheme
        : ThemeData.light().textTheme;
    final scheme = ColorScheme.fromSeed(
      seedColor: accentTeal,
      brightness: brightness,
    ).copyWith(
      primary: accentTeal,
      secondary: accentGreen,
      surface: surface,
      error: error,
      onSurface: textPrimary,
      onPrimary: background,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      dividerColor: border,
      textTheme: base.apply(
        bodyColor: textPrimary,
        displayColor: textPrimary,
      ).copyWith(
        bodySmall: base.bodySmall?.copyWith(
          color: textSecondary,
        ),
        labelMedium: base.labelMedium?.copyWith(
          color: textSecondary,
          letterSpacing: 0.2,
        ),
        titleMedium: base.titleMedium?.copyWith(
          color: textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        margin: const EdgeInsets.symmetric(vertical: 7),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: border, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceElevated,
        labelStyle: TextStyle(color: textSecondary),
        hintStyle: TextStyle(color: textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: accentTeal, width: 1.5),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceElevated,
        contentTextStyle: TextStyle(color: textPrimary),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dividerTheme: DividerThemeData(
        color: border,
        thickness: 1,
        space: 1,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accentGreen,
        linearTrackColor: border,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accentGreen,
          foregroundColor: background,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          minimumSize: const Size(48, 48),
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accentTeal,
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: accentGreen.withValues(alpha: 0.15),
        labelTextStyle: const WidgetStatePropertyAll<TextStyle>(
          // 11 statt 12: Bei 12 passt „Ladevorgänge“ auf schmalen Handys nicht mehr in sein Feld.
          TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        elevation: 0,
      ),
      listTileTheme: ListTileThemeData(
        minVerticalPadding: 9,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        iconColor: textSecondary,
        textColor: textPrimary,
      ),
    );
  }
}
