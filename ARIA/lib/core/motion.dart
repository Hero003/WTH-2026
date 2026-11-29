import 'package:flutter/widgets.dart';

/// Strong ease-out for UI entering or responding (Emil Kowalski's curve table).
const easeOutStrong = Cubic(0.23, 1, 0.32, 1);

/// Strong ease-in-out for things moving across the screen.
const easeInOutStrong = Cubic(0.77, 0, 0.175, 1);

const pressDuration = Duration(milliseconds: 120);
const uiDuration = Duration(milliseconds: 200);
const slideDuration = Duration(milliseconds: 220);

/// Android "Remove animations": motion snaps instead of moving.
bool reduceMotion(BuildContext context) => MediaQuery.disableAnimationsOf(context);

Duration motion(BuildContext context, Duration d) => reduceMotion(context) ? Duration.zero : d;
