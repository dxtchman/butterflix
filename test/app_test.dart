import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediafy/app.dart';
import 'package:mediafy/core/state.dart';
import 'package:mediafy/theme/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> boot(WidgetTester tester, {required String theme, required Size size}) async {
  SharedPreferences.setMockInitialValues({'theme': theme});
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs)],
      retry: (_, _) => null,
      child: const MediafyApp(),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  for (final look in allLooks) {
    for (final (label, size) in [('phone', const Size(400, 860)), ('desktop', const Size(1440, 900))]) {
      testWidgets('${look.name} on $label: welcome, demo library, details, settings', (tester) async {
        await boot(tester, theme: look.id, size: size);
        expect(find.text('Jellyfin or Emby'), findsOneWidget);
        expect(find.text('Plex'), findsOneWidget);

        await tester.tap(find.text('Just looking? Try the demo library'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Continue watching'), findsOneWidget);
        expect(find.text('More info'), findsWidgets);

        // Open a title from the hero.
        await tester.tap(find.text('More info').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byTooltip('Back'), findsWidgets);
        await tester.tap(find.byTooltip('Back').first);
        await tester.pump(const Duration(milliseconds: 500));

        // Switch themes from Settings.
        final settings = find.text('Settings');
        await tester.tap(settings.evaluate().isNotEmpty ? settings.last : find.byTooltip('Settings'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Cinema'), findsOneWidget);
        expect(find.text('Glass'), findsOneWidget);
        expect(find.text('Wave'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a series opens on its seasons and episodes', (tester) async {
    await boot(tester, theme: 'wave', size: const Size(1440, 900));
    await tester.tap(find.text('Just looking? Try the demo library'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Library'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Shows'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Signal & Noise').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.widgetWithText(ChoiceChip, 'Season 1'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -600));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Pilot'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
