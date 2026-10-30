import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/handler.dart';
import '../model/library.dart';
import '../native.dart';
import '../net/downloads.dart';
import 'downloads_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'link_sheet.dart';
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

  int _tab = 0;

  @override
  void initState() {
    super.initState();
    MiniPlayerSlot.builder = () => const SafeArea(top: false, child: MiniPlayer());
    context.read<SeitifyHandler>().message.addListener(_showPlaybackMessage);
    Native.onShared(_openShared);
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
  }

  void _openShared(String url) {
    if (!mounted) return;
    setState(() => _tab = _downloadsTab);
    // A second link shared while a sheet is open replaces it instead of stacking.
    Navigator.of(context).popUntil((route) => route.isFirst);
    showLinkSheet(context, url);
  }

  void _showPlaybackMessage() {
    final handler = context.read<SeitifyHandler>();
    final text = handler.message.value;
    if (text == null || !mounted) return;
    handler.message.value = null;
    showMessage(context, text);
  }

  @override
  void dispose() {
    context.read<SeitifyHandler>().message.removeListener(_showPlaybackMessage);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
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

class _NavBar extends StatelessWidget {
  const _NavBar({required this.selected, required this.onSelect});

  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              _item(0, Icons.home_outlined, Icons.home_rounded, 'Home'),
              _item(1, Icons.search_rounded, Icons.search_rounded, 'Search'),
              _item(2, Icons.library_music_outlined, Icons.library_music_rounded, 'Library'),
              _item(
                3,
                Icons.download_outlined,
                Icons.download_rounded,
                'Downloads',
                badge: true,
              ),
            ],
          ),
        ),
      );

  Widget _item(int index, IconData icon, IconData activeIcon, String label, {bool badge = false}) {
    final active = index == selected;
    final color = active ? Palette.accent : Palette.faint;
    final glyph = Icon(active ? activeIcon : icon, color: color, size: 24);
    return Expanded(
      child: InkResponse(
        radius: 44,
        onTap: () => onSelect(index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            badge ? _Badged(child: glyph) : glyph,
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? Palette.text : Palette.faint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badged extends StatelessWidget {
  const _Badged({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final active = context.watch<Downloads>().items.where((i) => i.isActive).length;
    return Badge(
      isLabelVisible: active > 0,
      backgroundColor: Palette.accent,
      textColor: Palette.onAccent,
      label: Text('$active'),
      child: child,
    );
  }
}
