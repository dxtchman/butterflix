import 'dart:convert';
import 'dart:math';

import 'package:shelf/shelf.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'db.dart';

/// Watch Together rooms and remote control, over one WebSocket per app.
///
/// Watch Together shares *what* is playing (title, ids, episode), not the
/// stream: every member's app finds the title on its own servers and plays
/// it from there, so friends on different Plex / Jellyfin / Emby servers can
/// watch together. The Hub relays play / pause / seek, chat and reactions.
///
/// Remote control: players register, controllers send them commands
/// (play/pause, seek, skip, volume) and get their status back.
class Rooms {
  Rooms(this._db);

  final HubDb _db;
  final _random = Random.secure();
  final _peers = <String, _Peer>{};
  final _rooms = <String, _Room>{};

  /// WebSocket endpoint. Paired devices pass `?token=`; guests joining a
  /// friend's room pass `?room=CODE&name=…` (the room code is the secret).
  Handler handler(Map<String, Object?>? Function(String? token) device) => (request) {
    final q = request.url.queryParameters;
    final paired = device(q['token']);
    final guestRoom = q['room']?.toUpperCase();
    if (paired == null && (guestRoom == null || !_rooms.containsKey(guestRoom))) {
      return Response.forbidden('Pair this device with the Hub, or join with a valid room code.');
    }
    return webSocketHandler((WebSocketChannel channel, String? _) {
      final peer = _Peer(
        id: _id(10),
        channel: channel,
        name: '${paired?['name'] ?? q['name'] ?? 'Guest'}'.trim(),
        paired: paired != null,
      );
      _peers[peer.id] = peer;
      peer.send({'type': 'hello', 'id': peer.id});
      channel.stream.listen(
        (raw) => _onMessage(peer, raw),
        onDone: () => _drop(peer),
        onError: (_) => _drop(peer),
        cancelOnError: true,
      );
    })(request);
  };

  String _id(int n) {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no 0/O, 1/I
    return List.generate(n, (_) => alphabet[_random.nextInt(alphabet.length)]).join();
  }

  void _onMessage(_Peer peer, Object? raw) {
    Map<String, dynamic> m;
    try {
      m = jsonDecode('$raw') as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (m['type']) {
      case 'name':
        peer.name = '${m['name'] ?? peer.name}'.trim();
        _broadcastMembers(peer.room);
      case 'room.create':
        if (!peer.paired) return peer.send({'type': 'error', 'message': 'Only paired devices can start a room.'});
        _leave(peer);
        final room = _Room(code: _id(6), hostId: peer.id, item: (m['item'] as Map?)?.cast<String, dynamic>() ?? {});
        _rooms[room.code] = room;
        _join(peer, room);
        _db.log('watch', '${peer.name} started Watch Together: ${room.item['title'] ?? 'something'}');
      case 'room.join':
        final room = _rooms['${m['code'] ?? ''}'.toUpperCase()];
        if (room == null) return peer.send({'type': 'error', 'message': 'No room with that code.'});
        _leave(peer);
        _join(peer, room);
      case 'room.leave':
        _leave(peer);
      case 'room.item':
        // The host moved on (next episode): everyone follows.
        final room = peer.room;
        if (room == null || room.hostId != peer.id) return;
        room.item = (m['item'] as Map?)?.cast<String, dynamic>() ?? room.item;
        room.state = null;
        _send(room, {'type': 'room.item', 'item': room.item}, except: peer);
      case 'playback':
        final room = peer.room;
        if (room == null) return;
        if (room.hostOnly && room.hostId != peer.id) return;
        room.state = {
          ...(m['state'] as Map?)?.cast<String, dynamic>() ?? const {},
          'at': DateTime.now().millisecondsSinceEpoch,
        };
        _send(room, {'type': 'playback', 'from': peer.name, 'state': room.state}, except: peer);
      case 'room.settings':
        final room = peer.room;
        if (room == null || room.hostId != peer.id) return;
        room.hostOnly = m['hostOnly'] == true;
        _broadcastMembers(room);
      case 'chat':
        final text = '${m['text'] ?? ''}'.trim();
        if (peer.room == null || text.isEmpty) return;
        _send(peer.room!, {
          'type': 'chat',
          'from': peer.name,
          'text': text.length > 500 ? text.substring(0, 500) : text,
          'at': DateTime.now().millisecondsSinceEpoch,
        });
      case 'react':
        if (peer.room == null) return;
        _send(peer.room!, {'type': 'react', 'from': peer.name, 'emoji': '${m['emoji'] ?? '👍'}'.characters2});
      // ------------------------------------------------- remote control
      case 'remote.register':
        if (!peer.paired) return;
        peer.player = true;
        peer.name = '${m['name'] ?? peer.name}';
        _broadcastPlayers();
      case 'remote.list':
        peer.send(_playersMessage());
      case 'remote.command':
        final target = _peers['${m['target'] ?? ''}'];
        if (!peer.paired || target == null || !target.player) return;
        target.send({'type': 'remote.command', 'from': peer.id, 'command': m['command']});
      case 'remote.status':
        if (!peer.player) return;
        peer.status = (m['state'] as Map?)?.cast<String, dynamic>();
        for (final c in _peers.values.where((p) => p.paired && p.id != peer.id)) {
          c.send({'type': 'remote.status', 'player': peer.id, 'name': peer.name, 'state': peer.status});
        }
    }
  }

  void _join(_Peer peer, _Room room) {
    room.members.add(peer.id);
    peer.room = room;
    peer.send({
      'type': 'room.joined',
      'code': room.code,
      'host': room.hostId == peer.id,
      'item': room.item,
      'state': room.state,
    });
    _broadcastMembers(room);
  }

  void _leave(_Peer peer) {
    final room = peer.room;
    if (room == null) return;
    room.members.remove(peer.id);
    peer.room = null;
    if (room.members.isEmpty) {
      _rooms.remove(room.code);
      return;
    }
    if (room.hostId == peer.id) room.hostId = room.members.first; // hand over the remote
    _broadcastMembers(room);
  }

  void _drop(_Peer peer) {
    _leave(peer);
    _peers.remove(peer.id);
    if (peer.player) _broadcastPlayers();
  }

  void _broadcastMembers(_Room? room) {
    if (room == null) return;
    _send(room, {
      'type': 'room.members',
      'host': _peers[room.hostId]?.name,
      'hostOnly': room.hostOnly,
      'members': [for (final id in room.members) _peers[id]?.name ?? '?'],
    });
  }

  Map<String, Object?> _playersMessage() => {
    'type': 'remote.players',
    'players': [
      for (final p in _peers.values.where((p) => p.player)) {'id': p.id, 'name': p.name, 'state': p.status},
    ],
  };

  void _broadcastPlayers() {
    final msg = _playersMessage();
    for (final p in _peers.values.where((p) => p.paired)) {
      p.send(msg);
    }
  }

  void _send(_Room room, Map<String, Object?> message, {_Peer? except}) {
    for (final id in room.members) {
      if (id == except?.id) continue;
      _peers[id]?.send(message);
    }
  }

  /// For the admin panel.
  List<Map<String, Object?>> summary() => [
    for (final r in _rooms.values)
      {
        'code': r.code,
        'title': r.item['title'],
        'host': _peers[r.hostId]?.name,
        'members': [for (final id in r.members) _peers[id]?.name],
      },
  ];

  int get connected => _peers.length;
}

class _Peer {
  _Peer({required this.id, required this.channel, required this.name, required this.paired});

  final String id;
  final WebSocketChannel channel;
  String name;
  final bool paired;
  _Room? room;
  bool player = false;
  Map<String, dynamic>? status;

  void send(Map<String, Object?> message) {
    try {
      channel.sink.add(jsonEncode(message));
    } catch (_) {}
  }
}

class _Room {
  _Room({required this.code, required this.hostId, required this.item});

  final String code;
  String hostId;
  Map<String, dynamic> item;
  final members = <String>{};
  Map<String, dynamic>? state;

  /// Only the host can play / pause / seek.
  bool hostOnly = false;
}

extension on String {
  /// At most a couple of characters (one emoji, possibly with a modifier).
  String get characters2 => runes.length <= 4 ? this : String.fromCharCodes(runes.take(2));
}
