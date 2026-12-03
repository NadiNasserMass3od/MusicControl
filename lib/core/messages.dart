import 'package:flutter/material.dart';

import 'i18n.dart';

/// Lets code outside a widget (the audio handler) show a message on screen.
final GlobalKey<ScaffoldMessengerState> messengerKey =
    GlobalKey<ScaffoldMessengerState>();

void showGlobalMessage(String text) {
  messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(tr(text)), duration: const Duration(seconds: 10)),
    );
}

/// Key of the app's navigator, for widgets that sit above it (the mini player).
final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
