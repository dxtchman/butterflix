/// Server-neutral data model. Every backend (Jellyfin, Emby, Plex, demo)
/// translates its own JSON into these types, so the UI never needs to know
/// which kind of server an item came from.
library;

/// Butterflix is TV and movies for now. Music support stays in the model and
/// backends, but music libraries, albums and music rows are hidden while
/// this is false.
const kMusicEnabled = false;

enum ServerKind { jellyfin, emby, plex, demo }

extension ServerKindInfo on ServerKind {
  String get label => switch (this) {
    ServerKind.jellyfin => 'Jellyfin',
    ServerKind.emby => 'Emby',
    ServerKind.plex => 'Plex',
    ServerKind.demo => 'Demo',
  };
}

/// One signed-in user on one server. The token is kept out of [toJson]
/// because it lives in the platform keyring, not in plain preferences.
class ServerAccount {
  const ServerAccount({
    required this.kind,
    required this.serverId,
    required this.serverName,
    required this.baseUrl,
    required this.userId,
    required this.userName,
    this.token = '',
  });

  final ServerKind kind;
  final String serverId;
  final String serverName;

  /// Root of the API, without a trailing slash. For Emby this includes the
  /// `/emby` prefix when the server needs it.
  final String baseUrl;
  final String userId;
  final String userName;
  final String token;

  /// Stable local id, used as the key everywhere an item points back at
  /// the account it came from.
  String get id => '${kind.name}:$serverId:$userId';

  ServerAccount withToken(String value) => ServerAccount(
    kind: kind,
    serverId: serverId,
    serverName: serverName,
    baseUrl: baseUrl,
    userId: userId,
    userName: userName,
    token: value,
  );

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'serverId': serverId,
    'serverName': serverName,
    'baseUrl': baseUrl,
    'userId': userId,
    'userName': userName,
  };

  factory ServerAccount.fromJson(Map<String, dynamic> json, {String token = ''}) => ServerAccount(
    kind: ServerKind.values.byName(json['kind'] as String),
    serverId: json['serverId'] as String,
    serverName: json['serverName'] as String? ?? '',
    baseUrl: json['baseUrl'] as String,
    userId: json['userId'] as String? ?? '',
    userName: json['userName'] as String? ?? '',
    token: token,
  );
}

enum LibraryKind { movies, shows, music, mixed }

class MediaLibrary {
  const MediaLibrary({
    required this.accountId,
    required this.id,
    required this.title,
    required this.kind,
    this.serverName = '',
  });

  final String accountId;
  final String id;
  final String title;
  final LibraryKind kind;
  final String serverName;

  String get key => '$accountId/$id';

  @override
  bool operator ==(Object other) => other is MediaLibrary && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

enum MediaType { movie, series, season, episode, collection, folder, video, album, artist, track, playlist, other }

class MediaItem {
  const MediaItem({
    required this.accountId,
    required this.id,
    required this.type,
    required this.title,
    this.overview,
    this.year,
    this.runtime,
    this.communityRating,
    this.officialRating,
    this.posterUrl,
    this.backdropUrl,
    this.thumbUrl,
    this.logoUrl,
    this.resumePosition = Duration.zero,
    this.played = false,
    this.seriesId,
    this.seriesTitle,
    this.seasonId,
    this.seasonNumber,
    this.episodeNumber,
    this.genres = const [],
    this.unplayedCount,
    this.lastPlayed,
    this.added,
    this.serverName = '',
    this.providerIds = const {},
    this.people = const [],
    this.stream,
    this.tagline,
    this.alsoOn = const [],
  });

  final String accountId;
  final String id;
  final MediaType type;
  final String title;
  final String? overview;
  final int? year;
  final Duration? runtime;
  final double? communityRating;
  final String? officialRating;

  /// Portrait 2:3 artwork (square for albums).
  final String? posterUrl;

  /// Large 16:9 artwork for heroes and detail headers.
  final String? backdropUrl;

  /// Small 16:9 artwork for landscape cards (episode stills, thumbs).
  final String? thumbUrl;

  /// Transparent title treatment, when the server has one.
  final String? logoUrl;

  final Duration resumePosition;
  final bool played;
  final String? seriesId;
  final String? seriesTitle;
  final String? seasonId;
  final int? seasonNumber;
  final int? episodeNumber;
  final List<String> genres;
  final int? unplayedCount;
  final DateTime? lastPlayed;
  final DateTime? added;

  /// Which server this copy lives on (for badges and the "Play from" list).
  final String serverName;

  /// External ids ("imdb" → "tt0133093", "tmdb" → "603") used to recognise
  /// the same title on different servers.
  final Map<String, String> providerIds;

  /// Cast and crew; only filled in by [MediaServer.item].
  final List<Person> people;

  /// Resolution / HDR / audio of the file; only filled in by [MediaServer.item].
  final StreamInfo? stream;

  final String? tagline;

  /// The same title on other signed-in servers.
  final List<MediaItem> alsoOn;

  String get key => '$accountId/$id';

  /// Identity across servers: external ids when known, otherwise
  /// type + normalised title + year. Episodes match on series + S/E.
  String get matchKey {
    if (type == MediaType.episode) {
      final series = (seriesTitle ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      return 'ep:$series:${seasonNumber ?? 0}:${episodeNumber ?? 0}';
    }
    for (final id in const ['imdb', 'tmdb', 'tvdb']) {
      final v = providerIds[id];
      if (v != null && v.isNotEmpty) return '${type.name}:$id:$v';
    }
    final norm = title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return '${type.name}:$norm:${year ?? ''}';
  }

  bool get isPlayable => switch (type) {
    MediaType.movie || MediaType.episode || MediaType.video || MediaType.track => true,
    _ => false,
  };

  bool get isAudio => type == MediaType.track;

  /// 0..1 when partly watched, otherwise null.
  double? get progress {
    final total = runtime?.inMilliseconds ?? 0;
    if (played || total <= 0 || resumePosition <= Duration.zero) return null;
    return (resumePosition.inMilliseconds / total).clamp(0.0, 1.0);
  }

  /// "S2 · E5" for episodes.
  String? get episodeLabel {
    if (type != MediaType.episode) return null;
    final s = seasonNumber, e = episodeNumber;
    if (s == null && e == null) return null;
    return [if (s != null) 'S$s', if (e != null) 'E$e'].join(' · ');
  }

  /// Title shown on cards: episodes lead with their series name.
  String get cardTitle => type == MediaType.episode && seriesTitle != null ? seriesTitle! : title;

  /// Second line on cards.
  String? get cardSubtitle {
    if (type == MediaType.episode) {
      final label = episodeLabel;
      return label == null ? title : '$label  $title';
    }
    if (type == MediaType.season) return seriesTitle;
    if (type == MediaType.series && unplayedCount != null && unplayedCount! > 0) {
      return '$unplayedCount new';
    }
    return year?.toString();
  }

  /// Best 16:9 image for landscape cards.
  String? get landscapeUrl => thumbUrl ?? backdropUrl;

  MediaItem copyWith({Duration? resumePosition, bool? played, List<MediaItem>? alsoOn}) => MediaItem(
    accountId: accountId,
    id: id,
    type: type,
    title: title,
    overview: overview,
    year: year,
    runtime: runtime,
    communityRating: communityRating,
    officialRating: officialRating,
    posterUrl: posterUrl,
    backdropUrl: backdropUrl,
    thumbUrl: thumbUrl,
    logoUrl: logoUrl,
    resumePosition: resumePosition ?? this.resumePosition,
    played: played ?? this.played,
    seriesId: seriesId,
    seriesTitle: seriesTitle,
    seasonId: seasonId,
    seasonNumber: seasonNumber,
    episodeNumber: episodeNumber,
    genres: genres,
    unplayedCount: unplayedCount,
    lastPlayed: lastPlayed,
    added: added,
    serverName: serverName,
    providerIds: providerIds,
    people: people,
    stream: stream,
    tagline: tagline,
    alsoOn: alsoOn ?? this.alsoOn,
  );

  @override
  bool operator ==(Object other) => other is MediaItem && other.key == key && other.type == type;

  @override
  int get hashCode => Object.hash(key, type);
}

/// A genre on one server. The Genres page merges these across servers by
/// name. [refs] maps a library id to the server's genre id (Plex keeps
/// genres per library; Jellyfin and Emby use one id, stored under '').
class GenreRef {
  const GenreRef({required this.accountId, required this.name, this.refs = const {}});

  final String accountId;
  final String name;
  final Map<String, String> refs;

  String get key => name.toLowerCase().trim();
}

class Person {
  const Person({required this.name, this.role, this.kind = PersonKind.actor, this.imageUrl});

  final String name;

  /// Character for actors, job for crew.
  final String? role;
  final PersonKind kind;
  final String? imageUrl;
}

enum PersonKind { actor, director, writer, other }

/// What the file is, summarised for badges.
class StreamInfo {
  const StreamInfo({this.resolution, this.hdr, this.videoCodec, this.audio, this.channels});

  /// "4K", "1080p", "720p", "SD"
  final String? resolution;

  /// "Dolby Vision", "HDR10+", "HDR10", "HLG"
  final String? hdr;
  final String? videoCodec;

  /// "Atmos", "TrueHD", "DTS-HD MA", "EAC3", "AAC"…
  final String? audio;

  /// "7.1", "5.1", "Stereo"
  final String? channels;

  List<String> get badges => [?resolution, ?hdr, ?audio, ?channels];

  static String? resolutionFor(int? width, int? height) {
    final w = width ?? 0, h = height ?? 0;
    if (w >= 3200 || h >= 2000) return '4K';
    if (w >= 1800 || h >= 1000) return '1080p';
    if (w >= 1200 || h >= 700) return '720p';
    if (w > 0) return 'SD';
    return null;
  }

  static String? channelsFor(int? n) => switch (n) {
    null || 0 => null,
    1 => 'Mono',
    2 => 'Stereo',
    6 => '5.1',
    7 => '6.1',
    8 => '7.1',
    _ => '$n ch',
  };
}

/// Folds copies of the same title from different servers into one item
/// (the first one seen, or the one with progress) with the rest in
/// [MediaItem.alsoOn]. Keeps the original order.
List<MediaItem> mergeAcrossServers(Iterable<MediaItem> items) {
  final byKey = <String, int>{};
  final out = <MediaItem>[];
  for (final item in items) {
    final k = item.matchKey;
    final at = byKey[k];
    if (at == null) {
      byKey[k] = out.length;
      out.add(item);
      continue;
    }
    final kept = out[at];
    if (kept.accountId == item.accountId) continue; // same server, same title twice
    if (kept.alsoOn.any((o) => o.accountId == item.accountId)) continue;
    // Prefer the copy that has progress, so Resume picks up where you left off.
    final keepNew = kept.progress == null && item.progress != null;
    final primary = keepNew ? item : kept;
    final other = keepNew ? kept : item;
    out[at] = primary.copyWith(
      alsoOn: [
        ...primary.alsoOn,
        ...other.alsoOn,
        other.copyWith(alsoOn: const []),
      ],
    );
  }
  return out;
}

enum RowShape { landscape, poster, square }

class HomeRow {
  const HomeRow({
    required this.title,
    required this.items,
    required this.shape,
    this.showProgress = false,
    this.subtitle,
  });

  final String title;

  /// Why this row is here ("Based on Sci-Fi and Thriller").
  final String? subtitle;
  final List<MediaItem> items;
  final RowShape shape;
  final bool showProgress;
}

class Paged<T> {
  const Paged(this.items, this.total);

  final List<T> items;
  final int total;
}

enum LibrarySort {
  title('Title'),
  added('Date added'),
  year('Release year'),
  rating('Rating');

  const LibrarySort(this.label);
  final String label;
}

/// Everything the player needs to open a stream and report back.
class PlaybackSession {
  const PlaybackSession({
    required this.item,
    required this.url,
    required this.headers,
    required this.start,
    required this.sessionId,
    this.versions = const [],
    this.versionId,
    this.liveStreamId,
  });

  final MediaItem item;
  final String url;
  final Map<String, String> headers;
  final Duration start;
  final String sessionId;

  /// Every copy of this title on the server (4K remux, 1080p encode…).
  final List<MediaVersion> versions;

  /// The one being played.
  final String? versionId;

  /// Live TV: the tuner stream the server opened (closed on stop).
  final String? liveStreamId;
}

/// A Live TV channel.
class LiveChannel {
  const LiveChannel({
    required this.accountId,
    required this.id,
    required this.name,
    this.number,
    this.logoUrl,
    this.current,
    this.serverName = '',
  });

  final String accountId;
  final String id;
  final String name;
  final String? number;
  final String? logoUrl;
  final LiveProgram? current;
  final String serverName;

  String get key => '$accountId/$id';
}

/// A programme in the guide.
class LiveProgram {
  const LiveProgram({
    required this.accountId,
    required this.id,
    required this.channelId,
    required this.title,
    required this.start,
    required this.end,
    this.episodeTitle,
    this.overview,
    this.isMovie = false,
    this.isSeries = false,
    this.timerId,
    this.imageUrl,
  });

  final String accountId;
  final String id;
  final String channelId;
  final String title;
  final DateTime start;
  final DateTime end;
  final String? episodeTitle;
  final String? overview;
  final bool isMovie;
  final bool isSeries;

  /// Set when a recording is scheduled.
  final String? timerId;
  final String? imageUrl;

  bool isOnAt(DateTime t) => !t.isBefore(start) && t.isBefore(end);

  double progressAt(DateTime t) {
    final total = end.difference(start).inSeconds;
    return total <= 0 ? 0 : (t.difference(start).inSeconds / total).clamp(0.0, 1.0);
  }
}

/// A scheduled (or running) recording.
class RecordingTimer {
  const RecordingTimer({
    required this.accountId,
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    this.programId,
    this.channelName,
    this.status,
  });

  final String accountId;
  final String id;
  final String title;
  final DateTime start;
  final DateTime end;
  final String? programId;
  final String? channelName;
  final String? status;
}

/// One file / media source of a title.
class MediaVersion {
  const MediaVersion({required this.id, this.name, this.height, this.bitrate, this.sizeBytes, this.hdr});

  final String id;
  final String? name;
  final int? height;

  /// Bits per second.
  final int? bitrate;
  final int? sizeBytes;
  final String? hdr;

  String get label {
    final res = height == null
        ? null
        : height! >= 2000
        ? '4K'
        : height! >= 1000
        ? '1080p'
        : height! >= 700
        ? '720p'
        : 'SD';
    final parts = [
      ?res,
      ?hdr,
      if (bitrate != null && bitrate! > 0) '${(bitrate! / 1e6).toStringAsFixed(bitrate! < 1e7 ? 1 : 0)} Mbps',
      if (sizeBytes != null && sizeBytes! > 0) '${(sizeBytes! / 1e9).toStringAsFixed(1)} GB',
    ];
    if (parts.isEmpty) return name ?? 'Version';
    return parts.join(' · ');
  }
}

/// Which copy to play when a title has several.
class VersionPreference {
  const VersionPreference({this.maxHeight, this.smallest = false});

  /// TV and desktop: the best copy.
  static const best = VersionPreference();

  /// Cap the resolution (phones: 1080).
  final int? maxHeight;

  /// On mobile data with data saving: the lightest copy.
  final bool smallest;

  MediaVersion? pick(List<MediaVersion> versions) {
    if (versions.isEmpty) return null;
    int h(MediaVersion v) => v.height ?? 0;
    int b(MediaVersion v) => v.bitrate ?? 0;
    final sorted = [...versions]..sort((x, y) => h(x) != h(y) ? h(x).compareTo(h(y)) : b(x).compareTo(b(y)));
    if (smallest) return sorted.first;
    final fitting = maxHeight == null ? sorted : sorted.where((v) => h(v) <= maxHeight! + 100).toList();
    return fitting.isNotEmpty ? fitting.last : sorted.first;
  }
}

enum PlaybackEvent { started, progress, paused, stopped }

enum SegmentKind {
  intro('Skip intro'),
  recap('Skip recap'),
  credits('Skip credits'),
  preview('Skip preview'),
  commercial('Skip ad');

  const SegmentKind(this.action);

  /// Button label.
  final String action;
}

/// A skippable stretch of a video (intro, recap, credits…), from the
/// server's markers or the PC companion's detection.
class MediaSegment {
  const MediaSegment(this.kind, this.start, this.end);

  final SegmentKind kind;
  final Duration start;
  final Duration end;

  bool contains(Duration t) => t >= start && t < end - const Duration(milliseconds: 800);

  @override
  String toString() => '${kind.name} ${start.inSeconds}-${end.inSeconds}s';
}

/// Turns chapter names into segments when a server has no proper markers
/// ("Intro", "Opening", "Previously on…", "Credits", "End Credits").
List<MediaSegment> segmentsFromChapters(List<(String, Duration)> chapters, Duration? runtime) {
  final out = <MediaSegment>[];
  for (var i = 0; i < chapters.length; i++) {
    final (name, start) = chapters[i];
    final end = i + 1 < chapters.length ? chapters[i + 1].$2 : (runtime ?? start);
    final n = name.toLowerCase();
    final kind = RegExp(r'\b(intro|opening|theme song|op)\b').hasMatch(n)
        ? SegmentKind.intro
        : RegExp(r'\b(recap|previously)\b').hasMatch(n)
        ? SegmentKind.recap
        : RegExp(r'\b(credits|ending|outro|ed)\b').hasMatch(n)
        ? SegmentKind.credits
        : RegExp(r'\b(preview|next time)\b').hasMatch(n)
        ? SegmentKind.preview
        : null;
    if (kind != null && end > start) out.add(MediaSegment(kind, start, end));
  }
  return out;
}

/// .NET style ticks (100 ns) used by Jellyfin and Emby.
Duration ticksToDuration(num? ticks) => ticks == null ? Duration.zero : Duration(microseconds: ticks ~/ 10);

int durationToTicks(Duration d) => d.inMicroseconds * 10;
