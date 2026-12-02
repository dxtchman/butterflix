import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/playback_prefs.dart';
import '../core/profiles.dart';
import '../core/state.dart';
import '../theme/mediafy_theme.dart';
import '../theme/themes.dart';
import 'common.dart';
import 'sign_in_screen.dart';
import 'profiles_screen.dart';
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
        const _Section('Profiles'),
        const _ProfilesSection(),
        const SizedBox(height: 36),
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
        const _Section('Playback'),
        const _PlaybackSettings(),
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

class _PlaybackSettings extends ConsumerWidget {
  const _PlaybackSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    final prefs = ref.watch(playbackPrefsProvider);
    final notifier = ref.read(playbackPrefsProvider.notifier);
    Widget skipRow(SegmentKind kind, String label) => _SettingRow(
      label: label,
      child: SegmentedButton<SkipMode>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: SkipMode.off, label: Text('Off')),
          ButtonSegment(value: SkipMode.button, label: Text('Button')),
          ButtonSegment(value: SkipMode.auto, label: Text('Auto')),
        ],
        selected: {prefs.skipFor(kind)},
        onSelectionChanged: (s) => notifier.update((p) => p.copyWith(skip: {...p.skip, kind: s.first})),
      ),
    );
    DropdownButton<String> language(String value, ValueChanged<String> onChanged, {bool allowDefault = true}) =>
        DropdownButton<String>(
          value: kLanguages.containsKey(value) ? value : '',
          underline: const SizedBox.shrink(),
          items: [
            for (final e in kLanguages.entries)
              if (allowDefault || e.key.isNotEmpty) DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) => v == null ? null : onChanged(v),
        );
    return Frosted(
      radius: look.cardRadius < 8 ? 6 : 16,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            skipRow(SegmentKind.intro, 'Intros'),
            skipRow(SegmentKind.recap, 'Recaps'),
            skipRow(SegmentKind.credits, 'Credits'),
            skipRow(SegmentKind.preview, 'Previews'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Play the next episode automatically'),
              subtitle: const Text('Counts down from 10 at the credits; asks "Still watching?" after three'),
              value: prefs.autoplayNext,
              onChanged: (v) => notifier.update((p) => p.copyWith(autoplayNext: v)),
            ),
            _SettingRow(
              label: 'Audio language',
              child: language(prefs.audioLanguage, (v) => notifier.update((p) => p.copyWith(audioLanguage: v))),
            ),
            _SettingRow(
              label: 'Subtitles',
              child: DropdownButton<SubtitleMode>(
                value: prefs.subtitleMode,
                underline: const SizedBox.shrink(),
                items: [for (final m in SubtitleMode.values) DropdownMenuItem(value: m, child: Text(m.label))],
                onChanged: (v) => v == null ? null : notifier.update((p) => p.copyWith(subtitleMode: v)),
              ),
            ),
            if (prefs.subtitleMode != SubtitleMode.off)
              _SettingRow(
                label: 'Subtitle language',
                child: language(
                  prefs.subtitleLanguage,
                  (v) => notifier.update((p) => p.copyWith(subtitleLanguage: v)),
                  allowDefault: false,
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Night mode by default'),
              subtitle: const Text('Evens out loud action and quiet dialogue (toggle it in the player too)'),
              value: prefs.nightMode,
              onChanged: (v) => notifier.update((p) => p.copyWith(nightMode: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Save data on mobile networks'),
              subtitle: const Text('Prefer smaller versions of a title when not on Wi-Fi'),
              value: prefs.dataSaver,
              onChanged: (v) => notifier.update((p) => p.copyWith(dataSaver: v)),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Text(
                'Audio and subtitle tracks you pick in the player are remembered per show.',
                style: TextStyle(color: look.textDim, fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 6,
      children: [
        SizedBox(
          width: 160,
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        child,
      ],
    ),
  );
}

class _ProfilesSection extends ConsumerWidget {
  const _ProfilesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    final active = ref.watch(activeProfileProvider);
    final saved = ref.watch(profilesProvider);
    final list = saved.isEmpty ? [active] : saved;
    return Wrap(
      spacing: 16,
      runSpacing: 16,
      children: [
        for (final p in list)
          Pressable(
            radius: look.cardRadius < 8 ? 6 : 16,
            onTap: () => p.id == active.id
                ? Navigator.of(context).push(MaterialPageRoute(builder: (_) => EditProfileScreen(profile: p)))
                : ref.read(profileChosenProvider.notifier).choose(p.id),
            child: Frosted(
              radius: look.cardRadius < 8 ? 6 : 16,
              child: Container(
                width: 230,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(look.cardRadius < 8 ? 6 : 16),
                  border: p.id == active.id
                      ? Border.all(color: look.accentGradient?.colors.first ?? look.accent, width: 2)
                      : null,
                ),
                child: Row(
                  children: [
                    ProfileAvatar(profile: p, size: 44),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                          Text(
                            p.id == active.id
                                ? 'Watching now · tap to edit'
                                : [if (p.kids) 'Kids', if (p.private) 'Private', 'Tap to switch'].join(' · '),
                            style: TextStyle(color: look.textDim, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.person_add_alt_1_rounded),
          label: const Text('Add profile'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EditProfileScreen())),
        ),
      ],
    );
  }
}
