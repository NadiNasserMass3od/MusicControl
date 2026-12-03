import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/messages.dart';
import 'core/mini_route_watch.dart';
import 'ui/mini_player.dart';
import 'core/settings.dart';
import 'ui/home_page.dart';

class MusicControlApp extends StatelessWidget {
  const MusicControlApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppSettings.themeMode,
      builder: (context, mode, _) => _app(mode),
    );
  }

  Widget _app(String mode) {
    return MaterialApp(
      title: 'مشغل الموسيقى',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messengerKey,
      navigatorKey: navKey,
      navigatorObservers: [MiniRouteWatch()],
      builder: (context, child) => ValueListenableBuilder<bool>(
        valueListenable: MiniRouteWatch.showGlobalMini,
        builder: (context, show, _) {
          final body = child ?? const SizedBox.shrink();
          if (!show) return body;
          final mq = MediaQuery.of(context);
          return Column(
            children: [
              Expanded(
                child: MediaQuery(
                  data: mq.copyWith(
                    padding: mq.padding.copyWith(bottom: 0),
                    viewPadding: mq.viewPadding.copyWith(bottom: 0),
                  ),
                  child: body,
                ),
              ),
              Material(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: const SafeArea(top: false, child: MiniPlayer()),
              ),
            ],
          );
        },
      ),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: switch (mode) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      },
      home: const HomePage(),
    );
  }

  ThemeData _theme(Brightness b) {
    final dark = b == Brightness.dark;
    const seed = Color(0xFF1E88E5);
    final base = ColorScheme.fromSeed(seedColor: seed, brightness: b);
    final scheme = dark
        ? base.copyWith(
            surface: const Color(0xFF0B0F0E),
            surfaceContainerLowest: const Color(0xFF161B19),
            surfaceContainer: const Color(0xFF1B2220),
            surfaceContainerHigh: const Color(0xFF262E2B),
          )
        : base.copyWith(
            surface: const Color(0xFFF2F3F5),
            surfaceContainerLowest: const Color(0xFFFFFFFF),
            surfaceContainer: const Color(0xFFFFFFFF),
            surfaceContainerHigh: const Color(0xFFE9ECF0),
            primary: const Color(0xFF1565C0),
            primaryContainer: const Color(0xFFD6E6FB),
            onPrimaryContainer: const Color(0xFF0B2A52),
          );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 64,
        titleSpacing: 20,
        titleTextStyle: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w800,
          color: scheme.onSurface,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: BoxDecoration(
          color: scheme.primary.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(20),
        ),
        labelColor: scheme.primary,
        unselectedLabelColor: scheme.onSurface.withValues(alpha: 0.7),
        labelStyle: const TextStyle(fontWeight: FontWeight.w700),
        labelPadding: const EdgeInsets.symmetric(horizontal: 18),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primary.withValues(alpha: 0.14),
        height: 68,
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: scheme.onSurface),
        ),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        minVerticalPadding: 8,
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
        subtitleTextStyle: TextStyle(
          fontSize: 13,
          color: scheme.onSurfaceVariant,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
    );
  }
}
