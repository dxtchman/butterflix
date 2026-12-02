import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/state.dart';
import '../theme/mediafy_theme.dart';
import '../theme/themes.dart';
import 'common.dart';
import 'sign_in_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    final top = MediaQuery.paddingOf(context).top;
    final side = context.isWide ? 48.0 : 16.0;
    final accounts = ref.watch(accountsProvider).value ?? const <ServerAccount>[];
    final chosen = ref.watch(themeChoiceProvider);

    return ListView(
      padding: EdgeInsets.fromLTRB(side, top + 20, side, 48),
      children: [
        Text('Settings', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 28),
        const _Section('Theme'),
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            for (final l in allLooks)
              _ThemeCard(
                look: l,
                selected: l.id == chosen,
                onTap: () => ref.read(themeChoiceProvider.notifier).set(l.id),
              ),
          ],
        ),
        const SizedBox(height: 36),
        const _Section('Servers'),
        for (final a in accounts)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Frosted(
              radius: look.cardRadius < 8 ? 6 : 16,
              child: ListTile(
                leading: Icon(switch (a.kind) {
                  ServerKind.plex => Icons.play_circle_fill_rounded,
                  ServerKind.demo => Icons.auto_awesome_rounded,
                  _ => Icons.dns_rounded,
                }),
                title: Text(a.serverName),
                subtitle: Text(
                  a.kind == ServerKind.demo
                      ? 'Made-up titles for trying the themes'
                      : '${a.kind.label} · ${a.userName} · ${a.baseUrl}',
                ),
                trailing: IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.logout_rounded),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: Text('Remove ${a.serverName}?'),
                        content: const Text(
                          'Mediafy signs out of this server on this device. Nothing on the server changes.',
                        ),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
                        ],
                      ),
                    );
                    if (ok == true) await ref.read(accountsProvider.notifier).remove(a);
                  },
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add a server'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SignInScreen())),
          ),
        ),
        const SizedBox(height: 36),
        const _Section('About'),
        Text(
          'Mediafy ${ref.watch(clientInfoProvider).version} · ${ref.watch(clientInfoProvider).platform}',
          style: TextStyle(color: look.textDim),
        ),
        const SizedBox(height: 4),
        Text('Playback by libmpv through media_kit.', style: TextStyle(color: look.textDim)),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Text(title, style: Theme.of(context).textTheme.titleLarge),
  );
}

/// A miniature of each theme, drawn in its own colours.
class _ThemeCard extends StatelessWidget {
  const _ThemeCard({required this.look, required this.selected, required this.onTap});

  final MediafyLook look;
  final bool selected;
  final VoidCallback onTap;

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
        width: 250,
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
                height: 140,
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
