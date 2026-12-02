import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'hub_client.dart';
import 'media_server.dart';
import 'models.dart';
import 'state.dart';

/// What a Watch Together room is watching, described so every member can
/// find it on their own servers (ids, title + year, or show + S/E).
Map<String, Object?> describe(MediaItem item) => {
  'type': item.type.name,
  'title': item.title,
  'year': item.year,
  'providerIds': item.providerIds,
  'seriesTitle': item.seriesTitle,
  'seasonNumber': item.seasonNumber,
  'episodeNumber': item.episodeNumber,
  'runtimeMs': item.runtime?.inMilliseconds,
};

MediaItem fromDescription(Map<String, dynamic> d) => MediaItem(
  accountId: '',
  id: '',
  type: MediaType.values.where((t) => t.name == d['type']).firstOrNull ?? MediaType.movie,
  title: '${d['title'] ?? ''}',
  year: (d['year'] as num?)?.toInt(),
  providerIds: {...(d['providerIds'] as Map? ?? const {}).map((k, v) => MapEntry('$k', '$v'))},
  seriesTitle: d['seriesTitle'] as String?,
  seasonNumber: (d['seasonNumber'] as num?)?.toInt(),
  episodeNumber: (d['episodeNumber'] as num?)?.toInt(),
  runtime: d['runtimeMs'] == null ? null : Duration(milliseconds: (d['runtimeMs'] as num).toInt()),
);

class ChatLine {
  const ChatLine(this.from, this.text, {this.reaction = false});

  final String from;
  final String text;
  final bool reaction;
}

/// Play state shared in a room.
class RoomPlayback {
  const RoomPlayback({required this.playing, required this.position, this.from});

  final bool playing;
  final Duration position;
  final String? from;
}

class RoomState {
  const RoomState({
    this.code,
    this.host = false,
    this.hostName,
    this.members = const [],
    this.item,
    this.chat = const [],
    this.error,
    this.connecting = false,
  });

  final String? code;

  /// This device controls the room (others follow when host-only is on).
  final bool host;
  final String? hostName;
  final List<String> members;
  final Map<String, dynamic>? item;
  final List<ChatLine> chat;
  final String? error;
  final bool connecting;

  bool get active => code != null;

  RoomState copyWith({
    String? code,
    bool? host,
    String? hostName,
    List<String>? members,
    Map<String, dynamic>? item,
    List<ChatLine>? chat,
    String? error,
    bool clearError = false,
    bool? connecting,
  }) => RoomState(
    code: code ?? this.code,
    host: host ?? this.host,
    hostName: hostName ?? this.hostName,
    members: members ?? this.members,
    item: item ?? this.item,
    chat: chat ?? this.chat,
    error: clearError ? null : (error ?? this.error),
    connecting: connecting ?? this.connecting,
  );
}

/// Watch Together over the Hub's WebSocket. The player listens to
/// [playback] to follow the room and calls [sendPlayback] when its own
/// user plays, pauses or seeks.
class WatchTogether extends Notifier<RoomState> {
  WebSocketChannel? _channel;
  StreamSubscription<Object?>? _sub;
  final _playback = StreamController<RoomPlayback>.broadcast();
  final _items = StreamController<Map<String, dynamic>>.broadcast();
  Completer<void>? _joined;

  /// Others' play / pause / seek, for the player to apply.
  Stream<RoomPlayback> get playback => _playback.stream;

  /// The host moved on to another title (next episode).
  Stream<Map<String, dynamic>> get itemChanges => _items.stream;

  RoomPlayback? lastPlayback;

  @override
  RoomState build() {
    ref.onDispose(() {
      _sub?.cancel();
      _channel?.sink.close();
    });
    return const RoomState();
  }

  Future<void> _connect() async {
    if (_channel != null) return;
    final link = await ref.read(hubLinkProvider.future);
    if (link == null) throw ApiException('Connect to your Mediafy Hub first (Settings → Mediafy Hub).');
    final base = Uri.parse(link.url);
    final ws = base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      path: '${base.path}/ws',
      queryParameters: {'token': link.token},
    );
    final channel = WebSocketChannel.connect(ws);
    await channel.ready.timeout(const Duration(seconds: 8));
    _channel = channel;
    _sub = channel.stream.listen(_onMessage, onDone: _onClosed, onError: (_) => _onClosed());
  }

  void _onClosed() {
    _channel = null;
    _sub = null;
    if (state.active) state = state.copyWith(error: 'Lost the connection to the Hub.');
  }

  void _send(Map<String, Object?> m) => _channel?.sink.add(jsonEncode(m));

  void _onMessage(Object? raw) {
    final m = jsonDecode('$raw') as Map<String, dynamic>;
    switch (m['type']) {
      case 'room.joined':
        state = state.copyWith(
          code: m['code'] as String,
          host: m['host'] == true,
          item: (m['item'] as Map?)?.cast<String, dynamic>(),
          connecting: false,
          clearError: true,
        );
        final s = (m['state'] as Map?)?.cast<String, dynamic>();
        if (s != null) _emit(s, null);
        _joined?.complete();
      case 'room.members':
        state = state.copyWith(
          members: [for (final n in m['members'] as List? ?? const []) '$n'],
          hostName: m['host'] as String?,
        );
      case 'room.item':
        final item = (m['item'] as Map?)?.cast<String, dynamic>();
        if (item == null) return;
        state = state.copyWith(item: item);
        _items.add(item);
      case 'playback':
        _emit((m['state'] as Map).cast<String, dynamic>(), m['from'] as String?);
      case 'chat':
        state = state.copyWith(chat: [...state.chat, ChatLine('${m['from']}', '${m['text']}')].takeLast(100));
      case 'react':
        state = state.copyWith(
          chat: [...state.chat, ChatLine('${m['from']}', '${m['emoji']}', reaction: true)].takeLast(100),
        );
      case 'error':
        state = state.copyWith(error: '${m['message']}', connecting: false);
        if (!(_joined?.isCompleted ?? true)) _joined?.completeError(ApiException('${m['message']}'));
    }
  }

  void _emit(Map<String, dynamic> s, String? from) {
    final p = RoomPlayback(
      playing: s['playing'] == true,
      position: Duration(milliseconds: (s['positionMs'] as num?)?.toInt() ?? 0),
      from: from,
    );
    lastPlayback = p;
    _playback.add(p);
  }

  /// Starts a room for [item]; returns its code.
  Future<String> start(MediaItem item) async {
    state = state.copyWith(connecting: true, clearError: true);
    try {
      await _connect();
      _joined = Completer<void>();
      _send({'type': 'name', 'name': ref.read(clientInfoProvider).deviceName});
      _send({'type': 'room.create', 'item': describe(item)});
      await _joined!.future.timeout(const Duration(seconds: 8));
      return state.code!;
    } catch (e) {
      state = state.copyWith(connecting: false, error: '$e');
      rethrow;
    }
  }

  /// Joins a friend's room by code; returns what it's watching.
  Future<Map<String, dynamic>> join(String code, {String? name}) async {
    state = state.copyWith(connecting: true, clearError: true);
    try {
      await _connect();
      _joined = Completer<void>();
      if (name != null) _send({'type': 'name', 'name': name});
      _send({'type': 'room.join', 'code': code.trim().toUpperCase()});
      await _joined!.future.timeout(const Duration(seconds: 8));
      return state.item ?? const {};
    } catch (e) {
      state = state.copyWith(connecting: false, error: '$e');
      rethrow;
    }
  }

  void leave() {
    _send({'type': 'room.leave'});
    lastPlayback = null;
    state = const RoomState();
  }

  void sendPlayback({required bool playing, required Duration position}) {
    if (!state.active) return;
    _send({
      'type': 'playback',
      'state': {'playing': playing, 'positionMs': position.inMilliseconds},
    });
  }

  /// Host only: everyone follows to another title.
  void changeItem(MediaItem item) {
    if (!state.active || !state.host) return;
    state = state.copyWith(item: describe(item).cast<String, dynamic>());
    _send({'type': 'room.item', 'item': describe(item)});
  }

  void chat(String text) {
    if (text.trim().isEmpty) return;
    _send({'type': 'chat', 'text': text.trim()});
  }

  void react(String emoji) => _send({'type': 'react', 'emoji': emoji});
}

final watchTogetherProvider = NotifierProvider<WatchTogether, RoomState>(WatchTogether.new);

/// Finds the room's title on this profile's servers.
Future<MediaItem?> resolveForMe(WidgetRef ref, Map<String, dynamic> description) async {
  final wanted = fromDescription(description);
  for (final server in ref.read(serversProvider).values) {
    try {
      final found = await findCopy(server, wanted);
      if (found != null) return found;
    } catch (e) {
      debugPrint('Watch Together lookup on ${server.account.serverName} failed: $e');
    }
  }
  return null;
}

extension<T> on List<T> {
  List<T> takeLast(int n) => length <= n ? this : sublist(length - n);
}
