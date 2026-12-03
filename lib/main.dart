import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:audio_service/audio_service.dart';

import 'app.dart';
import 'audio/audio_handler.dart';
import 'data/database.dart';
import 'core/breadcrumb.dart';
import 'core/i18n.dart';
import 'core/settings.dart';
import 'ui/error_screen.dart';

late final AppDatabase db;
late final MusicHandler audioHandler;

/// True once the audio service is up. Player widgets wait for it.
final ValueNotifier<bool> audioReady = ValueNotifier<bool>(false);

/// Arabic text shown in the app when the audio service failed to start.
final ValueNotifier<String?> audioError = ValueNotifier<String?>(null);

Future<void>? _audioInit;

/// Starts the audio service once. Safe to call again after a failure.
Future<void> ensureAudio() {
  return _audioInit ??= _initAudio().catchError((Object e, StackTrace s) {
    _audioInit = null;
    audioError.value = tr('تعذر تشغيل خدمة الصوت: $e');
    throw e;
  });
}

Future<void> _initAudio() async {
  Breadcrumb.mark('audio-init-begin');
  audioHandler = await AudioService.init(
    builder: () => MusicHandler(db),
    config: AudioServiceConfig(
      androidNotificationChannelId: 'com.nadi.music_control.audio',
      androidNotificationChannelName: tr('تشغيل الموسيقى'),
      androidNotificationIcon: 'drawable/ic_stat_music',
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: false,
    ),
  );
  audioError.value = null;
  audioReady.value = true;
  Breadcrumb.mark('audio-init-done');
  unawaited(audioHandler.restoreLast());
}

bool _showingError = false;

/// Replaces the whole app with the error screen (first error only).
void reportFatal(Object error, StackTrace? stack, [String where = '']) {
  if (_showingError) return;
  _showingError = true;
  final text = StringBuffer();
  if (where.isNotEmpty) text.writeln(tr('المرحلة: $where'));
  text.writeln(error);
  text.writeln();
  text.writeln(stack ?? StackTrace.current);
  runApp(ErrorApp(details: text.toString()));
}

Future<void> main() async {
  await runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    // Portrait everywhere: the phone must not rotate the app.
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
    await Breadcrumb.init();
    Breadcrumb.mark('start');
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
      Breadcrumb.mark('db-open');
    } catch (e, s) {
      reportFatal(e, s, tr('فتح قاعدة البيانات'));
      return;
    }
    await AppSettings.load();
    runApp(const MusicControlApp());
    Breadcrumb.mark('ui-up');
    // The audio service starts after the UI is up, so a problem there can
    // never block the app. Failures show as a message in the app.
    Future<void>.delayed(const Duration(milliseconds: 800), () {
      ensureAudio().catchError((Object _) {});
    });
  }, (e, s) => reportFatal(e, s, 'Zone'));
}
