import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/models.dart';
import '../theme/butterflix_theme.dart';

/// Network artwork sized to what is on screen (so a 1920 px backdrop isn't
/// decoded for a 200 px card), fading in when ready and falling back to a
/// drawn placeholder when there is no image.
class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.url,
    required this.label,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.showLabel = true,
  });

  final String? url;
  final String label;
  final BoxFit fit;
  final Alignment alignment;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final placeholder = ArtPlaceholder(label: label, showLabel: showLabel);
        if (url == null) return placeholder;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final w = box.maxWidth.isFinite ? (box.maxWidth * dpr).round() : null;
        return Image.network(
          url!,
          fit: fit,
          alignment: alignment,
          width: double.infinity,
          height: double.infinity,
          cacheWidth: w == null ? null : (w < 64 ? 64 : w),
          filterQuality: FilterQuality.medium,
          frameBuilder: (context, child, frame, sync) => sync
              ? child
              : AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: const Duration(milliseconds: 250),
                  child: child,
                ),
          errorBuilder: (_, _, _) => placeholder,
        );
      },
    );
  }
}

/// Generated artwork: a two-colour gradient picked from the title, with the
/// title printed on it.
class ArtPlaceholder extends StatelessWidget {
  const ArtPlaceholder({super.key, required this.label, this.showLabel = true});

  final String label;
  final bool showLabel;

  static const palettes = [
    [Color(0xFF3B1E6E), Color(0xFF00A4DC)],
    [Color(0xFF6A1B1B), Color(0xFFE2703B)],
    [Color(0xFF0F2027), Color(0xFF2C5364)],
    [Color(0xFF1D4350), Color(0xFFA43931)],
    [Color(0xFF42275A), Color(0xFF734B6D)],
    [Color(0xFF134E5E), Color(0xFF71B280)],
    [Color(0xFF232526), Color(0xFF606C88)],
    [Color(0xFF5C258D), Color(0xFF4389A2)],
    [Color(0xFF8E2DE2), Color(0xFF4A00E0)],
    [Color(0xFFCB356B), Color(0xFFBD3F32)],
  ];

  @override
  Widget build(BuildContext context) {
    final hash = label.codeUnits.fold<int>(7, (h, c) => (h * 31 + c) & 0x7fffffff);
    final colors = palettes[hash % palettes.length];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
      ),
      child: showLabel
          ? Padding(
              padding: const EdgeInsets.all(12),
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Text(
                  label,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16, height: 1.1),
                ),
              ),
            )
          : const SizedBox.expand(),
    );
  }
}

/// Wraps a card so it reacts to mouse hover and keyboard / remote focus the
/// way the current theme wants (grow, lift, glow), and activates on tap,
/// Enter or Space.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, required this.onTap, this.radius});

  final Widget child;
  final VoidCallback onTap;
  final double? radius;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final active = _hover || _focus;
    final radius = BorderRadius.circular(widget.radius ?? look.cardRadius);
    final glowColor = look.accentGradient?.colors.first ?? look.accent;
    return FocusableActionDetector(
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      mouseCursor: SystemMouseCursors.click,
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
      },
      actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap())},
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: active ? look.hoverScale : 1,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                if (active && look.glow)
                  BoxShadow(color: glowColor.withValues(alpha: 0.45), blurRadius: 24, spreadRadius: 1),
                if (active && !look.glow)
                  BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 22, offset: const Offset(0, 10)),
              ],
              border: _focus ? Border.all(color: look.text.withValues(alpha: 0.9), width: 2) : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Thin watched-progress bar used on cards and episode rows.
class ProgressStripe extends StatelessWidget {
  const ProgressStripe({super.key, required this.value, this.height = 3});

  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          Container(color: Colors.white.withValues(alpha: 0.25)),
          FractionallySizedBox(
            widthFactor: value.clamp(0.0, 1.0),
            child: Container(
              decoration: BoxDecoration(
                color: look.accentGradient == null ? look.accent : null,
                gradient: look.accentGradient,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The theme's main call to action: white pill in Glass, white block in
/// Cinema, gradient pill in Wave.
class PlayButton extends StatefulWidget {
  const PlayButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = Icons.play_arrow_rounded,
    this.autofocus = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  /// Take focus when shown, so TV remotes and keyboards start here.
  final bool autofocus;

  @override
  State<PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<PlayButton> {
  final _focus = FocusNode(debugLabel: 'PlayButton');

  @override
  void initState() {
    super.initState();
    // Plain autofocus loses a race when the previous screen's button still
    // holds focus in the frame this appears: claim focus afterwards if
    // nothing has it, so a TV remote always has somewhere to start.
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final current = FocusManager.instance.primaryFocus;
        if (mounted && (current == null || current is FocusScopeNode)) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.label, icon = widget.icon, onPressed = widget.onPressed;
    final look = context.look;
    final radius = BorderRadius.circular(look.cardRadius < 8 ? 4 : 999);
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 26, color: look.accentGradient != null ? Colors.white : look.onPlayColor),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 16,
            color: look.accentGradient != null ? Colors.white : look.onPlayColor,
          ),
        ),
      ],
    );
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: look.accentGradient == null ? look.playColor : null,
          gradient: look.accentGradient,
        ),
        child: InkWell(
          borderRadius: radius,
          focusNode: _focus,
          autofocus: widget.autofocus,
          onTap: onPressed,
          child: Padding(padding: const EdgeInsets.fromLTRB(18, 11, 24, 11), child: content),
        ),
      ),
    );
  }
}

/// Secondary action next to [PlayButton] (More info, Mark watched).
class SoftButton extends StatelessWidget {
  const SoftButton({super.key, required this.label, required this.icon, required this.onPressed});

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final radius = BorderRadius.circular(look.cardRadius < 8 ? 4 : 999);
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: look.id == 'cinema' ? const Color(0x996D6D6E) : Colors.white.withValues(alpha: 0.14),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 11, 20, 11),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 22, color: Colors.white),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: Colors.white),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Blurred translucent panel for Glass; a plain surface elsewhere.
class Frosted extends StatelessWidget {
  const Frosted({super.key, required this.child, this.radius = 18, this.opacity = 0.55});

  final Widget child;
  final double radius;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final shape = BorderRadius.circular(radius);
    // List tiles and buttons inside need their own Material so ink splashes
    // draw above the panel colour.
    final child = Material(type: MaterialType.transparency, child: this.child);
    if (!look.glass) {
      return DecoratedBox(
        decoration: BoxDecoration(color: look.surface.withValues(alpha: 0.95), borderRadius: shape),
        child: child,
      );
    }
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: look.surface.withValues(alpha: opacity),
            borderRadius: shape,
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// App-wide page background (Glass paints a gradient behind everything).
class LookBackground extends StatelessWidget {
  const LookBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    // Its own Material, so list tiles and buttons on full-screen pages draw
    // their ink above the background colour.
    return DecoratedBox(
      decoration: BoxDecoration(color: look.background, gradient: look.backgroundGradient),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

class CenteredMessage extends StatelessWidget {
  const CenteredMessage({super.key, required this.icon, required this.title, this.body, this.action});

  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    // Scrolls when the screen is short (a phone in landscape), so a long
    // message never overflows.
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: look.textDim),
              const SizedBox(height: 16),
              Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
              if (body != null) ...[
                const SizedBox(height: 8),
                Text(
                  body!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: look.textDim),
                ),
              ],
              if (action != null) ...[const SizedBox(height: 20), action!],
            ],
          ),
        ),
      ),
    );
  }
}

String formatRuntime(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  if (h == 0) return '${m}m';
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}

String formatClock(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// "2024 · PG-13 · 1h 58m · ★ 7.9"
String metaLine(MediaItem item) => [
  if (item.year != null) '${item.year}',
  if (item.officialRating != null && item.officialRating!.isNotEmpty) item.officialRating!,
  if (item.runtime != null && item.type != MediaType.series) formatRuntime(item.runtime!),
  if (item.communityRating != null) '★ ${item.communityRating!.toStringAsFixed(1)}',
].join('  ·  ');
