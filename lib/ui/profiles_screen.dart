import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/profiles.dart';
import '../theme/butterflix_theme.dart';
import 'common.dart';
import 'sign_in_screen.dart';

/// Round gradient avatar with the profile's initial.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.profile, this.size = 40});

  final Profile profile;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (a, b) = kProfileColors[profile.color % kProfileColors.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        gradient: LinearGradient(colors: [Color(a), Color(b)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Text(
            profile.initial,
            style: TextStyle(color: Colors.white, fontSize: size * 0.45, fontWeight: FontWeight.w800),
          ),
          if (profile.kids)
            Positioned(
              right: size * 0.06,
              bottom: size * 0.04,
              child: Icon(Icons.child_care_rounded, color: Colors.white, size: size * 0.26),
            ),
        ],
      ),
    );
  }
}

/// "Who's watching?" at launch when there is more than one profile.
class ProfilePickerScreen extends ConsumerWidget {
  const ProfilePickerScreen({super.key, this.pushed = false});

  /// Opened from Settings (pop after choosing) rather than at launch.
  final bool pushed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(profilesProvider);
    final active = ref.watch(activeProfileProvider);
    final list = profiles.isEmpty ? [active] : profiles;
    final look = context.look;
    final size = context.isWide ? 128.0 : 96.0;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LookBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const ButterflixWordmark(size: 32),
                  const SizedBox(height: 32),
                  Text("Who's watching?", style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 32),
                  Wrap(
                    spacing: 28,
                    runSpacing: 28,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final p in list)
                        _PickTile(
                          label: p.name,
                          avatar: ProfileAvatar(profile: p, size: size),
                          selected: pushed && p.id == active.id,
                          onTap: () {
                            ref.read(profileChosenProvider.notifier).choose(p.id);
                            if (pushed) Navigator.of(context).maybePop();
                          },
                        ),
                      _PickTile(
                        label: 'Add profile',
                        avatar: Container(
                          width: size,
                          height: size,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(size * 0.28),
                            border: Border.all(color: look.textDim.withValues(alpha: 0.6), width: 2),
                          ),
                          child: Icon(Icons.add_rounded, size: size * 0.45, color: look.textDim),
                        ),
                        onTap: () =>
                            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EditProfileScreen())),
                      ),
                    ],
                  ),
                  if (pushed) ...[
                    const SizedBox(height: 32),
                    TextButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('Cancel')),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PickTile extends StatelessWidget {
  const _PickTile({required this.label, required this.avatar, required this.onTap, this.selected = false});

  final String label;
  final Widget avatar;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return Pressable(
      onTap: onTap,
      radius: 24,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          children: [
            avatar,
            const SizedBox(height: 10),
            Text(
              label,
              style: TextStyle(
                color: selected ? look.text : look.textDim,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                fontSize: 16,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// New profile (no [profile]) or editing one.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key, this.profile});

  final Profile? profile;

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  late final _name = TextEditingController(text: widget.profile?.name ?? '');
  late int _color = widget.profile?.color ?? (ref.read(profilesProvider).length + 1) % kProfileColors.length;
  late bool _kids = widget.profile?.kids ?? false;
  late bool _private = widget.profile?.private ?? false;
  bool _share = false;

  bool get _isNew => widget.profile == null;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final notifier = ref.read(profilesProvider.notifier);
    if (_isNew) {
      final p = notifier.create(name: _name.text, color: _color, kids: _kids, shareAccounts: _share);
      if (_private) notifier.update(p.copyWith(private: true));
      ref.read(profileChosenProvider.notifier).choose(p.id);
      final nav = Navigator.of(context);
      nav.popUntil((r) => r.isFirst);
      // A new person signs in to their own servers, unless they share.
      if (!_share) nav.push(MaterialPageRoute(builder: (_) => const SignInScreen()));
    } else {
      notifier.update(
        widget.profile!.copyWith(
          name: _name.text.trim().isEmpty ? widget.profile!.name : _name.text.trim(),
          color: _color,
          kids: _kids,
          private: _private,
        ),
      );
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final preview = Profile(id: 'preview', name: _name.text.isEmpty ? '?' : _name.text, color: _color, kids: _kids);
    final canDelete = !_isNew && ref.watch(profilesProvider).length > 1;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LookBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Back',
                          icon: const Icon(Icons.arrow_back_rounded),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _isNew ? 'Add profile' : 'Edit profile',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Center(child: ProfileAvatar(profile: preview, size: 112)),
                    const SizedBox(height: 20),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 10,
                      children: [
                        for (var i = 0; i < kProfileColors.length; i++)
                          GestureDetector(
                            onTap: () => setState(() => _color = i),
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  colors: [Color(kProfileColors[i].$1), Color(kProfileColors[i].$2)],
                                ),
                                border: Border.all(color: i == _color ? Colors.white : Colors.transparent, width: 2.5),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    TextField(
                      controller: _name,
                      autofocus: _isNew,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Name'),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Kids profile'),
                      subtitle: const Text('Only G, PG, TV-Y, TV-G and TV-PG titles'),
                      value: _kids,
                      onChanged: (v) => setState(() => _kids = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Private watching'),
                      subtitle: const Text("Don't record progress or watched status on the servers"),
                      value: _private,
                      onChanged: (v) => setState(() => _private = v),
                    ),
                    if (_isNew)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('Use ${ref.watch(activeProfileProvider).name}\'s server sign-ins'),
                        subtitle: const Text(
                          'Off: sign in with this person\'s own accounts, so history and recommendations are theirs',
                        ),
                        value: _share,
                        onChanged: (v) => setState(() => _share = v),
                      ),
                    const SizedBox(height: 20),
                    Center(
                      child: PlayButton(label: _isNew ? 'Create' : 'Save', icon: Icons.check_rounded, onPressed: _save),
                    ),
                    if (canDelete) ...[
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (d) => AlertDialog(
                              title: Text('Delete ${widget.profile!.name}?'),
                              content: const Text(
                                'Removes the profile from this device. Server accounts and their history stay.',
                              ),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                                FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
                              ],
                            ),
                          );
                          if (ok == true) {
                            ref.read(profilesProvider.notifier).remove(widget.profile!);
                            if (context.mounted) Navigator.of(context).maybePop();
                          }
                        },
                        child: Text('Delete profile', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      'Each profile keeps its own theme, recommendations and "Love it" / "Not for me" choices.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: look.textDim, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
