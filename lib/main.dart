import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

import 'package:audio_service/audio_service.dart';

import 'app.dart';
import 'audio/audio_handler.dart';
import 'data/database.dart';
import 'ui/error_screen.dart';

late final AppDatabase db;
late final MusicHandler audioHandler;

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
    try {
      audioHandler = await AudioService.init(
        builder: () => MusicHandler(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.nadi.music_control.audio',
          androidNotificationChannelName: 'تشغيل الموسيقى',
          androidNotificationIcon: 'drawable/ic_notification',
          androidNotificationOngoing: false,
          androidStopForegroundOnPause: false,
        ),
      );
    } catch (e, s) {
      reportFatal(e, s, 'تشغيل خدمة الصوت');
      return;
    }
    runApp(const MusicControlApp());
  }, (e, s) => reportFatal(e, s, 'Zone'));
}
