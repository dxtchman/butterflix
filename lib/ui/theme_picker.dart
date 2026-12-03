import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/state.dart';
import '../theme/butterflix_theme.dart';
import '../theme/themes.dart';
import 'common.dart';
import 'sign_in_screen.dart';

/// First launch, before any server: pick a look. Tapping a card re-themes
/// the whole app straight away, so the choice is made by seeing it.
class ThemePickerScreen extends ConsumerWidget {
  const ThemePickerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    final chosen = ref.watch(themeChoiceProvider);
    final width = MediaQuery.sizeOf(context).width;
    final cardWidth = context.isWide ? 300.0 : (width - 48).clamp(220.0, 360.0);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LookBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 40, 24, 40),
              child: Column(
                children: [
                  const ButterflixWordmark(size: 40),
                  const SizedBox(height: 28),
                  Text('Pick your look', style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Text(
                    'Each one changes the whole app: layout, navigation and motion. You can switch any time in Settings.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: look.textDim, fontSize: 15),
                  ),
                  const SizedBox(height: 32),
                  Wrap(
                    spacing: 20,
                    runSpacing: 20,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final l in allLooks)
                        ThemeCard(
                          look: l,
                          width: cardWidth,
                          selected: l.id == chosen,
                          onTap: () => ref.read(themeChoiceProvider.notifier).set(l.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: 36),
                  PlayButton(
                    label: 'Continue with ${lookById(chosen).name}',
                    icon: Icons.arrow_forward_rounded,
                    onPressed: () => ref.read(onboardedProvider.notifier).set(true),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A miniature of each theme, drawn in its own colours.
class ThemeCard extends StatelessWidget {
  const ThemeCard({super.key, required this.look, required this.selected, required this.onTap, this.width = 250});

  final ButterflixLook look;
  final bool selected;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    final current = context.look;
    final r = BorderRadius.circular(current.cardRadius < 8 ? 6 : 18);
    final tileR = BorderRadius.circular(look.cardRadius / 2);
    Widget tile(double w, double h, int i) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        borderRadius: tileR,
        gradient: LinearGradient(colors: ArtPlaceholder.palettes[i % ArtPlaceholder.palettes.length]),
      ),
    );
    final accentBar = Container(
      width: 56,
      height: 14,
      decoration: BoxDecoration(
        color: look.accentGradient == null ? look.playColor : null,
        gradient: look.accentGradient,
        borderRadius: BorderRadius.circular(look.cardRadius < 8 ? 2 : 7),
      ),
    );
    return Pressable(
      onTap: onTap,
      radius: current.cardRadius < 8 ? 6 : 18,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: width,
        decoration: BoxDecoration(
          borderRadius: r,
          border: Border.all(
            color: selected ? (current.accentGradient?.colors.first ?? current.accent) : Colors.white12,
            width: selected ? 2.5 : 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: r,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: width * 0.56,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: look.background, gradient: look.backgroundGradient),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: look.hero == HeroStyle.fullBleed
                              ? null
                              : BorderRadius.circular(look.cardRadius),
                          gradient: LinearGradient(colors: ArtPlaceholder.palettes[look.id.length % 10]),
                        ),
                        alignment: Alignment.bottomLeft,
                        padding: const EdgeInsets.all(8),
                        child: accentBar,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (var i = 0; i < 4; i++) ...[
                          look.landscapeRows ? tile(48, 27, i + 2) : tile(30, 40, i + 2),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                color: current.surface,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(look.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                        const Spacer(),
                        if (selected)
                          Icon(
                            Icons.check_circle_rounded,
                            size: 20,
                            color: current.accentGradient?.colors.first ?? current.accent,
                          ),
                      ],
                    ),
                    SizedBox(
                      height: 34,
                      child: Text(
                        look.tagline,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: current.textDim, fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
