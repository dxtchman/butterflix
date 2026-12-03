import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butterflix/ui/cards.dart';
import 'package:butterflix/app.dart';
import 'package:butterflix/core/state.dart';
import 'package:butterflix/theme/themes.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> boot(
  WidgetTester tester, {
  required String theme,
  required Size size,
  Map<String, Object> extra = const {},
}) async {
  SharedPreferences.setMockInitialValues({'theme': theme, 'onboarded': true, ...extra});
  FlutterSecureStorage.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs)],
      retry: (_, _) => null,
      child: const ButterflixApp(),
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

  testWidgets('first launch asks for a theme before any server', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [prefsProvider.overrideWithValue(prefs)],
        retry: (_, _) => null,
        child: const ButterflixApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Pick your look'), findsOneWidget);
    expect(find.text('Jellyfin or Emby'), findsNothing);

    await tester.tap(find.text('Glass'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(prefs.getString('theme'), 'glass');
    await tester.tap(find.text('Continue with Glass'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(prefs.getBool('onboarded'), isTrue);
    expect(find.text('Jellyfin or Emby'), findsOneWidget);

    await tester.tap(find.text('Change look'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Pick your look'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('two servers: one card per title, Play from lists both', (tester) async {
    final accounts = jsonEncode([
      {'kind': 'demo', 'serverId': 'home', 'serverName': 'Home server', 'baseUrl': '', 'userId': 'u', 'userName': 'me'},
      {
        'kind': 'demo',
        'serverId': 'cabin',
        'serverName': 'Cabin server',
        'baseUrl': '',
        'userId': 'u',
        'userName': 'me',
      },
    ]);
    await boot(tester, theme: 'wave', size: const Size(1440, 900), extra: {'accounts.v1': accounts});
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(ServersBadge), findsWidgets, reason: 'shared titles show an "on 2 servers" badge');
    await tester.dragUntilVisible(
      find.text('Top picks for you'),
      find.byType(CustomScrollView).first,
      const Offset(0, -300),
    );
    expect(find.text('Top picks for you'), findsOneWidget);
    expect(find.textContaining('Based on'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 3000));
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Library'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Movies · Home server'), findsOneWidget);
    expect(find.text('Movies · Cabin server'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('All movies'), findsOneWidget);
    expect(find.text('16 titles on all servers'), findsOneWidget, reason: 'same 16 films on both: shown once');

    await tester.tap(find.text('For You'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('More info').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('On 2 servers'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Play from'), findsOneWidget);
    expect(find.text('Home server'), findsOneWidget);
    expect(find.text('Cabin server'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Genres page lists genres across servers and opens one', (tester) async {
    await boot(tester, theme: 'cinema', size: const Size(1440, 900));
    await tester.tap(find.text('Just looking? Try the demo library'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Genres').first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Sci-Fi'), findsOneWidget);
    expect(find.text('Drama'), findsOneWidget);
    await tester.tap(find.text('Sci-Fi'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Glass Garden'), findsWidgets);
    expect(find.textContaining('titles'), findsOneWidget);
    await tester.tap(find.text('Shows'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Glass Garden'), findsNothing);
    expect(find.text('Signal & Noise'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profiles: who is watching, own servers, kids filter', (tester) async {
    final accounts = jsonEncode([
      {
        'kind': 'demo',
        'serverId': 'home',
        'serverName': 'Home server',
        'baseUrl': '',
        'userId': 'a',
        'userName': 'andy',
      },
      {'kind': 'demo', 'serverId': 'kid', 'serverName': 'Kid server', 'baseUrl': '', 'userId': 'k', 'userName': 'kid'},
    ]);
    final profiles = jsonEncode([
      {
        'id': 'p1',
        'name': 'Andy',
        'color': 0,
        'accountIds': ['demo:home:a'],
      },
      {
        'id': 'p2',
        'name': 'Sam',
        'color': 2,
        'kids': true,
        'accountIds': ['demo:kid:k'],
      },
    ]);
    await boot(
      tester,
      theme: 'glass',
      size: const Size(1440, 900),
      extra: {'accounts.v1': accounts, 'profiles.v1': profiles},
    );
    expect(find.text("Who's watching?"), findsOneWidget);
    await tester.tap(find.text('Sam'));
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Library'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.text('Movies'), findsOneWidget, reason: 'one server, so no server suffix');
    expect(find.text('Paper Planets'), findsWidgets, reason: 'PG title visible');
    expect(find.text('Neon Harbor'), findsNothing, reason: 'R title hidden on a kids profile');

    // Switch to Andy from the avatar.
    await tester.tap(find.byTooltip('Switch profile (Sam)'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Andy'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byTooltip('Switch profile (Andy)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('create a kids profile from Settings and switch to it', (tester) async {
    await boot(tester, theme: 'wave', size: const Size(1440, 900));
    await tester.tap(find.text('Just looking? Try the demo library'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Settings').first);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Add profile'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(TextField).first, 'Sam');
    await tester.tap(find.text('Kids profile'));
    await tester.tap(find.textContaining('server sign-ins'));
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1)); // the edit page animates away
    expect(find.byTooltip('Switch profile (Sam)'), findsOneWidget);
    await tester.tap(find.text('Library'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.text('Paper Planets'), findsWidgets, reason: 'shared the demo sign-in');
    expect(find.text('Neon Harbor'), findsNothing, reason: 'kids profile hides R');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a TV remote (arrow keys + Enter) can reach and open a title', (tester) async {
    await boot(tester, theme: 'wave', size: const Size(1920, 1080));
    await tester.tap(find.text('Just looking? Try the demo library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    // The hero's main button has focus on its own; down moves into the rows.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 300));
    // ignore: avoid_print
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byTooltip('Back'), findsWidgets, reason: 'Enter on a focused card opened its details');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Live TV: channels on now, guide, record a programme', (tester) async {
    await boot(tester, theme: 'cinema', size: const Size(1440, 900));
    await tester.tap(find.text('Just looking? Try the demo library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Live TV').first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Butterflix News'), findsOneWidget);
    expect(find.text('Cinema Classics'), findsOneWidget);

    await tester.tap(find.text('Guide'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    // The second programme on the Nature channel is still to come, so it
    // can be recorded.
    const nature = ['Ocean Worlds', 'The Long Migration', 'Night Hunters', 'Wild Coasts'];
    final cells = find.byWidgetPredicate((w) => w is Text && nature.contains(w.data));
    expect(cells, findsWidgets);
    await tester.tap(cells.evaluate().length > 1 ? cells.at(1) : cells.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Record'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1)); // the sheet closes
    expect(find.textContaining('Recording "'), findsOneWidget, reason: 'confirmation shown');
    await tester.tap(find.text('Recordings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Scheduled'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
