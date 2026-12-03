import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/profiles.dart';
import '../core/state.dart';
import '../theme/butterflix_theme.dart';
import 'common.dart';
import 'genres_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'live_tv_screen.dart';
import 'profiles_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'sign_in_screen.dart';
import 'theme_picker.dart';

typedef _Dest = ({String id, IconData icon, IconData selected, String label, Widget page});

/// The tabs. Live TV only appears when one of the profile's servers has
/// channels.
List<_Dest> _destinationsFor({required bool liveTv}) => [
  (
    id: 'home',
    icon: Icons.auto_awesome_outlined,
    selected: Icons.auto_awesome,
    label: 'For You',
    page: const HomeScreen(),
  ),
  (
    id: 'library',
    icon: Icons.video_library_outlined,
    selected: Icons.video_library_rounded,
    label: 'Library',
    page: const LibraryScreen(),
  ),
  (
    id: 'genres',
    icon: Icons.category_outlined,
    selected: Icons.category_rounded,
    label: 'Genres',
    page: const GenresScreen(),
  ),
  if (liveTv)
    (
      id: 'live',
      icon: Icons.live_tv_outlined,
      selected: Icons.live_tv_rounded,
      label: 'Live TV',
      page: const LiveTvScreen(),
    ),
  (
    id: 'search',
    icon: Icons.search_rounded,
    selected: Icons.search_rounded,
    label: 'Search',
    page: const SearchScreen(),
  ),
  (
    id: 'settings',
    icon: Icons.settings_outlined,
    selected: Icons.settings_rounded,
    label: 'Settings',
    page: const SettingsScreen(),
  ),
];

/// Picks the welcome screen or the main app, and lays out navigation the
/// way the theme wants: Cinema a top bar, Glass a floating pill, Wave a
/// side rail. Phones get a bottom bar in every theme.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  /// The open tab, by id: Live TV appears once channels load, which shifts
  /// positions, and the open tab must not jump when that happens.
  String _tabId = 'home';

  int get _tab {
    final i = _destinations.indexWhere((d) => d.id == _tabId);
    return i < 0 ? 0 : i;
  }

  /// True once the current page has scrolled away from the top, so the
  /// overlay bars can gain a solid / frosted backing.
  bool _scrolled = false;

  List<_Dest> get _destinations =>
      _destinationsFor(liveTv: (ref.watch(liveChannelsProvider).value ?? const []).isNotEmpty);

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider);
    return accounts.when(
      loading: () => const LookBackground(child: Center(child: CircularProgressIndicator())),
      error: (e, _) => LookBackground(
        child: CenteredMessage(icon: Icons.error_outline, title: "Couldn't read saved servers", body: '$e'),
      ),
      data: (list) {
        if (list.isNotEmpty) {
          final many = ref.watch(profilesProvider).length > 1;
          if (many && !ref.watch(profileChosenProvider)) return const ProfilePickerScreen();
          return _shell(context);
        }
        return ref.watch(onboardedProvider) ? const SignInScreen(welcome: true) : const ThemePickerScreen();
      },
    );
  }

  void _goTo(String id) => setState(() {
    _tabId = id;
    _scrolled = false;
  });

  bool _onScroll(ScrollUpdateNotification n) {
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
      final scrolled = n.metrics.pixels > 24;
      if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
    }
    return false;
  }

  Widget _shell(BuildContext context) {
    final look = context.look;
    // One snapshot of the tabs per build: a tap is resolved against the list
    // the bar was drawn with, even if Live TV appears a moment later.
    final dests = _destinations;
    void go(int i) => _goTo(dests[i].id);
    final body = NotificationListener<ScrollUpdateNotification>(
      onNotification: _onScroll,
      // A new profile gets fresh pages: nothing from the last person's
      // library, search or scroll position carries over.
      child: KeyedSubtree(
        key: ValueKey(ref.watch(activeProfileProvider).id),
        child: IndexedStack(index: _tab, children: [for (final d in dests) d.page]),
      ),
    );

    if (!context.isWide) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: look.glass,
        body: LookBackground(child: body),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: go,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: [
            for (final d in dests)
              NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: d.label),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LookBackground(
        child: switch (look.nav) {
          NavStyle.rail => Row(
            children: [
              NavigationRail(
                selectedIndex: _tab,
                onDestinationSelected: go,
                labelType: NavigationRailLabelType.all,
                minWidth: 88,
                leading: const Padding(
                  padding: EdgeInsets.only(top: 12, bottom: 24),
                  child: ButterflixWordmark(size: 20),
                ),
                trailing: const Expanded(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(padding: EdgeInsets.only(bottom: 20), child: _ProfileButton()),
                  ),
                ),
                destinations: [
                  for (final d in dests)
                    NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: Text(d.label)),
                ],
              ),
              Expanded(child: body),
            ],
          ),
          NavStyle.topBar => _overlayBar(
            context,
            body,
            height: 68,
            bar: _CinemaBar(tab: _tab, onTap: go, scrolled: _scrolled, destinations: dests),
          ),
          NavStyle.pillBar => _overlayBar(
            context,
            body,
            height: 84,
            bar: _GlassBar(tab: _tab, onTap: go, scrolled: _scrolled, destinations: dests),
          ),
        },
      ),
    );
  }

  /// Content runs underneath the bar (so heroes can go edge to edge);
  /// pages see the bar as extra top padding.
  Widget _overlayBar(BuildContext context, Widget body, {required double height, required Widget bar}) {
    final mq = MediaQuery.of(context);
    return Stack(
      children: [
        MediaQuery(
          data: mq.copyWith(padding: mq.padding.copyWith(top: mq.padding.top + height)),
          child: body,
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: bar is _GlassBar
              ? _GlassBacking(show: _scrolled, height: mq.padding.top + height, child: _barBox(height, bar))
              : _CinemaBacking(show: _scrolled, child: _barBox(height, bar)),
        ),
      ],
    );
  }
}

Widget _barBox(double height, Widget bar) => SafeArea(
  bottom: false,
  child: SizedBox(height: height, child: bar),
);

/// Cinema: the bar fades from a gradient to solid black once you scroll.
class _CinemaBacking extends StatelessWidget {
  const _CinemaBacking({required this.show, required this.child});

  final bool show;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 250),
    color: show ? context.look.background : context.look.background.withValues(alpha: 0),
    child: child,
  );
}

/// Glass: a full-width frosted strip appears behind the pill once you
/// scroll, so content blurs underneath instead of colliding with it.
class _GlassBacking extends StatelessWidget {
  const _GlassBacking({required this.show, required this.height, required this.child});

  final bool show;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return Stack(
      children: [
        Positioned.fill(
          child: AnimatedOpacity(
            opacity: show ? 1 : 0,
            duration: const Duration(milliseconds: 250),
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                child: ColoredBox(color: look.background.withValues(alpha: 0.55)),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _CinemaBar extends StatelessWidget {
  const _CinemaBar({required this.tab, required this.onTap, required this.scrolled, required this.destinations});

  final int tab;
  final ValueChanged<int> onTap;
  final bool scrolled;
  final List<_Dest> destinations;

  int _indexOf(String id) => destinations.indexWhere((d) => d.id == id);

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: scrolled ? 0 : 0.85),
            Colors.transparent,
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 48),
        child: Row(
          children: [
            const ButterflixWordmark(size: 26),
            const SizedBox(width: 40),
            for (final (i, d) in destinations.indexed)
              if (d.id != 'search' && d.id != 'settings')
                TextButton(
                  onPressed: () => onTap(i),
                  child: Text(
                    d.label,
                    style: TextStyle(
                      color: i == tab ? look.text : look.textDim,
                      fontWeight: i == tab ? FontWeight.w700 : FontWeight.w500,
                      fontSize: 15,
                    ),
                  ),
                ),
            const Spacer(),
            IconButton(
              tooltip: 'Search',
              onPressed: () => onTap(_indexOf('search')),
              icon: Icon(Icons.search_rounded, color: tab == _indexOf('search') ? look.text : look.textDim),
            ),
            IconButton(
              tooltip: 'Settings',
              onPressed: () => onTap(_indexOf('settings')),
              icon: Icon(Icons.settings_rounded, color: tab == _indexOf('settings') ? look.text : look.textDim),
            ),
            const SizedBox(width: 8),
            const _ProfileButton(),
          ],
        ),
      ),
    );
  }
}

class _GlassBar extends StatelessWidget {
  const _GlassBar({required this.tab, required this.onTap, required this.scrolled, required this.destinations});

  final int tab;
  final ValueChanged<int> onTap;
  final bool scrolled;
  final List<_Dest> destinations;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        const Positioned(left: 48, child: ButterflixWordmark(size: 22)),
        const Positioned(right: 48, child: _ProfileButton()),
        Frosted(
          radius: 999,
          opacity: 0.5,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, d) in destinations.indexed)
                  _PillTab(label: d.label, selected: i == tab, onTap: () => onTap(i)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The active profile's avatar; tap to switch people.
class _ProfileButton extends ConsumerWidget {
  const _ProfileButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(activeProfileProvider);
    return Tooltip(
      message: 'Switch profile (${profile.name})',
      child: Pressable(
        radius: 10,
        onTap: () =>
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfilePickerScreen(pushed: true))),
        child: ProfileAvatar(profile: profile, size: 34),
      ),
    );
  }
}

/// One tab in Glass's floating bar: mouse, touch, keyboard and TV remote.
class _PillTab extends StatefulWidget {
  const _PillTab({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PillTab> createState() => _PillTabState();
}

class _PillTabState extends State<_PillTab> {
  bool _focus = false;
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap())},
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          decoration: BoxDecoration(
            color: widget.selected
                ? Colors.white.withValues(alpha: 0.92)
                : (_hover || _focus ? Colors.white.withValues(alpha: 0.12) : Colors.transparent),
            borderRadius: BorderRadius.circular(999),
            border: _focus ? Border.all(color: Colors.white, width: 2) : null,
          ),
          child: Text(
            widget.label,
            style: TextStyle(color: widget.selected ? const Color(0xFF111111) : look.text, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}
