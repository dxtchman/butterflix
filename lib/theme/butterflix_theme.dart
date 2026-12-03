import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// How the home screen opens.
enum HeroStyle {
  /// Edge-to-edge backdrop that fades into the page (Cinema).
  fullBleed,

  /// Rounded cards you swipe through, with a frosted caption (Glass).
  carousel,

  /// Rounded banner with a colour wash behind the text (Wave).
  banner,
}

/// Where the main navigation sits on wide screens. Phones always get a
/// bottom bar.
enum NavStyle { topBar, pillBar, rail }

/// Everything that makes one Butterflix theme look and behave differently
/// from another. Screens read it with `context.look`.
@immutable
class ButterflixLook extends ThemeExtension<ButterflixLook> {
  const ButterflixLook({
    required this.id,
    required this.name,
    required this.tagline,
    required this.background,
    required this.surface,
    required this.surfaceHigh,
    required this.text,
    required this.textDim,
    required this.accent,
    required this.onAccent,
    required this.hero,
    required this.nav,
    required this.cardRadius,
    required this.hoverScale,
    required this.landscapeRows,
    required this.titlesOnCards,
    required this.glass,
    required this.glow,
    this.accentGradient,
    this.backgroundGradient,
    this.playButton,
    this.onPlayButton,
  });

  final String id;
  final String name;
  final String tagline;

  final Color background;
  final Color surface;
  final Color surfaceHigh;
  final Color text;
  final Color textDim;
  final Color accent;
  final Color onAccent;

  /// Wave's purple-to-blue sweep, used for buttons and highlights.
  final Gradient? accentGradient;

  /// Glass's deep gradient behind the whole app.
  final Gradient? backgroundGradient;

  /// Main Play button colour when it differs from the accent (Cinema and
  /// Glass use a white button).
  final Color? playButton;
  final Color? onPlayButton;

  final HeroStyle hero;
  final NavStyle nav;
  final double cardRadius;

  /// How much a card grows when hovered or focused.
  final double hoverScale;

  /// Show "recently added" rows as 16:9 tiles instead of posters.
  final bool landscapeRows;

  /// Print the title over the artwork instead of underneath.
  final bool titlesOnCards;

  /// Frosted-glass panels (blur behind bars and captions).
  final bool glass;

  /// Coloured glow around hovered cards.
  final bool glow;

  Color get playColor => playButton ?? accent;
  Color get onPlayColor => onPlayButton ?? onAccent;

  @override
  ButterflixLook copyWith() => this;

  @override
  ButterflixLook lerp(ButterflixLook? other, double t) {
    if (other == null) return this;
    // Colours blend during theme switches; structure flips at the midpoint.
    final base = t < 0.5 ? this : other;
    return ButterflixLook(
      id: base.id,
      name: base.name,
      tagline: base.tagline,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceHigh: Color.lerp(surfaceHigh, other.surfaceHigh, t)!,
      text: Color.lerp(text, other.text, t)!,
      textDim: Color.lerp(textDim, other.textDim, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      accentGradient: base.accentGradient,
      backgroundGradient: base.backgroundGradient,
      playButton: base.playButton,
      onPlayButton: base.onPlayButton,
      hero: base.hero,
      nav: base.nav,
      cardRadius: lerpDouble(cardRadius, other.cardRadius, t)!,
      hoverScale: lerpDouble(hoverScale, other.hoverScale, t)!,
      landscapeRows: base.landscapeRows,
      titlesOnCards: base.titlesOnCards,
      glass: base.glass,
      glow: base.glow,
    );
  }
}

extension LookContext on BuildContext {
  ButterflixLook get look => Theme.of(this).extension<ButterflixLook>()!;

  bool get isWide => MediaQuery.sizeOf(this).width >= 840;
}
