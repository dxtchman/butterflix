import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:butterflix_core/config.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/device.dart';
import 'core/state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  CoreConfig.browser = kIsWeb;
  CoreConfig.log = debugPrint;
  MediaKit.ensureInitialized();
  await VideoSupport.probe();
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs)],
      // Show network errors straight away with a "Try again" button instead
      // of silently retrying in the background.
      retry: (_, _) => null,
      child: const ButterflixApp(),
    ),
  );
}
