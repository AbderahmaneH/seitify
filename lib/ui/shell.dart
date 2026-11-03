import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/handler.dart';
import '../model/library.dart';
import '../model/store.dart';
import '../native.dart';
import '../net/downloads.dart';
import 'ambient.dart';
import 'downloads_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'link_sheet.dart';
import 'motion.dart';
import 'now_playing.dart';
import 'search_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  static const _searchTab = 1;
  static const _libraryTab = 2;
  static const _downloadsTab = 3;

  /// How far down the tabs the current song's colour reaches.
  static const _ambientReach = 0.5;

  int _tab = 0;
  late final SeitifyHandler _handler = context.read<SeitifyHandler>();

  @override
  void initState() {
    super.initState();
    MiniPlayerSlot.builder = () => const SafeArea(top: false, child: MiniPlayer());
    _handler.message.addListener(_showPlaybackMessage);
    Native.onShared(_openShared);
    Native.listen('action', (action) => _onAction(action! as String));
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    final library = context.read<Library>();
    final hadPermission = await Native.hasMediaPermission();
    if (!hadPermission) await library.requestPermission();
    if (!mounted) return;
    context.read<Downloads>().start();
    await library.start();
    Native.warm().catchError((Object e) => debugPrint('Engine not ready: $e'));
    final shared = await Native.takeShare();
    if (shared != null) _openShared(shared);
    final action = await Native.takeAction();
    if (action != null) _onAction(action);
  }

  /// Taps on the shortcuts widget.
  void _onAction(String action) {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    switch (action.split('.').last) {
      case 'SEARCH':
        setState(() => _tab = _searchTab);
      case 'SAVE_LINK':
        setState(() => _tab = _downloadsTab);
        pasteLink(context);
      case 'PLAY_LIKED':
        final liked = context.read<Store>().liked;
        if (liked.isEmpty) {
          showMessage(context, 'Like a song first, with the heart in the player');
        } else {
          _handler.playTracks(liked, shuffle: true);
        }
    }
  }

  void _openShared(String url) {
    if (!mounted) return;
    setState(() => _tab = _downloadsTab);
    // A second link shared while a sheet is open replaces it instead of stacking.
    Navigator.of(context).popUntil((route) => route.isFirst);
    showLinkSheet(context, url);
  }

  void _showPlaybackMessage() {
    final text = _handler.message.value;
    if (text == null || !mounted) return;
    _handler.message.value = null;
    showMessage(context, text);
  }

  @override
  void dispose() {
    _handler.message.removeListener(_showPlaybackMessage);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          ValueListenableBuilder(
            valueListenable: _handler.current,
            builder: (context, track, _) => Aurora(
              track: context.select<Store, bool>((s) => s.ambient) ? track : null,
              reach: _ambientReach,
            ),
          ),
          ChangeFade(
            value: _tab,
            child: IndexedStack(
              index: _tab,
              children: [
                HomeScreen(
                  onSearch: () => setState(() => _tab = _searchTab),
                  onLibrary: () => setState(() => _tab = _libraryTab),
                ),
                const SearchScreen(),
                const LibraryScreen(),
                const DownloadsScreen(),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          _NavBar(selected: _tab, onSelect: (i) => setState(() => _tab = i)),
        ],
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.icon, this.activeIcon, this.label);

  final IconData icon;
  final IconData activeIcon;
  final String label;
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.selected, required this.onSelect});

  static const _items = [
    _NavItem(Icons.home_outlined, Icons.home_rounded, 'Home'),
    _NavItem(Icons.search_rounded, Icons.search_rounded, 'Search'),
    _NavItem(Icons.library_music_outlined, Icons.library_music_rounded, 'Library'),
    _NavItem(Icons.download_outlined, Icons.download_rounded, 'Downloads'),
  ];
  static const _downloads = 3;

  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: LayoutBuilder(
            builder: (context, box) => Stack(
              children: [
                _Worm(index: selected, slot: box.maxWidth / _items.length),
                Row(
                  children: [
                    for (final (i, item) in _items.indexed)
                      Expanded(
                        child: _NavButton(
                          item: item,
                          active: i == selected,
                          badge: i == _downloads,
                          onTap: () => onSelect(i),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
}

/// The marker's front runs ahead and its back catches up, so it stretches as it travels.
class _Worm extends StatelessWidget {
  const _Worm({required this.index, required this.slot});

  static const _width = 26.0;

  final int index;
  final double slot;

  @override
  Widget build(BuildContext context) {
    final target = index.toDouble();
    final color = context.colors.accent;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: target, end: target),
      duration: const Duration(milliseconds: 190),
      curve: Curves.easeOutCubic,
      builder: (context, front, _) => TweenAnimationBuilder<double>(
        tween: Tween(begin: target, end: target),
        duration: const Duration(milliseconds: 430),
        curve: Curves.easeOutCubic,
        builder: (context, back, _) {
          final start = min(front, back);
          final end = max(front, back);
          return Padding(
            padding: EdgeInsets.only(left: start * slot + (slot - _width) / 2),
            child: Align(
              alignment: Alignment.topLeft,
              child: Container(
                width: (end - start) * slot + _width,
                height: 3,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.active,
    required this.badge,
    required this.onTap,
  });

  final _NavItem item;
  final bool active;
  final bool badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final icon = AnimatedSwitcher(
      duration: Motion.quick,
      child: Icon(
        active ? item.activeIcon : item.icon,
        key: ValueKey(active),
        color: active ? c.accent : c.faint,
        size: 24,
      ),
    );
    return Pressable(
      onTap: onTap,
      scale: 0.86,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedSlide(
            offset: Offset(0, active ? -0.05 : 0),
            duration: Motion.medium,
            curve: Motion.settle,
            child: badge ? _Badged(child: icon) : icon,
          ),
          const SizedBox(height: 3),
          AnimatedDefaultTextStyle(
            duration: Motion.quick,
            style: TextStyle(
              fontFamily: Fonts.text,
              fontSize: 11,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? c.text : c.faint,
            ),
            child: Text(item.label),
          ),
        ],
      ),
    );
  }
}

class _Badged extends StatelessWidget {
  const _Badged({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final active = context.watch<Downloads>().items.where((i) => i.isActive).length;
    return Badge(
      isLabelVisible: active > 0,
      backgroundColor: c.accent,
      textColor: c.onAccent,
      label: Text('$active'),
      child: child,
    );
  }
}
