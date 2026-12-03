import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../theme/butterflix_theme.dart';
import 'cards.dart';
import 'common.dart';
import 'details_screen.dart';
import 'player_screen.dart';

/// The top of the home screen. Each theme gets its own layout; all three
/// rotate through the featured items.
class HomeHero extends StatefulWidget {
  const HomeHero({super.key, required this.items, required this.topInset, required this.sidePadding});

  final List<MediaItem> items;
  final double topInset;
  final double sidePadding;

  @override
  State<HomeHero> createState() => _HomeHeroState();
}

class _HomeHeroState extends State<HomeHero> {
  int _index = 0;
  Timer? _timer;
  PageController? _pages;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 9), (_) => _advance());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pages?.dispose();
    super.dispose();
  }

  void _advance() {
    if (!mounted || widget.items.length < 2) return;
    final next = (_index + 1) % widget.items.length;
    if (_pages?.hasClients ?? false) {
      _pages!.animateToPage(next, duration: const Duration(milliseconds: 600), curve: Curves.easeInOutCubic);
    } else {
      setState(() => _index = next);
    }
  }

  void _select(int i) {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 9), (_) => _advance());
    setState(() => _index = i);
  }

  void _play(MediaItem item) =>
      item.isPlayable ? playItem(context, item, start: item.resumePosition) : openItem(context, item);

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return SizedBox(height: widget.topInset + 16);
    final look = context.look;
    return switch (look.hero) {
      HeroStyle.fullBleed => _fullBleed(context),
      HeroStyle.carousel => _carousel(context),
      HeroStyle.banner => _banner(context),
    };
  }

  // Cinema: backdrop to the edges, fading into black at the bottom and left.
  Widget _fullBleed(BuildContext context) {
    final look = context.look;
    final size = MediaQuery.sizeOf(context);
    final item = widget.items[_index % widget.items.length];
    final height = (size.width * (context.isWide ? 0.5 : 1.15)).clamp(420.0, size.height * 0.82);
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 700),
            child: Artwork(
              key: ValueKey(item.key),
              url: item.backdropUrl ?? item.posterUrl,
              label: item.title,
              showLabel: false,
              alignment: Alignment.topCenter,
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black.withValues(alpha: 0.55), Colors.transparent, look.background],
                stops: const [0, 0.35, 1],
              ),
            ),
          ),
          if (context.isWide)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.black.withValues(alpha: 0.75), Colors.transparent],
                  stops: const [0, 0.6],
                ),
              ),
            ),
          Positioned(
            left: widget.sidePadding,
            bottom: context.isWide ? 56 : 28,
            width: (size.width - widget.sidePadding * 2).clamp(0.0, 560.0),
            child: _leftSwitcher(_HeroText(key: ValueKey(item.key), item: item, onPlay: () => _play(item), big: true)),
          ),
        ],
      ),
    );
  }

  // Glass: swipeable rounded cards with a frosted caption.
  Widget _carousel(BuildContext context) {
    final look = context.look;
    final wide = context.isWide;
    final size = MediaQuery.sizeOf(context);
    final fraction = wide ? 0.84 : 0.9;
    final cardHeight = (size.width * fraction * (wide ? 0.42 : 0.9)).clamp(300.0, 620.0);
    _pages ??= PageController(viewportFraction: fraction, initialPage: _index);
    return Padding(
      padding: EdgeInsets.only(top: widget.topInset + 12),
      child: Column(
        children: [
          SizedBox(
            height: cardHeight,
            child: PageView.builder(
              controller: _pages,
              itemCount: widget.items.length,
              onPageChanged: _select,
              itemBuilder: (context, i) {
                final item = widget.items[i];
                return AnimatedPadding(
                  duration: const Duration(milliseconds: 300),
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: i == _index ? 0 : 14),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 30,
                          offset: const Offset(0, 16),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Artwork(url: item.backdropUrl ?? item.posterUrl, label: item.title, showLabel: false),
                          Positioned(
                            left: 18,
                            bottom: 18,
                            right: wide ? null : 18,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 480),
                              child: Frosted(
                                radius: 18,
                                child: Padding(
                                  padding: const EdgeInsets.all(18),
                                  child: _HeroText(item: item, onPlay: () => _play(item), big: false),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.items.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _index ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == _index ? look.text : look.textDim.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // Wave: rounded banner, artwork on the right, colour wash on the left.
  Widget _banner(BuildContext context) {
    final look = context.look;
    final wide = context.isWide;
    final item = widget.items[_index % widget.items.length];
    final colors = look.accentGradient?.colors ?? [look.accent, look.accent];
    return Padding(
      padding: EdgeInsets.fromLTRB(widget.sidePadding, widget.topInset + 16, widget.sidePadding, 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          height: wide ? 380 : 440,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 700),
                child: Artwork(
                  key: ValueKey(item.key),
                  url: item.backdropUrl ?? item.posterUrl,
                  label: item.title,
                  showLabel: false,
                  alignment: Alignment.centerRight,
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: wide ? Alignment.centerLeft : Alignment.bottomCenter,
                    end: wide ? Alignment.centerRight : Alignment.topCenter,
                    colors: [
                      Color.lerp(colors.first, Colors.black, 0.55)!.withValues(alpha: 0.97),
                      Color.lerp(colors.first, Colors.black, 0.35)!.withValues(alpha: 0.75),
                      colors.last.withValues(alpha: 0.08),
                    ],
                    stops: const [0, 0.45, 1],
                  ),
                ),
              ),
              Positioned(
                left: 28,
                right: 28,
                bottom: 28,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: _leftSwitcher(
                          _HeroText(key: ValueKey(item.key), item: item, onPlay: () => _play(item), big: true),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 18,
                right: 18,
                child: Row(
                  children: [
                    for (var i = 0; i < widget.items.length; i++)
                      GestureDetector(
                        onTap: () => _select(i),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          margin: const EdgeInsets.only(left: 6),
                          width: i == _index ? 22 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            gradient: i == _index ? look.accentGradient : null,
                            color: i == _index ? null : Colors.white.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cross-fade that keeps text pinned to the bottom-left instead of the
/// default centring.
Widget _leftSwitcher(Widget child) => AnimatedSwitcher(
  duration: const Duration(milliseconds: 500),
  layoutBuilder: (current, previous) => Stack(alignment: Alignment.bottomLeft, children: [...previous, ?current]),
  child: child,
);

class _HeroText extends StatelessWidget {
  const _HeroText({super.key, required this.item, required this.onPlay, required this.big});

  final MediaItem item;
  final VoidCallback onPlay;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final wide = context.isWide;
    final titleSize = big ? (wide ? 46.0 : 34.0) : (wide ? 30.0 : 24.0);
    final resume = item.progress != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // "Top pick for you": a gradient pill in Wave, an accent label in
        // Cinema, a quiet caption in Glass.
        if (look.accentGradient != null)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(gradient: look.accentGradient, borderRadius: BorderRadius.circular(999)),
            child: const Text(
              'TOP PICK FOR YOU',
              style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.auto_awesome, size: 15, color: look.id == 'cinema' ? look.accent : look.textDim),
                const SizedBox(width: 6),
                Text(
                  look.id == 'cinema' ? 'TOP PICK FOR YOU' : 'Top pick for you',
                  style: TextStyle(
                    color: look.id == 'cinema' ? Colors.white : look.textDim,
                    fontSize: look.id == 'cinema' ? 12 : 14,
                    fontWeight: look.id == 'cinema' ? FontWeight.w800 : FontWeight.w500,
                    letterSpacing: look.id == 'cinema' ? 1.4 : 0,
                  ),
                ),
                if (item.alsoOn.isNotEmpty) ...[const SizedBox(width: 10), ServersBadge(count: item.alsoOn.length + 1)],
              ],
            ),
          ),
        if (item.logoUrl != null)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: big ? 120 : 80, maxWidth: big ? 420 : 300),
            child: Image.network(
              item.logoUrl!,
              fit: BoxFit.contain,
              alignment: Alignment.centerLeft,
              errorBuilder: (_, _, _) => _title(titleSize),
            ),
          )
        else
          _title(titleSize),
        const SizedBox(height: 10),
        Text(
          metaLine(item),
          style: TextStyle(color: look.text.withValues(alpha: 0.85), fontWeight: FontWeight.w500),
        ),
        if (item.overview != null && (big || wide)) ...[
          const SizedBox(height: 10),
          Text(
            item.overview!,
            maxLines: big ? 3 : 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: look.text.withValues(alpha: 0.85), fontSize: big ? 15 : 14, height: 1.35),
          ),
        ],
        const SizedBox(height: 18),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            PlayButton(
              autofocus: true,
              label: item.isPlayable ? (resume ? 'Resume' : 'Play') : 'Open',
              icon: item.isPlayable ? Icons.play_arrow_rounded : Icons.arrow_forward_rounded,
              onPressed: onPlay,
            ),
            SoftButton(label: 'More info', icon: Icons.info_outline_rounded, onPressed: () => openItem(context, item)),
          ],
        ),
      ],
    );
  }

  Widget _title(double size) => Text(
    item.title,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w800,
      height: 1.05,
      letterSpacing: -0.5,
      color: Colors.white,
      shadows: const [Shadow(blurRadius: 18, color: Colors.black54)],
    ),
  );
}
