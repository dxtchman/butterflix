import 'dart:async';
import 'dart:io';

import 'package:butterflix_core/butterflix_core.dart';
import 'package:butterflix_hub/butterflix_hub.dart';
import 'package:shelf/shelf_io.dart' as io;

/// Configuration comes from the environment:
///   HUB_DATA  data directory (default ./data; /data in the container)
///   HUB_WEB   admin panel files (default ./web; /app/web in the container)
///   HUB_HOST  address to listen on (default 127.0.0.1: this PC only)
///   HUB_PORT  port (default 8790)
Future<void> main() async {
  final env = Platform.environment;
  final dataDir = env['HUB_DATA'] ?? 'data';
  final webDir = env['HUB_WEB'] ?? 'web';
  final host = env['HUB_HOST'] ?? '127.0.0.1';
  final port = int.tryParse(env['HUB_PORT'] ?? '') ?? 8790;

  CoreConfig.log = (m) => stdout.writeln('[core] $m');
  final db = HubDb.open(dataDir);
  var deviceId = db.setting('hub.deviceId');
  if (deviceId == null) {
    deviceId = ClientInfo.newId();
    db.setSetting('hub.deviceId', deviceId);
  }
  final client = ClientInfo(deviceId: deviceId, version: hubVersion, platform: 'Hub');
  final sync = SyncEngine(db, client)..start();
  final rooms = Rooms(db);
  final server = HubServer(db: db, auth: HubAuth(db), sync: sync, rooms: rooms, client: client, webDir: webDir);

  final http = await io.serve(server.handler, host, port);
  db.log('hub', 'Hub $hubVersion started on ${http.address.address}:${http.port}');
  stdout.writeln('Butterflix Hub $hubVersion on http://${http.address.address}:${http.port}');
  // First sync shortly after start, then on the schedule.
  Timer(const Duration(seconds: 30), sync.run);

  for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint]) {
    signal.watch().listen((_) async {
      stdout.writeln('Stopping');
      sync.stop();
      await http.close(force: true);
      db.close();
      exit(0);
    });
  }
}
