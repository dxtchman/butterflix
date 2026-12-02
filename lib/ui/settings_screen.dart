import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/state.dart';
import '../theme/mediafy_theme.dart';
import '../theme/themes.dart';
import 'common.dart';
import 'sign_in_screen.dart';
import 'theme_picker.dart';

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
              ThemeCard(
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
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.kind == ServerKind.demo
                          ? 'Made-up titles for trying the themes'
                          : '${a.kind.label} · ${a.userName} · ${a.baseUrl}',
                    ),
                    const SizedBox(height: 4),
                    _ServerStatus(accountId: a.id),
                  ],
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

/// Green dot and library count when the server answers, red with the
/// reason when it doesn't.
class _ServerStatus extends ConsumerWidget {
  const _ServerStatus({required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(serverStatusProvider(accountId));
    final (color, text) = status.when(
      loading: () => (Colors.grey, 'Checking…'),
      error: (e, _) => (const Color(0xFFFF6B6B), '$e'),
      data: (n) => (const Color(0xFF4CD964), 'Connected · $n ${n == 1 ? 'library' : 'libraries'}'),
    );
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
        ),
      ],
    );
  }
}
