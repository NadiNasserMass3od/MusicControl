import 'package:flutter/services.dart';

/// Native helpers for the trimmer: waveform, cutting a clip, setting it as the
/// phone's ringtone, alarm or notification sound. Only works on files already
/// on the phone.
class AudioTools {
  static const MethodChannel _ch = MethodChannel('music_control/audio_tools');

  static Future<List<double>> waveform(String path, {int bars = 160}) async {
    final r = await _ch.invokeMethod<List<dynamic>>('waveform', {'path': path, 'bars': bars});
    return [for (final v in r ?? const <dynamic>[]) (v as num).toDouble()];
  }

  /// Returns the uri of the saved clip.
  static Future<String> trim({
    required String path,
    required int startMs,
    required int endMs,
    required String name,
    required String kind,
  }) async {
    final r = await _ch.invokeMethod<String>('trim', {
      'path': path,
      'startMs': startMs,
      'endMs': endMs,
      'name': name,
      'kind': kind,
    });
    return r ?? '';
  }

  static Future<bool> canWrite() async => (await _ch.invokeMethod<bool>('canWrite')) ?? false;

  static Future<void> openWriteSettings() => _ch.invokeMethod<void>('openWriteSettings');

  static Future<void> setDefault(String uri, String kind) =>
      _ch.invokeMethod<void>('setDefault', {'uri': uri, 'kind': kind});

  /// Opens the phone's own media volume panel, the one that fades away by
  /// itself. The volume itself is left where it is.
  static Future<void> showVolumePanel() async {
    try {
      await _ch.invokeMethod<void>('volumePanel');
    } catch (_) {
      // No panel on this phone: nothing to show.
    }
  }

  /// Opens the share sheet with the audio files of these songs (media ids).
  static Future<void> shareSongs(List<int> ids) async {
    try {
      await _ch.invokeMethod<void>('shareSongs', {'ids': ids});
    } catch (_) {
      // No share sheet: nothing to do.
    }
  }
}
