import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit_video/media_kit_video.dart';

const _channel = MethodChannel('butterflix/device');

/// True on Android TV / Google TV / Fire TV: remote-friendly controls.
final isTvProvider = FutureProvider<bool>((ref) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
  try {
    return await _channel.invokeMethod<bool>('isTv') ?? false;
  } catch (_) {
    return false;
  }
});

/// Whether video can be drawn on the GPU. Only macOS can say no: media_kit
/// renders through accelerated OpenGL there and crashes without it (a Mac
/// virtual machine), so the players fall back to software rendering.
abstract final class VideoSupport {
  static bool hardware = true;

  /// Asks the platform once, at startup, before any player opens.
  static Future<void> probe() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return;
    try {
      hardware = await _channel.invokeMethod<bool>('hardwareVideo') ?? true;
    } catch (_) {
      return;
    }
    if (!hardware) debugPrint('No accelerated OpenGL: video uses software rendering.');
  }

  static VideoControllerConfiguration get configuration =>
      VideoControllerConfiguration(enableHardwareAcceleration: hardware);
}
