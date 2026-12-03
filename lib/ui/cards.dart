import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../theme/butterflix_theme.dart';
import 'common.dart';
import 'details_screen.dart';

/// 16:9 tile: episode stills, continue watching, and Cinema / Glass rows.
class LandscapeCard extends StatelessWidget {
  const LandscapeCard({super.key, required this.item, required this.width, this.showProgress = false});

  final MediaItem item;
  final double width;
  final bool showProgress;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final radius = BorderRadius.circular(look.cardRadius);
    final progress = showProgress ? item.progress : null;
    final image = ClipRRect(
      borderRadius: radius,
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Artwork(url: item.landscapeUrl ?? item.posterUrl, label: item.cardTitle, showLabel: false),
            if (look.titlesOnCards)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black.withValues(alpha: 0.85)],
                    stops: const [0.45, 1],
                  ),
                ),
              ),
            if (look.titlesOnCards)
              Positioned(
                left: 10,
                right: 10,
                bottom: progress != null ? 10 : 8,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.cardTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                    if (item.cardSubtitle != null)
                      Text(
                        item.cardSubtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFD0D0D0), fontSize: 12),
                      ),
                  ],
                ),
              ),
            if (item.alsoOn.isNotEmpty) Positioned(top: 8, left: 8, child: ServersBadge(count: item.alsoOn.length + 1)),
            if (progress != null) Positioned(left: 0, right: 0, bottom: 0, child: ProgressStripe(value: progress)),
          ],
        ),
      ),
    );
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Pressable(onTap: () => openItem(context, item), child: image),
          if (!look.titlesOnCards) ...[
            const SizedBox(height: 8),
            Text(
              item.cardTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (item.cardSubtitle != null)
              Text(
                item.cardSubtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: look.textDim, fontSize: 12.5),
              ),
          ],
        ],
      ),
    );
  }
}

/// 2:3 poster (or square for music) with the title underneath.
class PosterCard extends StatelessWidget {
  const PosterCard({super.key, required this.item, required this.width, this.square = false});

  final MediaItem item;
  final double width;
  final bool square;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final played = item.played && item.type != MediaType.season;
    final unplayed = item.type == MediaType.series ? item.unplayedCount : null;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Pressable(
            onTap: () => openItem(context, item),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(look.cardRadius),
              child: AspectRatio(
                aspectRatio: square ? 1 : 2 / 3,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Artwork(url: item.posterUrl, label: item.cardTitle),
                    if (played || (unplayed != null && unplayed > 0))
                      Positioned(
                        top: 8,
                        right: 8,
                        child: _Badge(child: played ? const Icon(Icons.check, size: 14) : Text('$unplayed')),
                      ),
                    if (item.alsoOn.isNotEmpty)
                      Positioned(top: 8, left: 8, child: ServersBadge(count: item.alsoOn.length + 1)),
                    if (item.progress != null)
                      Positioned(left: 0, right: 0, bottom: 0, child: ProgressStripe(value: item.progress!)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            item.cardTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (item.cardSubtitle != null)
            Text(
              item.cardSubtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: look.textDim, fontSize: 12.5),
            ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return Container(
      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: look.accentGradient == null ? look.accent : null,
        gradient: look.accentGradient,
        borderRadius: BorderRadius.circular(12),
      ),
      child: DefaultTextStyle(
        style: TextStyle(color: look.onAccent, fontWeight: FontWeight.w700, fontSize: 12),
        child: IconTheme(
          data: IconThemeData(color: look.onAccent),
          child: child,
        ),
      ),
    );
  }
}

/// A titled, horizontally scrolling shelf.
class MediaRow extends StatelessWidget {
  const MediaRow({super.key, required this.row, required this.sidePadding});

  final HomeRow row;
  final double sidePadding;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 840;
    // Posters stay posters for music and in Wave; Cinema and Glass turn
    // movie and show shelves into 16:9 tiles when the art exists.
    final landscape =
        row.shape == RowShape.landscape ||
        (row.shape == RowShape.poster && look.landscapeRows && row.items.every((i) => i.landscapeUrl != null));
    final cardWidth = landscape
        ? (wide ? (look.id == 'glass' ? 330.0 : 280.0) : 230.0)
        : (row.shape == RowShape.square ? (wide ? 180.0 : 140.0) : (wide ? 170.0 : 120.0));
    final aspect = landscape ? 9 / 16 : (row.shape == RowShape.square ? 1.0 : 1.5);
    final textBelow = !(landscape && look.titlesOnCards);
    final height = cardWidth * aspect + (textBelow ? 50 : 0) + 24;
    final gap = look.id == 'cinema' ? 8.0 : (look.id == 'glass' ? 22.0 : 16.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(sidePadding, 18, sidePadding, 4),
          child: _RowTitle(row.title, subtitle: row.subtitle),
        ),
        SizedBox(
          height: height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: EdgeInsets.fromLTRB(sidePadding, 12, sidePadding, 12),
            itemCount: row.items.length,
            separatorBuilder: (_, _) => SizedBox(width: gap),
            itemBuilder: (context, i) {
              final item = row.items[i];
              return landscape
                  ? LandscapeCard(item: item, width: cardWidth, showProgress: row.showProgress || item.progress != null)
                  : PosterCard(item: item, width: cardWidth, square: row.shape == RowShape.square);
            },
          ),
        ),
      ],
    );
  }
}

class _RowTitle extends StatelessWidget {
  const _RowTitle(this.text, {this.subtitle});

  final String text;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final style = switch (look.id) {
      'cinema' => const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3),
      'glass' => const TextStyle(fontSize: 21, fontWeight: FontWeight.w600, letterSpacing: -0.2),
      _ => const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
    };
    final title = Text(text, style: style.copyWith(color: look.text));
    final reason = subtitle == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(subtitle!, style: TextStyle(color: look.textDim, fontSize: 13)),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title,
        ?reason,
        if (look.accentGradient != null) ...[
          const SizedBox(height: 6),
          Container(
            width: 36,
            height: 3,
            decoration: BoxDecoration(gradient: look.accentGradient, borderRadius: BorderRadius.circular(2)),
          ),
        ],
      ],
    );
  }
}

/// "On 2 servers" marker for titles found on more than one server.
class ServersBadge extends StatelessWidget {
  const ServersBadge({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'On $count servers',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(10)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.dns_rounded, size: 12, color: Colors.white),
            const SizedBox(width: 4),
            Text(
              '$count',
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}
