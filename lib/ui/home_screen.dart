import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/state.dart';
import '../theme/mediafy_theme.dart';
import 'cards.dart';
import 'common.dart';
import 'hero.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final look = context.look;
    final top = MediaQuery.paddingOf(context).top;
    final side = context.isWide ? 48.0 : 16.0;

    return home.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => CenteredMessage(
        icon: Icons.cloud_off_rounded,
        title: "Couldn't load your home screen",
        body: '$e',
        action: FilledButton(onPressed: () => ref.invalidate(homeProvider), child: const Text('Try again')),
      ),
      data: (data) {
        if (data.rows.isEmpty && data.featured.isEmpty) {
          return CenteredMessage(
            icon: Icons.video_library_outlined,
            title: data.problems.isEmpty ? 'Nothing here yet' : "Couldn't reach your servers",
            body: data.problems.isEmpty
                ? 'Your libraries are empty, or still being scanned by the server.'
                : data.problems.join('\n'),
            action: FilledButton(onPressed: () => ref.invalidate(homeProvider), child: const Text('Try again')),
          );
        }
        return RefreshIndicator(
          color: look.accent,
          edgeOffset: top,
          onRefresh: () => ref.refresh(homeProvider.future),
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: HomeHero(items: data.featured, topInset: top, sidePadding: side),
              ),
              if (data.problems.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(side, 12, side, 0),
                    child: Frosted(
                      radius: look.cardRadius,
                      child: ListTile(
                        leading: const Icon(Icons.warning_amber_rounded, color: Color(0xFFFFB74D)),
                        title: const Text('Some servers did not answer'),
                        subtitle: Text(data.problems.join('\n')),
                        trailing: IconButton(
                          tooltip: 'Try again',
                          icon: const Icon(Icons.refresh_rounded),
                          onPressed: () => ref.invalidate(homeProvider),
                        ),
                      ),
                    ),
                  ),
                ),
              SliverList.builder(
                itemCount: data.rows.length,
                itemBuilder: (context, i) => MediaRow(row: data.rows[i], sidePadding: side),
              ),
              SliverToBoxAdapter(child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom)),
            ],
          ),
        );
      },
    );
  }
}
