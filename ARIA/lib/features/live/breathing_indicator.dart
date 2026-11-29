import 'package:flutter/material.dart';

import '../../core/clay/clay_tokens.dart';

/// Dot that swells once per breath at the live rate. Holds still (colour only)
/// when breathing stops or the system asks for reduced motion.
class BreathingIndicator extends StatefulWidget {
  const BreathingIndicator({super.key, required this.breathing, required this.rate});

  final bool breathing;
  final double rate;

  @override
  State<BreathingIndicator> createState() => _BreathingIndicatorState();
}

class _BreathingIndicatorState extends State<BreathingIndicator> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, value: 1);
  late final _scale = Tween(begin: 0.8, end: 1.0).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut));
  int _halfBreathMs = 0;

  @override
  Widget build(BuildContext context) {
    final ms = 30000 ~/ widget.rate.clamp(10, 90); // half a breath each way
    if (!widget.breathing || MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating || (ms - _halfBreathMs).abs() > _halfBreathMs ~/ 10) {
      // Only retime on a >10% rate change; restarting every reading would make the pulse stutter.
      _halfBreathMs = ms;
      _c.repeat(reverse: true, period: Duration(milliseconds: ms));
    }
    final c = Clay.of(context);
    final color = widget.breathing ? c.mintStrong : c.alarm;
    return ScaleTransition(
      scale: _scale,
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 10, offset: const Offset(0, 2))],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }
}
