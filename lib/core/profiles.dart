import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'media_server.dart';
import 'models.dart';
import 'state.dart';

/// One person using Butterflix on this device. Each profile signs in to its
/// own server accounts, so history, resume points and For You are theirs.
class Profile {
  const Profile({
    required this.id,
    required this.name,
    this.color = 0,
    this.accountIds,
    this.theme,
    this.kids = false,
    this.private = false,
  });

  final String id;
  final String name;

  /// Index into [kProfileColors].
  final int color;

  /// Server accounts this person uses. Null means "every account on this
  /// device" (the single-profile default before anyone adds a second one).
  final List<String>? accountIds;

  /// Their theme, if they picked one.
  final String? theme;

  /// Only family ratings (G, PG, TV-Y, TV-G, TV-PG…).
  final bool kids;

  /// Don't record anything: no progress or watched reports to servers.
  final bool private;

  String get initial => name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();

  bool uses(String accountId) => accountIds == null || accountIds!.contains(accountId);

  Profile copyWith({
    String? name,
    int? color,
    List<String>? accountIds,
    bool clearAccounts = false,
    String? theme,
    bool? kids,
    bool? private,
  }) => Profile(
    id: id,
    name: name ?? this.name,
    color: color ?? this.color,
    accountIds: clearAccounts ? null : (accountIds ?? this.accountIds),
    theme: theme ?? this.theme,
    kids: kids ?? this.kids,
    private: private ?? this.private,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'accountIds': accountIds,
    'theme': theme,
    'kids': kids,
    'private': private,
  };

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
    id: j['id'] as String,
    name: j['name'] as String? ?? 'Profile',
    color: j['color'] as int? ?? 0,
    accountIds: (j['accountIds'] as List?)?.cast<String>(),
    theme: j['theme'] as String?,
    kids: j['kids'] as bool? ?? false,
    private: j['private'] as bool? ?? false,
  );
}

/// Avatar colours (pairs for a gradient).
const kProfileColors = [
  (0xFFB66CF0, 0xFF00A4DC),
  (0xFFE23B3B, 0xFFFF8A3D),
  (0xFF2BB673, 0xFF1D8CF8),
  (0xFFF7B733, 0xFFFC4A1A),
  (0xFF8E2DE2, 0xFFFF6FD8),
  (0xFF11998E, 0xFF38EF7D),
];

class Profiles extends Notifier<List<Profile>> {
  static const _key = 'profiles.v1';

  @override
  List<Profile> build() {
    final raw = ref.watch(prefsProvider).getString(_key);
    if (raw == null) return const [];
    try {
      return [for (final j in (jsonDecode(raw) as List).cast<Map<String, dynamic>>()) Profile.fromJson(j)];
    } catch (_) {
      return const [];
    }
  }

  /// The active profile, worked out here rather than through
  /// activeProfileProvider (which depends on this provider).
  Profile _current() {
    final id = ref.read(activeProfileIdProvider);
    if (state.isNotEmpty) return state.firstWhere((p) => p.id == id, orElse: () => state.first);
    final accounts = ref.read(accountsProvider).value ?? const <ServerAccount>[];
    final user = accounts.where((a) => a.kind != ServerKind.demo).map((a) => a.userName).firstOrNull;
    final name = user == null || user.isEmpty ? 'You' : '${user[0].toUpperCase()}${user.substring(1)}';
    return Profile(id: 'default', name: name);
  }

  void _save(List<Profile> list) {
    state = list;
    ref.read(prefsProvider).setString(_key, jsonEncode([for (final p in list) p.toJson()]));
  }

  /// Adds a person. The current default profile first gets an explicit
  /// account list, so the newcomer doesn't inherit everyone's sign-ins.
  Profile create({required String name, int color = 0, bool kids = false, bool shareAccounts = false}) {
    final accounts = ref.read(accountsProvider).value ?? const <ServerAccount>[];
    final current = _current();
    final existing = state.isEmpty ? [current] : [...state];
    final fixed = [
      for (final p in existing) p.accountIds == null ? p.copyWith(accountIds: [for (final a in accounts) a.id]) : p,
    ];
    final mine = fixed.firstWhere((p) => p.id == current.id, orElse: () => fixed.first);
    final profile = Profile(
      id: ClientInfo.newId(),
      name: name.trim().isEmpty ? 'Profile' : name.trim(),
      color: color,
      kids: kids,
      accountIds: shareAccounts ? [...?mine.accountIds] : const [],
    );
    _save([...fixed, profile]);
    return profile;
  }

  /// A profile that came from the Hub (same id on every device).
  void importProfile(Profile profile) {
    final list = [...state];
    _save([...list.where((p) => p.id != profile.id), profile]);
  }

  void update(Profile profile) {
    final list = state.isEmpty ? [profile] : [for (final p in state) p.id == profile.id ? profile : p];
    _save(list);
  }

  void remove(Profile profile) {
    final list = state.where((p) => p.id != profile.id).toList();
    _save(list);
    if (ref.read(activeProfileIdProvider) == profile.id && list.isNotEmpty) {
      ref.read(activeProfileIdProvider.notifier).set(list.first.id);
    }
  }

  /// A newly signed-in account belongs to whoever is active.
  void attachAccount(String accountId) {
    // The single default profile already sees every account.
    if (state.isEmpty) return;
    final active = _current();
    if (active.accountIds == null || active.accountIds!.contains(accountId)) return;
    update(active.copyWith(accountIds: [...active.accountIds!, accountId]));
  }

  void detachAccount(String accountId) {
    if (state.isEmpty) return;
    _save([
      for (final p in state)
        p.accountIds == null ? p : p.copyWith(accountIds: p.accountIds!.where((id) => id != accountId).toList()),
    ]);
  }
}

final profilesProvider = NotifierProvider<Profiles, List<Profile>>(Profiles.new);

class ActiveProfileId extends Notifier<String?> {
  @override
  String? build() => ref.watch(prefsProvider).getString('profile.active');

  void set(String id) {
    state = id;
    ref.read(prefsProvider).setString('profile.active', id);
  }
}

final activeProfileIdProvider = NotifierProvider<ActiveProfileId, String?>(ActiveProfileId.new);

/// Who's watching. With no saved profiles yet, a default one that sees
/// every account on the device, named after the first signed-in user.
final activeProfileProvider = Provider<Profile>((ref) {
  final list = ref.watch(profilesProvider);
  final id = ref.watch(activeProfileIdProvider);
  if (list.isNotEmpty) return list.firstWhere((p) => p.id == id, orElse: () => list.first);
  final accounts = ref.watch(accountsProvider).value ?? const <ServerAccount>[];
  final user = accounts.where((a) => a.kind != ServerKind.demo).map((a) => a.userName).firstOrNull;
  final name = user == null || user.isEmpty ? 'You' : '${user[0].toUpperCase()}${user.substring(1)}';
  return Profile(id: 'default', name: name);
});

/// Set once someone picks a profile this launch ("Who's watching?").
class ProfileChosen extends Notifier<bool> {
  @override
  bool build() => false;

  void choose(String id) {
    ref.read(activeProfileIdProvider.notifier).set(id);
    state = true;
  }
}

final profileChosenProvider = NotifierProvider<ProfileChosen, bool>(ProfileChosen.new);

// ------------------------------------------------------------------ kids

const _familyRatings = {
  'G',
  'PG',
  'TV-Y',
  'TV-Y7',
  'TV-Y7-FV',
  'TV-G',
  'TV-PG',
  'U',
  'UC',
  'PG-8',
  'AL',
  'TP',
  '0',
  '6',
  '7',
  'FSK-0',
  'FSK-6',
  'FSK 0',
  'FSK 6',
  'APPROVED',
};

/// What the active profile may see. Kids profiles hide anything rated
/// above PG / TV-PG; unrated movies and shows are hidden too, to be safe.
/// Episodes usually carry no rating of their own, so they stay visible.
class ContentFilter {
  const ContentFilter({this.kids = false});

  final bool kids;

  bool allows(MediaItem m) {
    if (!kids) return true;
    final r = m.officialRating?.trim().toUpperCase();
    if (r == null || r.isEmpty) return m.type == MediaType.episode || m.type == MediaType.season;
    return _familyRatings.contains(r) || _familyRatings.contains(r.replaceFirst(RegExp(r'^[A-Z]{2}-'), ''));
  }

  List<MediaItem> apply(Iterable<MediaItem> items) => kids ? items.where(allows).toList() : items.toList();
}

final contentFilterProvider = Provider<ContentFilter>(
  (ref) => ContentFilter(kids: ref.watch(activeProfileProvider).kids),
);

// --------------------------------------------------------------- feedback

/// "Love it" and "Not for me", per profile. Hidden titles never show in
/// For You; loved titles' genres count extra in the taste profile.
class TasteFeedback {
  const TasteFeedback({this.hidden = const {}, this.loved = const {}, this.lovedGenres = const {}});

  final Set<String> hidden;
  final Set<String> loved;
  final Map<String, int> lovedGenres;
}

class TasteFeedbackNotifier extends Notifier<TasteFeedback> {
  String get _key => 'taste.${ref.read(activeProfileProvider).id}';

  @override
  TasteFeedback build() {
    final id = ref.watch(activeProfileProvider).id;
    final raw = ref.watch(prefsProvider).getString('taste.$id');
    if (raw == null) return const TasteFeedback();
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return TasteFeedback(
      hidden: {...(j['hidden'] as List? ?? const []).cast<String>()},
      loved: {...(j['loved'] as List? ?? const []).cast<String>()},
      lovedGenres: {...(j['lovedGenres'] as Map? ?? const {}).cast<String, int>()},
    );
  }

  void _save(TasteFeedback f) {
    state = f;
    ref
        .read(prefsProvider)
        .setString(
          _key,
          jsonEncode({
            'hidden': [...f.hidden],
            'loved': [...f.loved],
            'lovedGenres': f.lovedGenres,
          }),
        );
  }

  void toggleHidden(MediaItem m) {
    final hidden = {...state.hidden};
    hidden.contains(m.matchKey) ? hidden.remove(m.matchKey) : hidden.add(m.matchKey);
    _save(TasteFeedback(hidden: hidden, loved: state.loved, lovedGenres: state.lovedGenres));
  }

  void toggleLoved(MediaItem m) {
    final loved = {...state.loved};
    final genres = {...state.lovedGenres};
    final adding = loved.add(m.matchKey);
    if (!adding) loved.remove(m.matchKey);
    for (final g in m.genres) {
      final n = (genres[g] ?? 0) + (adding ? 1 : -1);
      n <= 0 ? genres.remove(g) : genres[g] = n;
    }
    _save(TasteFeedback(hidden: state.hidden, loved: loved, lovedGenres: genres));
  }
}

final tasteFeedbackProvider = NotifierProvider<TasteFeedbackNotifier, TasteFeedback>(TasteFeedbackNotifier.new);
