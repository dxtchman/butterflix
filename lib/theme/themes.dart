import 'package:material_ui/material_ui.dart';

import 'butterflix_theme.dart';

/// Cinema: black, bold and full-bleed, with a red accent and tight rows of
/// 16:9 tiles that grow on hover.
const cinema = ButterflixLook(
  id: 'cinema',
  name: 'Cinema',
  tagline: 'Big artwork, bold type, black stage',
  background: Color(0xFF0B0B0B),
  surface: Color(0xFF181818),
  surfaceHigh: Color(0xFF2A2A2A),
  text: Color(0xFFFFFFFF),
  textDim: Color(0xFFB3B3B3),
  accent: Color(0xFFE23B3B),
  onAccent: Color(0xFFFFFFFF),
  playButton: Color(0xFFFFFFFF),
  onPlayButton: Color(0xFF000000),
  hero: HeroStyle.fullBleed,
  nav: NavStyle.topBar,
  cardRadius: 4,
  hoverScale: 1.08,
  landscapeRows: true,
  titlesOnCards: true,
  glass: false,
  glow: false,
);

/// Glass: calm, rounded and frosted, with soft shadows, wide shelves and a
/// floating tab bar.
const glass = ButterflixLook(
  id: 'glass',
  name: 'Glass',
  tagline: 'Frosted panels, soft depth, quiet motion',
  background: Color(0xFF101217),
  surface: Color(0xFF1C1F27),
  surfaceHigh: Color(0xFF2A2E39),
  text: Color(0xFFF5F5F7),
  textDim: Color(0xFFA1A1AA),
  accent: Color(0xFFF5F5F7),
  onAccent: Color(0xFF111111),
  backgroundGradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF1B1F2A), Color(0xFF0E1015), Color(0xFF0A0B0E)],
    stops: [0, 0.55, 1],
  ),
  hero: HeroStyle.carousel,
  nav: NavStyle.pillBar,
  cardRadius: 14,
  hoverScale: 1.05,
  landscapeRows: true,
  titlesOnCards: false,
  glass: true,
  glow: false,
);

/// Wave: Jellywave's colours. Near-black with the purple-to-Jellyfin-blue
/// sweep on buttons and highlights, rounded posters that glow on hover.
const wave = ButterflixLook(
  id: 'wave',
  name: 'Wave',
  tagline: 'Jellywave colours, gradients and glow',
  background: Color(0xFF0E0F14),
  surface: Color(0xFF171922),
  surfaceHigh: Color(0xFF20232E),
  text: Color(0xFFF1F1F5),
  textDim: Color(0xFF9A9DAE),
  accent: Color(0xFFB66CF0),
  onAccent: Color(0xFFFFFFFF),
  accentGradient: LinearGradient(colors: [Color(0xFFB66CF0), Color(0xFF00A4DC)]),
  hero: HeroStyle.banner,
  nav: NavStyle.rail,
  cardRadius: 16,
  hoverScale: 1.04,
  landscapeRows: false,
  titlesOnCards: false,
  glass: false,
  glow: true,
);

const allLooks = [cinema, glass, wave];

ButterflixLook lookById(String id) => allLooks.firstWhere((l) => l.id == id, orElse: () => cinema);

ThemeData buildTheme(ButterflixLook look) {
  final scheme = ColorScheme.dark(
    primary: look.accent,
    onPrimary: look.onAccent,
    secondary: look.accentGradient?.colors.last ?? look.accent,
    surface: look.surface,
    onSurface: look.text,
    surfaceContainerHighest: look.surfaceHigh,
    onSurfaceVariant: look.textDim,
    error: const Color(0xFFFF6B6B),
  );

  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: look.backgroundGradient != null ? Colors.transparent : look.background,
    canvasColor: look.background,
    splashFactory: InkSparkle.splashFactory,
  );

  // Cinema: heavy and tight. Glass: lighter, roomier. Wave: rounded and bold.
  final (headWeight, letter) = switch (look.id) {
    'cinema' => (FontWeight.w800, -0.5),
    'glass' => (FontWeight.w600, -0.2),
    _ => (FontWeight.w700, 0.0),
  };
  final text = base.textTheme
      .apply(bodyColor: look.text, displayColor: look.text)
      .copyWith(
        displaySmall: base.textTheme.displaySmall?.copyWith(
          fontWeight: headWeight,
          letterSpacing: letter,
          color: look.text,
        ),
        headlineMedium: base.textTheme.headlineMedium?.copyWith(
          fontWeight: headWeight,
          letterSpacing: letter,
          color: look.text,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontWeight: headWeight,
          letterSpacing: letter,
          color: look.text,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, color: look.text),
      );

  final radius = BorderRadius.circular(look.cardRadius < 8 ? 4 : 999);

  return base.copyWith(
    textTheme: text,
    extensions: [look],
    appBarTheme: AppBarTheme(backgroundColor: Colors.transparent, foregroundColor: look.text, elevation: 0),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: look.surface.withValues(alpha: look.glass ? 0.75 : 0.97),
      indicatorColor: look.accent.withValues(alpha: look.id == 'glass' ? 0.16 : 0.22),
      labelTextStyle: WidgetStatePropertyAll(TextStyle(color: look.text, fontSize: 12)),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? look.text : look.textDim),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: look.surface,
      indicatorColor: look.accent.withValues(alpha: 0.22),
      selectedIconTheme: IconThemeData(color: look.text),
      unselectedIconTheme: IconThemeData(color: look.textDim),
      selectedLabelTextStyle: TextStyle(color: look.text, fontWeight: FontWeight.w600),
      unselectedLabelTextStyle: TextStyle(color: look.textDim),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: look.accent,
        foregroundColor: look.onAccent,
        shape: RoundedRectangleBorder(borderRadius: radius),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: look.text,
        side: BorderSide(color: look.textDim.withValues(alpha: 0.5)),
        shape: RoundedRectangleBorder(borderRadius: radius),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: look.surface,
      selectedColor: look.accent.withValues(alpha: 0.25),
      side: BorderSide(color: look.surfaceHigh),
      labelStyle: TextStyle(color: look.text),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(look.cardRadius < 8 ? 4 : 999)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: look.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(look.cardRadius < 8 ? 4 : 12),
        borderSide: BorderSide(color: look.surfaceHigh),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(look.cardRadius < 8 ? 4 : 12),
        borderSide: BorderSide(color: look.surfaceHigh),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(look.cardRadius < 8 ? 4 : 12),
        borderSide: BorderSide(color: look.accentGradient?.colors.first ?? look.accent, width: 1.5),
      ),
    ),
    dialogTheme: DialogThemeData(backgroundColor: look.surface),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: look.surface),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: look.surfaceHigh,
      contentTextStyle: TextStyle(color: look.text),
      behavior: SnackBarBehavior.floating,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: look.accentGradient?.colors.first ?? look.accent),
  );
}
