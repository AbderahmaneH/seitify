import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/handler.dart';
import '../model/library.dart';
import '../model/store.dart';
import '../model/track.dart';
import 'downloads_screen.dart';
import 'motion.dart';
import 'playlist_screen.dart';
import 'record.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onSearch, required this.onLibrary});

  final VoidCallback onSearch;
  final VoidCallback onLibrary;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _newest = 5;

  final _opened = DateTime.now();

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 5) return 'Up late, Seita';
    if (hour < 12) return 'Good morning, Seita';
    if (hour < 18) return 'Good afternoon, Seita';
    return 'Good evening, Seita';
  }

  String _count(int n, String noun) => '$n ${n == 1 ? noun : '${noun}s'}';

  void _openList(String title, List<Track> tracks) => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => TrackListScreen(title: title, tracks: tracks)),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    final library = context.watch<Library>();
    final handler = context.read<SeitifyHandler>();
    final c = context.colors;
    final recent = store.history.take(12).toList();
    final newest = ([...library.songs]..sort((a, b) => b.added.compareTo(a.added))).take(_newest).toList();
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            ScreenTitle(
              _greeting,
              action: IconButton(
                icon: const Icon(Icons.settings_rounded),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
                ),
              ),
            ),
            if (recent.isNotEmpty) ...[
              _CoverFlow(
                tracks: recent,
                onPlay: (i) => handler.playTracks(recent, index: i),
              ),
              const SizedBox(height: 6),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  _Key(
                    icon: Icons.favorite_rounded,
                    label: 'Liked',
                    detail: '${store.liked.length}',
                    highlighted: true,
                    onTap: () => _openList('Liked songs', store.liked),
                  ),
                  _Key(
                    icon: Icons.shuffle_rounded,
                    label: 'Shuffle',
                    detail: _count(library.songs.length, 'song'),
                    onTap: library.songs.isEmpty
                        ? widget.onSearch
                        : () => handler.playTracks(library.songs, shuffle: true),
                  ),
                  _Key(
                    icon: Icons.link_rounded,
                    label: 'Paste link',
                    detail: 'Save it',
                    onTap: () => pasteLink(context),
                  ),
                  _Key(
                    icon: Icons.library_music_rounded,
                    label: 'Files',
                    detail: _count(library.videos.length, 'video'),
                    onTap: widget.onLibrary,
                  ),
                ],
              ),
            ),
            if (store.playlists.isNotEmpty) ...[
              const SectionTitle('Your playlists'),
              SizedBox(
                height: 172,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  itemCount: store.playlists.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 26),
                  itemBuilder: (context, i) {
                    final p = store.playlists[i];
                    return _StackCard(
                      playlist: p,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => PlaylistScreen(playlist: p)),
                      ),
                    );
                  },
                ),
              ),
            ],
            if (recent.isNotEmpty)
              SectionTitle('History', onMore: () => _openList('Recently played', store.history))
            else if (newest.isNotEmpty)
              const SectionTitle('New on your phone'),
            if (recent.isNotEmpty)
              for (final (i, t) in recent.take(_newest).indexed)
                Reveal(
                  index: i,
                  since: _opened,
                  child: TrackTile(track: t, onTap: () => handler.playTracks(recent, index: i)),
                )
            else
              for (final (i, t) in newest.indexed)
                Reveal(
                  index: i,
                  since: _opened,
                  child: TrackTile(track: t, onTap: () => handler.playTracks(newest, index: i)),
                ),
            if (recent.isEmpty && newest.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
                child: Text(
                  'Nothing played yet. Search for any song, or paste a link to keep it forever.',
                  style: TextStyle(color: c.muted, fontSize: 14, height: 1.45),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Recently played as a crate of records to flick through. Covers swing around in depth, and the
/// one in front slides its record out.
class _CoverFlow extends StatefulWidget {
  const _CoverFlow({required this.tracks, required this.onPlay});

  final List<Track> tracks;
  final ValueChanged<int> onPlay;

  @override
  State<_CoverFlow> createState() => _CoverFlowState();
}

class _CoverFlowState extends State<_CoverFlow> {
  static const _side = 196.0;
  static const _height = 216.0;
  static const _perspective = 0.0013;

  final _pages = PageController(viewportFraction: 0.56);
  int _index = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_CoverFlow old) {
    super.didUpdateWidget(old);
    if (_index >= widget.tracks.length) _index = 0;
    // The song just played moves to the front of history, so follow it there.
    if (old.tracks.isNotEmpty &&
        widget.tracks.isNotEmpty &&
        old.tracks.first != widget.tracks.first &&
        _pages.hasClients) {
      setState(() => _index = 0);
      _pages.animateToPage(0, duration: Motion.slow, curve: Curves.easeOutCubic);
    }
  }

  double get _page {
    if (_pages.hasClients && _pages.position.haveDimensions) {
      return _pages.page ?? _index.toDouble();
    }
    return _index.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final tracks = widget.tracks;
    final styles = context.styles;
    final track = tracks[_index];
    return Column(
      children: [
        SizedBox(
          height: _height,
          child: PageView.builder(
            controller: _pages,
            clipBehavior: Clip.none,
            itemCount: tracks.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) => AnimatedBuilder(
              animation: _pages,
              builder: (context, _) => _item(i),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SwapText(track.title, alignment: Alignment.center, style: styles.rowTitle.copyWith(fontSize: 16)),
        const SizedBox(height: 1),
        SwapText(track.artist, alignment: Alignment.center, style: styles.rowDetail),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _item(int i) {
    final track = widget.tracks[i];
    final offset = (_page - i).clamp(-2.0, 2.0);
    final distance = min(offset.abs(), 1.0);
    final matrix = Matrix4.identity()
      ..setEntry(3, 2, _perspective)
      ..rotateY(offset * 0.62)
      ..scaleByDouble(1 - 0.17 * distance, 1 - 0.17 * distance, 1, 1);
    return Center(
      child: Opacity(
        opacity: 1 - 0.3 * distance,
        child: Transform(
          alignment: Alignment.center,
          transform: matrix,
          child: Pressable(
            scale: 0.97,
            onTap: () {
              if (i == _index) {
                widget.onPlay(i);
              } else {
                _pages.animateToPage(i, duration: Motion.medium, curve: Curves.easeOutCubic);
              }
            },
            child: SizedBox.square(
              dimension: _side,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Transform.translate(
                    offset: Offset(_side * 0.16 * (1 - distance), 0),
                    child: const RecordDisc(size: _side * 0.93),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [
                        BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 10)),
                      ],
                    ),
                    child: TrackArt(track, size: _side, radius: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A quick action, built like a key on a piece of hi-fi equipment.
class _Key extends StatelessWidget {
  const _Key({
    required this.icon,
    required this.label,
    required this.detail,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final String detail;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Expanded(
      child: Pressable(
        onTap: onTap,
        scale: 0.92,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            children: [
              Container(
                height: 58,
                decoration: BoxDecoration(
                  color: highlighted ? c.accent : c.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: highlighted ? null : Border.all(color: c.line),
                ),
                child: Center(
                  child: Icon(icon, size: 24, color: highlighted ? c.onAccent : c.text),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text),
              ),
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: c.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A playlist as a little pile of its first covers, fanned out as if dropped on a table.
class _StackCard extends StatelessWidget {
  const _StackCard({required this.playlist, required this.onTap});

  static const _side = 112.0;
  static const _tilts = [-0.13, 0.11, 0.0];
  static const _shifts = [Offset(-8, 2), Offset(9, 3), Offset.zero];

  final Playlist playlist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final styles = context.styles;
    final tracks = playlist.tracks;
    return Pressable(
      onTap: onTap,
      child: SizedBox(
        width: 132,
        child: Column(
          children: [
            SizedBox(
              height: 124,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  for (var layer = 0; layer < 3; layer++)
                    Transform.translate(
                      offset: _shifts[layer],
                      child: Transform.rotate(
                        angle: _tilts[layer],
                        child: TrackArt(
                          // Short playlists repeat their covers rather than leaving gaps.
                          tracks.isEmpty ? null : tracks[(2 - layer) % tracks.length],
                          size: _side,
                          radius: 10,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              playlist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: styles.rowTitle.copyWith(fontSize: 14),
            ),
            Text('${tracks.length} tracks', style: styles.rowDetail.copyWith(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
