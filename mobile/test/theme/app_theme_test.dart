import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ladecockpit_mobile/theme/app_theme.dart';

void main() {
  group('AppTheme', () {
    test('uses the approved dark automotive palette', () {
      final theme = AppTheme.dark;

      expect(theme.brightness, Brightness.dark);
      expect(theme.scaffoldBackgroundColor, const Color(0xFF070B10));
      expect(theme.colorScheme.primary, AppTheme.accentTeal);
      expect(theme.colorScheme.secondary, AppTheme.accentGreen);
      expect(theme.cardTheme.color, AppTheme.surface);
    });

    testWidgets('applies the theme to a basic Material app', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(
            body: Card(child: Text('Ladecockpit')),
          ),
        ),
      );

      expect(find.text('Ladecockpit'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('classic look follows the web app and the phone brightness', () {
      expect(normalizeLook('classic'), lookClassic);
      expect(normalizeLook('modern'), lookDynamic);
      expect(normalizeLook('dynamic'), lookDynamic);
      expect(normalizeLook(null), lookClassic);

      final light = AppTheme.themeFor(lookClassic, Brightness.light);
      final dark = AppTheme.themeFor(lookClassic, Brightness.dark);
      expect(light.scaffoldBackgroundColor, const Color(0xFFFFFFFF));
      expect(light.colorScheme.primary, const Color(0xFF2A55C8));
      expect(dark.scaffoldBackgroundColor, const Color(0xFF000000));
      expect(AppTheme.themeFor(lookDynamic, Brightness.dark).scaffoldBackgroundColor,
          AppTheme.dark.scaffoldBackgroundColor);
    });
  });
}
