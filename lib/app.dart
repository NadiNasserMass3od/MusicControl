import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/messages.dart';
import 'core/mini_route_watch.dart';
import 'ui/mini_player.dart';
import 'core/settings.dart';
import 'ui/home_page.dart';
import 'ui/widgets.dart' show selection, selectionTick;

class MusicControlApp extends StatelessWidget {
  const MusicControlApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppSettings.language,
      builder: (context, lang, _) => ValueListenableBuilder<String>(
        valueListenable: AppSettings.themeMode,
        builder: (context, mode, _) => ValueListenableBuilder<String>(
          valueListenable: AppSettings.accent,
          builder: (context, accent, _) => _app(mode, lang, accent),
        ),
      ),
    );
  }

  Widget _app(String mode, String lang, String accent) {
    return MaterialApp(
      title: lang == 'en' ? 'Music Player' : 'مشغل الموسيقى',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messengerKey,
      navigatorKey: navKey,
      navigatorObservers: [MiniRouteWatch()],
      builder: (context, child) {
        final body = child ?? const SizedBox.shrink();
        return ValueListenableBuilder<bool>(
          valueListenable: MiniRouteWatch.showGlobalMini,
          builder: (context, showMini, _) => ValueListenableBuilder<int>(
          valueListenable: selectionTick,
          builder: (context, _, __) {
            final show = showMini && !selection.active;
            final mq = MediaQuery.of(context);
            final content = show
                ? MediaQuery(
                    data: mq.copyWith(
                      padding: mq.padding.copyWith(bottom: 0),
                      viewPadding: mq.viewPadding.copyWith(bottom: 0),
                    ),
                    child: body,
                  )
                : body;
            return Column(
              children: [
                Expanded(child: content),
                if (show)
                  Material(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    child: const SafeArea(top: false, child: MiniPlayer()),
                  ),
              ],
            );
          },
          ),
        );
      },
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: _theme(Brightness.light, accent),
      darkTheme: _theme(Brightness.dark, accent),
      themeMode: switch (mode) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      },
      home: const HomePage(),
    );
  }

  ThemeData _theme(Brightness b, String accent) {
    final dark = b == Brightness.dark;
    final main = Color(AppSettings.accentColors[accent] ?? 0xFF1565C0);
    final hsl = HSLColor.fromColor(main);
    final lightMain = hsl.withLightness((hsl.lightness + 0.2).clamp(0.0, 0.8)).toColor();
    final container = HSLColor.fromAHSL(1, hsl.hue, 0.6, 0.90).toColor();
    final onContainer = HSLColor.fromAHSL(1, hsl.hue, 0.7, 0.14).toColor();
    final darkContainer = HSLColor.fromAHSL(1, hsl.hue, 0.35, 0.16).toColor();
    final base = ColorScheme.fromSeed(seedColor: main, brightness: b);
    final scheme = dark
        ? base.copyWith(
            surface: const Color(0xFF000000),
            surfaceContainerLowest: const Color(0xFF141416),
            surfaceContainer: const Color(0xFF18181A),
            surfaceContainerHigh: const Color(0xFF2C2C2F),
            primary: lightMain,
            primaryContainer: darkContainer,
            onPrimaryContainer: const Color(0xFFFFFFFF),
            onSurfaceVariant: const Color(0xFF9A9AA0),
          )
        : base.copyWith(
            surface: const Color(0xFFF2F3F5),
            surfaceContainerLowest: const Color(0xFFFFFFFF),
            surfaceContainer: const Color(0xFFFFFFFF),
            surfaceContainerHigh: const Color(0xFFE9ECF0),
            primary: main,
            primaryContainer: container,
            onPrimaryContainer: onContainer,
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
        toolbarHeight: 56,
        titleSpacing: 16,
        titleTextStyle: TextStyle(
          fontSize: 21,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.label,
        indicator: const BoxDecoration(),
        labelColor: scheme.onSurface,
        unselectedLabelColor: scheme.onSurfaceVariant,
        labelStyle: const TextStyle(fontWeight: FontWeight.w700),
        labelPadding: const EdgeInsets.symmetric(horizontal: 18),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
        floatingLabelStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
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
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
        subtitleTextStyle: TextStyle(
          fontSize: 12.5,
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        backgroundColor: scheme.surfaceContainerHigh,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: TextStyle(fontSize: 15, color: scheme.onSurface),
      ),
    );
  }
}
