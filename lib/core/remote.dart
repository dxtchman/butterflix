import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'hub_client.dart';

/// What a player reports to remotes.
class RemoteStatus {
  const RemoteStatus({
    this.title = '',
    this.subtitle,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.playing = false,
    this.volume = 100,
    this.skipLabel,
    this.hasNext = false,
  });

  final String title;
  final String? subtitle;
  final Duration position;
  final Duration duration;
  final bool playing;
  final double volume;

  /// "Skip intro" etc. when a skippable segment is on screen.
  final String? skipLabel;
  final bool hasNext;

  Map<String, Object?> toJson() => {
    'title': title,
    'subtitle': subtitle,
    'positionMs': position.inMilliseconds,
    'durationMs': duration.inMilliseconds,
    'playing': playing,
    'volume': volume,
    'skipLabel': skipLabel,
    'hasNext': hasNext,
  };

  factory RemoteStatus.fromJson(Map<String, dynamic> j) => RemoteStatus(
    title: '${j['title'] ?? ''}',
    subtitle: j['subtitle'] as String?,
    position: Duration(milliseconds: (j['positionMs'] as num?)?.toInt() ?? 0),
    duration: Duration(milliseconds: (j['durationMs'] as num?)?.toInt() ?? 0),
    playing: j['playing'] == true,
    volume: (j['volume'] as num?)?.toDouble() ?? 100,
    skipLabel: j['skipLabel'] as String?,
    hasNext: j['hasNext'] == true,
  );
}

class RemotePlayer {
  const RemotePlayer(this.id, this.name, this.status);

  final String id;
  final String name;
  final RemoteStatus? status;
}

/// The controller side: lists the household's players and sends them
/// commands (play/pause, seek, skip, next, volume, stop).
class RemoteControl extends Notifier<List<RemotePlayer>> {
  WebSocketChannel? _channel;
  StreamSubscription<Object?>? _sub;

  @override
  List<RemotePlayer> build() {
    ref.onDispose(disconnect);
    return const [];
  }

  Future<void> connect() async {
    if (_channel != null) return;
    final channel = await connectHubSocket(ref);
    _channel = channel;
    _sub = channel.stream.listen(_onMessage, onDone: () => _channel = null, onError: (_) => _channel = null);
    channel.sink.add(jsonEncode({'type': 'remote.list'}));
  }

  void disconnect() {
    _sub?.cancel();
    _channel?.sink.close();
    _channel = null;
  }

  void _onMessage(Object? raw) {
    final m = jsonDecode('$raw') as Map<String, dynamic>;
    switch (m['type']) {
      case 'remote.players':
        state = [
          for (final p in (m['players'] as List? ?? const []).whereType<Map<String, dynamic>>())
            RemotePlayer(
              '${p['id']}',
              '${p['name']}',
              p['state'] == null ? null : RemoteStatus.fromJson((p['state'] as Map).cast<String, dynamic>()),
            ),
        ];
      case 'remote.status':
        final id = '${m['player']}';
        final status = RemoteStatus.fromJson((m['state'] as Map).cast<String, dynamic>());
        state = [
          for (final p in state) p.id == id ? RemotePlayer(p.id, p.name, status) : p,
          if (!state.any((p) => p.id == id)) RemotePlayer(id, '${m['name']}', status),
        ];
    }
  }

  void send(String playerId, Map<String, Object?> command) =>
      _channel?.sink.add(jsonEncode({'type': 'remote.command', 'target': playerId, 'command': command}));
}

final remoteControlProvider = NotifierProvider<RemoteControl, List<RemotePlayer>>(RemoteControl.new);

/// The player side: registers this player with the Hub, reports status
/// and hands incoming commands to [onCommand]. Created by the player,
/// closed when it closes.
class RemoteTarget {
  RemoteTarget._(this._channel, this._sub);

  final WebSocketChannel _channel;
  final StreamSubscription<Object?> _sub;

  static Future<RemoteTarget?> start(
    HubLink? link, {
    required String name,
    required void Function(Map<String, dynamic> command) onCommand,
  }) async {
    if (link == null) return null;
    try {
      final channel = await openHubSocket(link);
      final sub = channel.stream.listen((raw) {
        final m = jsonDecode('$raw') as Map<String, dynamic>;
        if (m['type'] == 'remote.command' && m['command'] is Map) {
          onCommand((m['command'] as Map).cast<String, dynamic>());
        }
      });
      channel.sink.add(jsonEncode({'type': 'remote.register', 'name': name}));
      return RemoteTarget._(channel, sub);
    } catch (_) {
      return null; // no Hub: remote control simply isn't offered
    }
  }

  void report(RemoteStatus status) =>
      _channel.sink.add(jsonEncode({'type': 'remote.status', 'state': status.toJson()}));

  void close() {
    _sub.cancel();
    _channel.sink.close();
  }
}
