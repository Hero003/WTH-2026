import 'package:flutter/material.dart';

/// Soft-clay design tokens: the team style guide's world (UI .png) in the team's
/// dull cream: mint primary, butter warning, coral error, paired highlight/shadow depth.
/// Light only, by the team's choice.
@immutable
class Clay extends ThemeExtension<Clay> {
  const Clay({
    required this.ground,
    required this.surface,
    required this.sunken,
    required this.mint,
    required this.onMint,
    required this.softMint,
    required this.onSoftMint,
    required this.mintStrong,
    required this.mintInk,
    required this.mintGlow,
    required this.border,
    required this.ink,
    required this.muted,
    required this.warning,
    required this.onWarning,
    required this.error,
    required this.onError,
    required this.alarm,
    required this.limit,
    required this.amber,
    required this.highlight,
    required this.shadow,
  });

  /// Page background.
  final Color ground;

  /// Raised clay (cards, bars, sheets).
  final Color surface;

  /// Pressed-in wells (inputs, tab tracks, icon blobs).
  final Color sunken;

  /// Primary fill (buttons, selected tab, nav indicator); text on it is [onMint].
  final Color mint;
  final Color onMint;

  /// Soft calm/success fills (icon wells, Live chip, success alerts); text on it is [onSoftMint].
  final Color softMint;
  final Color onSoftMint;

  /// Chart lines and graphics on clay (≥3:1).
  final Color mintStrong;

  /// Accent text on clay (≥4.5:1).
  final Color mintInk;

  /// Focus / "primary right now" ring.
  final Color mintGlow;
  final Color border;
  final Color ink;
  final Color muted;
  final Color warning;
  final Color onWarning;
  final Color error;
  final Color onError;

  /// Full-screen alarm red; white text on it.
  final Color alarm;

  /// Alarm-limit lines on charts (at least 3:1 on surface).
  final Color limit;

  /// Temperature series.
  final Color amber;
  final Color highlight;
  final Color shadow;

  static const rSm = 12.0;
  static const rMd = 20.0;
  static const rLg = 28.0;
  static const pill = 999.0;

  /// Team palette: dull cream clay with dull teal, nothing saturated. Text pairings all 4.5:1 or better:
  /// ink 7.3-9.3, muted 5.1-6.5, teal ink 5.1-6.4, white on teal 4.9, ink on soft teal 7.2,
  /// alert text 7.3 / 6.1, white on alarm 5.3.
  static const light = Clay(
    ground: Color(0xFFCFC6B3),
    surface: Color(0xFFD8D0BF),
    sunken: Color(0xFFC3B9A4),
    mint: Color(0xFF4B7A70),
    onMint: Color(0xFFFFFFFF),
    softMint: Color(0xFFA6BFB6),
    onSoftMint: Color(0xFF2A2B2A),
    mintStrong: Color(0xFF4B7A70),
    mintInk: Color(0xFF244A43),
    mintGlow: Color(0xFF6E968D),
    border: Color(0xFF7B6F59),
    ink: Color(0xFF2A2B2A),
    muted: Color(0xFF48423A),
    warning: Color(0xFFE3CF94),
    onWarning: Color(0xFF473A0C),
    error: Color(0xFFE1918F),
    onError: Color(0xFF4A1715),
    alarm: Color(0xFFB8463F),
    limit: Color(0xFF9C2F28),
    amber: Color(0xFF8A5A16),
    highlight: Color(0xFFE6E0D3),
    shadow: Color(0xFFA2957B),
  );

  static Clay of(BuildContext context) => Theme.of(context).extension<Clay>()!;

  /// Raised clay depth, levels 0–5: light catching the top-left edge, soft shadow falling bottom-right.
  List<BoxShadow> raised(int level) {
    if (level <= 0) return const [];
    final offset = 1.5 + level * 1.5;
    final blur = 4.0 + level * 5;
    return [
      BoxShadow(
        color: shadow.withValues(alpha: (0.3 + level * 0.07).clamp(0, 0.8)),
        offset: Offset(offset * 0.5, offset),
        blurRadius: blur,
      ),
      BoxShadow(color: highlight, offset: Offset(-offset * 0.5, -offset * 0.5), blurRadius: blur * 0.7),
    ];
  }

  /// Convex face of raised clay: light catches the top-left.
  Gradient convex() => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color.alphaBlend(highlight.withValues(alpha: 0.45), surface), surface],
        stops: const [0, 0.6],
      );

  /// Pressed-in well (tab track, icon wells, chips): shadow pools top-left, light rims bottom-right.
  Gradient well() => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.alphaBlend(shadow.withValues(alpha: 0.55), sunken),
          sunken,
          Color.alphaBlend(highlight.withValues(alpha: 0.5), sunken),
        ],
        stops: const [0, 0.45, 1],
      );

  /// The signature mint ring around whatever is primary or selected right now.
  List<BoxShadow> glow() =>
      [BoxShadow(color: mintGlow.withValues(alpha: 0.55), blurRadius: 18, spreadRadius: 1, offset: const Offset(0, 2))];

  @override
  Clay copyWith() => this;

  @override
  Clay lerp(Clay? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return Clay(
      ground: l(ground, other.ground),
      surface: l(surface, other.surface),
      sunken: l(sunken, other.sunken),
      mint: l(mint, other.mint),
      onMint: l(onMint, other.onMint),
      softMint: l(softMint, other.softMint),
      onSoftMint: l(onSoftMint, other.onSoftMint),
      mintStrong: l(mintStrong, other.mintStrong),
      mintInk: l(mintInk, other.mintInk),
      mintGlow: l(mintGlow, other.mintGlow),
      border: l(border, other.border),
      ink: l(ink, other.ink),
      muted: l(muted, other.muted),
      warning: l(warning, other.warning),
      onWarning: l(onWarning, other.onWarning),
      error: l(error, other.error),
      onError: l(onError, other.onError),
      alarm: l(alarm, other.alarm),
      limit: l(limit, other.limit),
      amber: l(amber, other.amber),
      highlight: l(highlight, other.highlight),
      shadow: l(shadow, other.shadow),
    );
  }
}
