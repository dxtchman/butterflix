import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/state.dart';
import 'theme/themes.dart';
import 'ui/shell.dart';

class ButterflixApp extends ConsumerWidget {
  const ButterflixApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = lookById(ref.watch(themeChoiceProvider));
    return MaterialApp(
      title: 'Butterflix',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(look),
      themeAnimationDuration: const Duration(milliseconds: 350),
      scrollBehavior: const _DragEverywhere(),
      home: const AppShell(),
    );
  }
}

/// Lets mouse and trackpad users drag shelves sideways, not just touch.
class _DragEverywhere extends MaterialScrollBehavior {
  const _DragEverywhere();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}
