import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/models.dart';
import '../core/hub_client.dart';
import '../core/playback_prefs.dart';
import '../core/profiles.dart';
import '../core/state.dart';
import '../theme/butterflix_theme.dart';
import '../theme/themes.dart';
import 'common.dart';
import 'sign_in_screen.dart';
import 'downloads_screen.dart';
import 'profiles_screen.dart';
import 'remote_screen.dart';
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
                          'Butterflix signs out of this server on this device. Nothing on the server changes.',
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
        if (!kIsWeb) ...[
          Row(
            children: [
              const Expanded(child: _Section('Downloads')),
              TextButton.icon(
                icon: const Icon(Icons.download_for_offline_rounded),
                label: const Text('Open downloads'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DownloadsScreen())),
              ),
            ],
          ),
          const DownloadSettings(),
          const SizedBox(height: 36),
        ],
        const _Section('Butterflix Hub'),
        const _HubSection(),
        const SizedBox(height: 36),
        const _Section('About'),
        Text(
          'Butterflix ${ref.watch(clientInfoProvider).version} · ${ref.watch(clientInfoProvider).platform}',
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

/// Pair with the PC companion, share profiles, set up new devices.
class _HubSection extends ConsumerStatefulWidget {
  const _HubSection();

  @override
  ConsumerState<_HubSection> createState() => _HubSectionState();
}

class _HubSectionState extends ConsumerState<_HubSection> {
  final _address = TextEditingController(text: 'http://127.0.0.1:8790');
  final _code = TextEditingController();
  bool _busy = false;
  String? _message;
  bool _error = false;

  @override
  void dispose() {
    _address.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String> Function() task) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final msg = await task();
      if (mounted) {
        setState(() {
          _message = msg;
          _error = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _message = '$e';
          _error = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final link = ref.watch(hubLinkProvider);
    final notifier = ref.read(hubLinkProvider.notifier);
    final hub = link.value;
    final status = _message == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _message!,
              style: TextStyle(color: _error ? Theme.of(context).colorScheme.error : look.textDim),
            ),
          );
    return Frosted(
      radius: look.cardRadius < 8 ? 6 : 16,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: hub == null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'The Hub runs on your PC: it keeps watched status the same on all your servers, sets up new '
                    'devices with everyone\'s profiles, and runs Watch Together. In its admin panel open Devices → '
                    'Show a pairing code.',
                    style: TextStyle(color: look.textDim),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 280,
                        child: TextField(
                          controller: _address,
                          decoration: const InputDecoration(labelText: 'Hub address'),
                        ),
                      ),
                      SizedBox(
                        width: 150,
                        child: TextField(
                          controller: _code,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          decoration: const InputDecoration(labelText: 'Pairing code', counterText: ''),
                        ),
                      ),
                      FilledButton(
                        onPressed: _busy
                            ? null
                            : () => _run(() async {
                                await notifier.pair(_address.text, _code.text);
                                _code.clear();
                                return 'Paired. Share your profiles so the Hub can sync your servers.';
                              }),
                        child: Text(_busy ? 'Pairing…' : 'Connect'),
                      ),
                    ],
                  ),
                  status,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.hub_rounded),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(hub.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                            Text(hub.url, style: TextStyle(color: look.textDim, fontSize: 12.5)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        icon: const Icon(Icons.cloud_upload_outlined),
                        label: const Text('Share profiles and sign-ins'),
                        onPressed: _busy
                            ? null
                            : () => _run(() async {
                                final (people, accounts) = await notifier.share();
                                return 'Shared $people profile(s) and $accounts sign-in(s). The Hub now keeps them in step.';
                              }),
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.cloud_download_outlined),
                        label: const Text('Get profiles from the Hub'),
                        onPressed: _busy
                            ? null
                            : () => _run(() async {
                                final (people, accounts) = await notifier.download();
                                return 'Added $people profile(s) and $accounts sign-in(s) to this device.';
                              }),
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.settings_remote_rounded),
                        label: const Text('Remote'),
                        onPressed: () =>
                            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RemoteScreen())),
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.open_in_new_rounded),
                        label: const Text('Admin panel'),
                        onPressed: () => launchUrl(Uri.parse(hub.url), mode: LaunchMode.externalApplication),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => _run(() async {
                                await notifier.disconnect();
                                return 'Disconnected from the Hub.';
                              }),
                        child: const Text('Disconnect'),
                      ),
                    ],
                  ),
                  status,
                ],
              ),
      ),
    );
  }
}
