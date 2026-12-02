import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models.dart';
import 'state.dart';

/// What to do when the player reaches an intro, recap, credits…
enum SkipMode {
  off('Nothing'),
  button('Show a button'),
  auto('Skip automatically');

  const SkipMode(this.label);
  final String label;
}

enum SubtitleMode {
  off('Off'),
  forced('Only forced (signs, foreign dialogue)'),
  always('Always on');

  const SubtitleMode(this.label);
  final String label;
}

/// Playback settings for this device.
class PlaybackPrefs {
  const PlaybackPrefs({
    this.skip = const {
      SegmentKind.intro: SkipMode.button,
      SegmentKind.recap: SkipMode.button,
      SegmentKind.credits: SkipMode.button,
      SegmentKind.preview: SkipMode.button,
      SegmentKind.commercial: SkipMode.auto,
    },
    this.autoplayNext = true,
    this.audioLanguage = '',
    this.subtitleMode = SubtitleMode.forced,
    this.subtitleLanguage = 'eng',
    this.nightMode = false,
    this.dataSaver = true,
  });

  final Map<SegmentKind, SkipMode> skip;

  /// Count down and start the next episode at the credits.
  final bool autoplayNext;

  /// ISO 639-2 code ("eng", "jpn"…); empty keeps the file's default track.
  final String audioLanguage;
  final SubtitleMode subtitleMode;
  final String subtitleLanguage;

  /// Evens out loud and quiet parts (dynamic range compression).
  final bool nightMode;

  /// On mobile data, prefer smaller versions of a title.
  final bool dataSaver;

  SkipMode skipFor(SegmentKind k) => skip[k] ?? SkipMode.button;

  PlaybackPrefs copyWith({
    Map<SegmentKind, SkipMode>? skip,
    bool? autoplayNext,
    String? audioLanguage,
    SubtitleMode? subtitleMode,
    String? subtitleLanguage,
    bool? nightMode,
    bool? dataSaver,
  }) => PlaybackPrefs(
    skip: skip ?? this.skip,
    autoplayNext: autoplayNext ?? this.autoplayNext,
    audioLanguage: audioLanguage ?? this.audioLanguage,
    subtitleMode: subtitleMode ?? this.subtitleMode,
    subtitleLanguage: subtitleLanguage ?? this.subtitleLanguage,
    nightMode: nightMode ?? this.nightMode,
    dataSaver: dataSaver ?? this.dataSaver,
  );

  Map<String, Object> toJson() => {
    'skip': {for (final e in skip.entries) e.key.name: e.value.name},
    'autoplayNext': autoplayNext,
    'audioLanguage': audioLanguage,
    'subtitleMode': subtitleMode.name,
    'subtitleLanguage': subtitleLanguage,
    'nightMode': nightMode,
    'dataSaver': dataSaver,
  };

  factory PlaybackPrefs.fromJson(Map<String, dynamic> j) {
    const d = PlaybackPrefs();
    final skip = {...d.skip};
    (j['skip'] as Map?)?.forEach((k, v) {
      final kind = SegmentKind.values.where((s) => s.name == k).firstOrNull;
      final mode = SkipMode.values.where((m) => m.name == v).firstOrNull;
      if (kind != null && mode != null) skip[kind] = mode;
    });
    return PlaybackPrefs(
      skip: skip,
      autoplayNext: j['autoplayNext'] as bool? ?? d.autoplayNext,
      audioLanguage: j['audioLanguage'] as String? ?? d.audioLanguage,
      subtitleMode: SubtitleMode.values.where((m) => m.name == j['subtitleMode']).firstOrNull ?? d.subtitleMode,
      subtitleLanguage: j['subtitleLanguage'] as String? ?? d.subtitleLanguage,
      nightMode: j['nightMode'] as bool? ?? d.nightMode,
      dataSaver: j['dataSaver'] as bool? ?? d.dataSaver,
    );
  }
}

class PlaybackPrefsNotifier extends Notifier<PlaybackPrefs> {
  static const _key = 'playback.v1';

  @override
  PlaybackPrefs build() {
    final raw = ref.watch(prefsProvider).getString(_key);
    if (raw == null) return const PlaybackPrefs();
    try {
      return PlaybackPrefs.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const PlaybackPrefs();
    }
  }

  void update(PlaybackPrefs Function(PlaybackPrefs) change) {
    state = change(state);
    ref.read(prefsProvider).setString(_key, jsonEncode(state.toJson()));
  }
}

final playbackPrefsProvider = NotifierProvider<PlaybackPrefsNotifier, PlaybackPrefs>(PlaybackPrefsNotifier.new);

/// Audio and subtitle choices remembered per show, so switching to the
/// Japanese track with English subtitles once sticks for the whole series.
class TrackMemory {
  TrackMemory(this._ref);

  final Ref _ref;

  static String _key(MediaItem item) {
    final show = (item.type == MediaType.episode ? item.seriesTitle : null) ?? item.title;
    return 'tracks.${show.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')}';
  }

  ({String? audio, String? subtitle})? recall(MediaItem item) {
    final raw = _ref.read(prefsProvider).getString(_key(item));
    if (raw == null) return null;
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return (audio: j['audio'] as String?, subtitle: j['subtitle'] as String?);
  }

  void remember(MediaItem item, {String? audio, String? subtitle}) {
    final old = recall(item);
    _ref
        .read(prefsProvider)
        .setString(_key(item), jsonEncode({'audio': audio ?? old?.audio, 'subtitle': subtitle ?? old?.subtitle}));
  }
}

final trackMemoryProvider = Provider<TrackMemory>(TrackMemory.new);

/// Languages offered in Settings: ISO 639-2 code → name.
const kLanguages = {
  '': 'File default',
  'eng': 'English',
  'spa': 'Spanish',
  'fre': 'French',
  'ger': 'German',
  'ita': 'Italian',
  'por': 'Portuguese',
  'dut': 'Dutch',
  'swe': 'Swedish',
  'nor': 'Norwegian',
  'dan': 'Danish',
  'fin': 'Finnish',
  'pol': 'Polish',
  'rus': 'Russian',
  'jpn': 'Japanese',
  'kor': 'Korean',
  'chi': 'Chinese',
  'hin': 'Hindi',
  'ara': 'Arabic',
};

/// True when a track's language tag means [code], allowing the 2-letter
/// and bibliographic / terminology variants files use ("en", "eng").
bool languageMatches(String? trackLanguage, String code) {
  if (trackLanguage == null || code.isEmpty) return false;
  final t = trackLanguage.toLowerCase().split(RegExp('[-_]')).first;
  const aliases = {
    'eng': {'en', 'eng', 'english'},
    'spa': {'es', 'spa', 'spanish'},
    'fre': {'fr', 'fre', 'fra', 'french'},
    'ger': {'de', 'ger', 'deu', 'german'},
    'ita': {'it', 'ita', 'italian'},
    'por': {'pt', 'por', 'portuguese'},
    'dut': {'nl', 'dut', 'nld', 'dutch'},
    'swe': {'sv', 'swe', 'swedish'},
    'nor': {'no', 'nb', 'nn', 'nor', 'nob', 'nno', 'norwegian'},
    'dan': {'da', 'dan', 'danish'},
    'fin': {'fi', 'fin', 'finnish'},
    'pol': {'pl', 'pol', 'polish'},
    'rus': {'ru', 'rus', 'russian'},
    'jpn': {'ja', 'jpn', 'japanese'},
    'kor': {'ko', 'kor', 'korean'},
    'chi': {'zh', 'chi', 'zho', 'chinese'},
    'hin': {'hi', 'hin', 'hindi'},
    'ara': {'ar', 'ara', 'arabic'},
  };
  return (aliases[code] ?? {code}).contains(t);
}
