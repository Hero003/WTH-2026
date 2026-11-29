import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../format.dart';
import '../motion.dart';
import 'clay_tokens.dart';

/// Press feedback for anything tappable on clay: sinks to 0.97 on touch-down,
/// springs back on release (120 ms strong ease-out; instant with reduced motion).
class ClayPressable extends StatefulWidget {
  const ClayPressable({super.key, required this.onTap, required this.builder, this.borderRadius});

  final VoidCallback? onTap;
  final BorderRadius? borderRadius;

  /// [pressed] lets the child sink its shadow while held.
  final Widget Function(BuildContext context, bool pressed) builder;

  @override
  State<ClayPressable> createState() => _ClayPressableState();
}

class _ClayPressableState extends State<ClayPressable> {
  var _pressed = false;

  // Pointer-down, not InkWell highlight: inside a scroll view the highlight waits for the
  // press timeout, so a quick tap would never visibly sink.
  void _set(bool v) {
    if (_pressed != v) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _pressed && !reduceMotion(context) ? 0.97 : 1,
        duration: pressDuration,
        curve: easeOutStrong,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: widget.borderRadius,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            child: widget.builder(context, _pressed),
          ),
        ),
      ),
    );
  }
}

/// Press feedback for an existing button: sinks on pointer-down, before the tap even
/// resolves, without touching the button's own gesture handling.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child});

  final Widget child;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  var _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _set(true),
        onPointerUp: (_) => _set(false),
        onPointerCancel: (_) => _set(false),
        child: AnimatedScale(
          scale: _down && !reduceMotion(context) ? 0.97 : 1,
          duration: pressDuration,
          curve: easeOutStrong,
          child: widget.child,
        ),
      );
}

/// Raised clay surface. [ring] draws the signature mint ring for whatever is primary right now.
class ClayCard extends StatelessWidget {
  const ClayCard({
    super.key,
    required this.child,
    this.level = 2,
    this.padding = const EdgeInsets.all(20),
    this.ring = false,
    this.onTap,
    this.radius = Clay.rLg,
  });

  final Widget child;
  final int level;
  final EdgeInsetsGeometry padding;
  final bool ring;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = Clay.of(context);
    final shape = BorderRadius.circular(radius);
    Widget box(bool pressed) => AnimatedContainer(
          duration: motion(context, pressDuration),
          curve: easeOutStrong,
          padding: padding,
          decoration: BoxDecoration(
            color: c.surface,
            gradient: c.convex(),
            borderRadius: shape,
            border: ring ? Border.all(color: c.mintGlow, width: 2) : null,
            boxShadow: [...c.raised(pressed ? level - 1 : level), if (ring) ...c.glow()],
          ),
          child: child,
        );
    if (onTap == null) return box(false);
    return ClayPressable(onTap: onTap, borderRadius: shape, builder: (context, pressed) => box(pressed));
  }
}

enum ClayTone { success, warning, error }

/// Filled pill alert from the style guide: mint success, butter warning, coral error.
class ClayAlert extends StatelessWidget {
  const ClayAlert({super.key, required this.tone, required this.text});

  final ClayTone tone;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = Clay.of(context);
    final (bg, fg, icon) = switch (tone) {
      ClayTone.success => (c.softMint, c.onSoftMint, PhosphorIconsRegular.checkCircle),
      ClayTone.warning => (c.warning, c.onWarning, PhosphorIconsRegular.warning),
      ClayTone.error => (c.error, c.onError, PhosphorIconsRegular.warningCircle),
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(Clay.pill),
          boxShadow: c.raised(1),
        ),
        child: Row(children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(color: fg, fontFeatures: tabular)),
          ),
        ]),
      ),
    );
  }
}

/// Pill segmented control: a mint pill slides to the selected option.
class ClayTabs<T> extends StatelessWidget {
  const ClayTabs({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = Clay.of(context);
    final text = Theme.of(context).textTheme.labelLarge;
    final index = options.indexWhere((o) => o.$1 == selected).clamp(0, options.length - 1);
    return Container(
      height: 52,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(gradient: c.well(), borderRadius: BorderRadius.circular(Clay.pill)),
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth / options.length;
        return Stack(children: [
          AnimatedPositioned(
            duration: motion(context, slideDuration),
            curve: easeInOutStrong,
            left: index * w,
            top: 0,
            bottom: 0,
            width: w,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.mint,
                borderRadius: BorderRadius.circular(Clay.pill),
                boxShadow: [...c.raised(1), ...c.glow()],
              ),
            ),
          ),
          Row(children: [
            for (final (value, label) in options)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: value == selected,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(Clay.pill),
                    splashFactory: NoSplash.splashFactory,
                    highlightColor: Colors.transparent,
                    onTap: () => onChanged(value),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: AnimatedDefaultTextStyle(
                            duration: motion(context, uiDuration),
                            style: text!.copyWith(color: value == selected ? c.onMint : c.muted),
                            child: Text(label, maxLines: 1),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ]);
      }),
    );
  }
}

/// Small label-over-value figure, e.g. today's min heart rate.
class ClayStat extends StatelessWidget {
  const ClayStat({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = Clay.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.textTheme.labelMedium?.copyWith(color: c.muted)),
        const SizedBox(height: 2),
        Text(value, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular)),
      ],
    );
  }
}

/// Icon in a pressed-in clay well; [mint] fills it for the primary item.
class ClayIcon extends StatelessWidget {
  const ClayIcon(this.icon, {super.key, this.mint = false, this.size = 44});

  final IconData icon;
  final bool mint;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = Clay.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: mint ? c.softMint : null,
        gradient: mint ? null : c.well(),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: size * 0.5, color: mint ? c.onSoftMint : c.muted),
    );
  }
}

/// Section label above a group of cards.
class ClaySectionLabel extends StatelessWidget {
  const ClaySectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 24, 8, 10),
        child: Text(text,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Clay.of(context).muted)),
      );
}

/// Icon badge for the full-screen alarm red: a raised, frosted clay disc.
class UrgentBadge extends StatelessWidget {
  const UrgentBadge(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        width: 104,
        height: 104,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: 0.16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 1.5),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 24, offset: const Offset(0, 10))],
        ),
        child: Icon(icon, size: 52, color: Colors.white),
      );
}

/// Clay pill buttons on the alarm red: the main action raised in white, the way out outlined.
ButtonStyle urgentFilled(Clay c, TextTheme text) => FilledButton.styleFrom(
      backgroundColor: Colors.white,
      foregroundColor: c.alarm,
      minimumSize: const Size.fromHeight(64),
      elevation: 6,
      shadowColor: Colors.black.withValues(alpha: 0.35),
      textStyle: text.labelLarge?.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
    );

ButtonStyle urgentOutlined() => OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      side: BorderSide(color: Colors.white.withValues(alpha: 0.7), width: 1.5),
      minimumSize: const Size.fromHeight(56),
    );

/// Full-height column that still scrolls when large text would overflow it.
class FillScroll extends StatelessWidget {
  const FillScroll({super.key, required this.children, this.padding = const EdgeInsets.all(24)});

  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          padding: padding,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight - padding.vertical),
            child: IntrinsicHeight(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
        ),
      );
}

/// A ring that drains with a countdown; [remaining] steps once a second and the ring
/// tweens linearly between steps, so it drains continuously.
class CountdownRing extends StatelessWidget {
  const CountdownRing({
    super.key,
    required this.total,
    required this.remaining,
    required this.color,
    required this.trackColor,
    this.size = 128,
    required this.child,
  });

  final int total;
  final int remaining;
  final Color color;
  final Color trackColor;
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: (remaining / total).clamp(0, 1)),
      duration: motion(context, const Duration(seconds: 1)),
      curve: Curves.linear,
      builder: (context, value, _) => SizedBox(
        width: size,
        height: size,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: value,
              strokeWidth: 8,
              strokeCap: StrokeCap.round,
              color: color,
              backgroundColor: trackColor,
            ),
          ),
          child,
        ]),
      ),
    );
  }
}
