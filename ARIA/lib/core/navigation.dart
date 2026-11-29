import 'package:flutter/material.dart';

/// Global keys so device events can show snackbars and full-screen alerts from any tab.
final navigatorKey = GlobalKey<NavigatorState>();
final messengerKey = GlobalKey<ScaffoldMessengerState>();

void showSnack(String message, {SnackBarAction? action}) {
  messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), action: action));
}
