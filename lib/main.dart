import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

import 'app.dart';
import 'data/database.dart';
import 'ui/error_screen.dart';

late final AppDatabase db;

bool _showingError = false;

/// Replaces the whole app with the error screen (first error only).
void reportFatal(Object error, StackTrace? stack, [String where = '']) {
  if (_showingError) return;
  _showingError = true;
  final text = StringBuffer();
  if (where.isNotEmpty) text.writeln('المرحلة: $where');
  text.writeln(error);
  text.writeln();
  text.writeln(stack ?? StackTrace.current);
  runApp(ErrorApp(details: text.toString()));
}

Future<void> main() async {
  await runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (d) => reportFatal(d.exception, d.stack, 'Flutter');
    PlatformDispatcher.instance.onError = (e, s) {
      reportFatal(e, s, 'Platform');
      return true;
    };
    try {
      db = AppDatabase();
      // Open the database now so a missing native library or a bad schema
      // is reported here, not later.
      await db.select(db.songs).get();
      await db.searchSongIds('"a"*');
    } catch (e, s) {
      reportFatal(e, s, 'فتح قاعدة البيانات');
      return;
    }
    runApp(const MusicControlApp());
  }, (e, s) => reportFatal(e, s, 'Zone'));
}
