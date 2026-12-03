import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Writes the current startup/playback step to a small file. If the process
/// is killed natively (no Dart error possible), the next launch shows the last
/// step that was written, which tells us where it died.
class Breadcrumb {
  static File? _file;

  /// The step recorded by the previous run, or null.
  static String? previous;

  /// Java crash stack saved by MainActivity, or null.
  static String? previousCrash;

  static const terminal = {'audio-init-done', 'play-done'};

  static Future<void> init() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/last_step.txt');
      if (_file!.existsSync()) previous = _file!.readAsStringSync().trim();
      final crash = File('${dir.path}/last_crash.txt');
      if (crash.existsSync()) {
        final t = crash.readAsStringSync().trim();
        previousCrash = t.length > 1800 ? t.substring(0, 1800) : t;
        crash.deleteSync();
      }
    } catch (_) {
      _file = null;
    }
  }

  /// Synchronous write so the step is on disk before a crash can happen.
  static void mark(String step) {
    try {
      _file?.writeAsStringSync(step, flush: true);
    } catch (_) {}
  }

  static String? get unfinishedStep {
    final p = previous;
    if (p == null || p.isEmpty || terminal.contains(p)) return null;
    return p;
  }
}
