/// Server-neutral data model. Every backend (Jellyfin, Emby, Plex, demo)
/// translates its own JSON into these types, so the UI never needs to know
/// which kind of server an item came from.
library;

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

  String get key => '$accountId/$id';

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

  MediaItem copyWith({Duration? resumePosition, bool? played}) => MediaItem(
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
  );

  @override
  bool operator ==(Object other) => other is MediaItem && other.key == key && other.type == type;

  @override
  int get hashCode => Object.hash(key, type);
}

enum RowShape { landscape, poster, square }

class HomeRow {
  const HomeRow({required this.title, required this.items, required this.shape, this.showProgress = false});

  final String title;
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
  });

  final MediaItem item;
  final String url;
  final Map<String, String> headers;
  final Duration start;
  final String sessionId;
}

enum PlaybackEvent { started, progress, paused, stopped }

/// .NET style ticks (100 ns) used by Jellyfin and Emby.
Duration ticksToDuration(num? ticks) => ticks == null ? Duration.zero : Duration(microseconds: ticks ~/ 10);

int durationToTicks(Duration d) => d.inMicroseconds * 10;
