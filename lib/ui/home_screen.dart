import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/handler.dart';
import '../model/library.dart';
import '../model/store.dart';
import '../model/track.dart';
import 'downloads_screen.dart';
import 'playlist_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onSearch, required this.onLibrary});

  static const _newest = 5;

  final VoidCallback onSearch;
  final VoidCallback onLibrary;

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 5) return 'Up late, Seita';
    if (hour < 12) return 'Good morning, Seita';
    if (hour < 18) return 'Good afternoon, Seita';
    return 'Good evening, Seita';
  }

  String _count(int n, String noun) => '$n ${n == 1 ? noun : '${noun}s'}';

  void _openList(BuildContext context, String title, List<Track> tracks) => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => TrackListScreen(title: title, tracks: tracks)),
      );

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    final library = context.watch<Library>();
    final handler = context.read<SeitifyHandler>();
    final recent = store.history.take(12).toList();
    final newest = ([...library.songs]..sort((a, b) => b.added.compareTo(a.added))).take(_newest).toList();
    return Scaffold(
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _Shortcut(
                          icon: Icons.favorite_rounded,
                          label: 'Liked songs',
                          detail: '${store.liked.length}',
                          highlighted: true,
                          onTap: () => _openList(context, 'Liked songs', store.liked),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _Shortcut(
                          icon: Icons.shuffle_rounded,
                          label: 'Shuffle all',
                          detail: _count(library.songs.length, 'song'),
                          onTap: library.songs.isEmpty
                              ? onSearch
                              : () => handler.playTracks(library.songs, shuffle: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _Shortcut(
                          icon: Icons.link_rounded,
                          label: 'Paste a link',
                          detail: 'Save a video',
                          onTap: () => pasteLink(context),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _Shortcut(
                          icon: Icons.library_music_rounded,
                          label: 'Your files',
                          detail: _count(library.videos.length, 'video'),
                          onTap: onLibrary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (recent.isNotEmpty) ...[
              SectionTitle(
                'Recently played',
                onMore: () => _openList(context, 'Recently played', store.history),
              ),
              _Shelf(
                count: recent.length,
                card: (i) => _Card(
                  art: recent[i],
                  title: recent[i].title,
                  subtitle: recent[i].artist,
                  onTap: () => handler.playTracks(recent, index: i),
                ),
              ),
            ],
            if (store.playlists.isNotEmpty) ...[
              const SectionTitle('Your playlists'),
              _Shelf(
                count: store.playlists.length,
                card: (i) {
                  final p = store.playlists[i];
                  return _Card(
                    art: p.tracks.isEmpty ? null : p.tracks.first,
                    title: p.name,
                    subtitle: '${p.tracks.length} tracks',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => PlaylistScreen(playlist: p)),
                    ),
                  );
                },
              ),
            ],
            if (newest.isNotEmpty) ...[
              const SectionTitle('New on your phone'),
              for (final (i, t) in newest.indexed)
                TrackTile(track: t, onTap: () => handler.playTracks(newest, index: i)),
            ],
            if (recent.isEmpty && newest.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 28, 20, 0),
                child: Text(
                  'Nothing played yet. Search for any song, or paste a link to keep it forever.',
                  style: TextStyle(color: Palette.muted, fontSize: 14, height: 1.45),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({required this.count, required this.card});

  static const _height = 188.0;

  final int count;
  final Widget Function(int) card;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: _height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          itemCount: count,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (_, i) => card(i),
        ),
      );
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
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
  Widget build(BuildContext context) => Material(
        color: Palette.surface,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Row(
            children: [
              Container(
                width: 56,
                height: 60,
                color: highlighted ? Palette.accent : Palette.raised,
                child: Icon(icon, size: 22, color: highlighted ? Palette.onAccent : Palette.text),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Palette.text)),
                    Text(detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: Palette.muted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

class _Card extends StatelessWidget {
  const _Card({required this.art, required this.title, required this.subtitle, required this.onTap});

  static const _size = 136.0;

  final Track? art;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: SizedBox(
          width: _size,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TrackArt(art, size: _size, radius: 10),
              const SizedBox(height: 8),
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: Palette.text)),
              const SizedBox(height: 1),
              Text(subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Palette.muted, fontSize: 12)),
            ],
          ),
        ),
      );
}
