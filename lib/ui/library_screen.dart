import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/handler.dart';
import '../model/library.dart';
import '../model/store.dart';
import '../model/track.dart';
import 'motion.dart';
import 'playlist_screen.dart';
import 'record.dart';
import 'theme.dart';
import 'video_screen.dart';
import 'widgets.dart';

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              ScreenTitle(
                'Library',
                action: IconButton(
                  icon: const Icon(Icons.refresh_rounded),
                  tooltip: 'Scan for new files',
                  onPressed: library.permission ? library.refresh : null,
                ),
              ),
              const SizedBox(
                height: 36,
                child: TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  padding: EdgeInsets.symmetric(horizontal: 14),
                  tabs: [
                    Tab(text: 'Songs'),
                    Tab(text: 'Videos'),
                    Tab(text: 'Albums'),
                    Tab(text: 'Artists'),
                    Tab(text: 'Folders'),
                    Tab(text: 'Playlists'),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: TabBarView(
                  children: [
                    _Files(tracks: library.songs, empty: 'No music found on this phone'),
                    _Files(tracks: library.videos, empty: 'No videos found on this phone', videos: true),
                    _Albums(groups: library.albums),
                    _Groups(groups: library.artists, icon: Icons.person_rounded, round: true),
                    _Groups(groups: library.folders, icon: Icons.folder_rounded),
                    const _Playlists(),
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

void _openGroup(BuildContext context, TrackGroup group, {String? heroTag}) => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TrackListScreen(title: group.name, tracks: group.tracks, heroTag: heroTag),
      ),
    );

class _PermissionGate extends StatelessWidget {
  const _PermissionGate({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    if (library.permission) return child;
    return EmptyState(
      icon: Icons.folder_open_rounded,
      text: 'Allow access to see the music and videos on your phone',
      action: FilledButton(onPressed: library.requestPermission, child: const Text('Allow access')),
    );
  }
}

enum _Sort { recent, title, artist }

class _Files extends StatefulWidget {
  const _Files({required this.tracks, required this.empty, this.videos = false});

  final List<Track> tracks;
  final String empty;
  final bool videos;

  @override
  State<_Files> createState() => _FilesState();
}

class _FilesState extends State<_Files> with AutomaticKeepAliveClientMixin {
  var _sort = _Sort.recent;
  final _opened = DateTime.now();

  @override
  bool get wantKeepAlive => true;

  List<Track> get _sorted {
    final list = [...widget.tracks];
    switch (_sort) {
      case _Sort.recent:
        list.sort((a, b) => b.added.compareTo(a.added));
      case _Sort.title:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case _Sort.artist:
        list.sort((a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final handler = context.read<SeitifyHandler>();
    final library = context.watch<Library>();
    final tracks = _sorted;
    return _PermissionGate(
      child: RefreshIndicator(
        onRefresh: library.refresh,
        child: tracks.isEmpty
            ? ListView(
                children: [
                  SizedBox(
                    height: 280,
                    child: EmptyState(icon: Icons.music_off_rounded, text: widget.empty),
                  ),
                ],
              )
            : ListView.builder(
                padding: const EdgeInsets.only(bottom: 16),
                itemCount: tracks.length + 1,
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return PlayAllBar(
                      tracks,
                      trailing: PopupMenuButton<_Sort>(
                        icon: Icon(Icons.sort_rounded, color: context.colors.muted),
                        tooltip: 'Sort',
                        onSelected: (s) => setState(() => _sort = s),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: _Sort.recent, child: Text('Recently added')),
                          PopupMenuItem(value: _Sort.title, child: Text('Title')),
                          PopupMenuItem(value: _Sort.artist, child: Text('Artist')),
                        ],
                      ),
                    );
                  }
                  return Reveal(
                    index: i,
                    since: _opened,
                    child: TrackTile(
                      track: tracks[i - 1],
                      onTap: () => widget.videos && context.read<Store>().videosOpenIn == 'player'
                          ? VideoScreen.open(context, tracks[i - 1])
                          : handler.playTracks(tracks, index: i - 1),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// Albums are shown as sleeves with their records peeking out, and fly into the album screen.
class _Albums extends StatelessWidget {
  const _Albums({required this.groups});

  static const _columns = 2;
  static const _gap = 16.0;
  static const _textHeight = 52.0;
  static const _peek = 0.1;

  final List<TrackGroup> groups;

  @override
  Widget build(BuildContext context) {
    final styles = context.styles;
    return _PermissionGate(
      child: groups.isEmpty
          ? const EmptyState(icon: Icons.album_rounded, text: 'Nothing here yet')
          : LayoutBuilder(
              builder: (context, box) {
                final width = (box.maxWidth - 40 - _gap * (_columns - 1)) / _columns;
                final height = width / (1 + _peek);
                return GridView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: _columns,
                    crossAxisSpacing: _gap,
                    mainAxisSpacing: 16,
                    mainAxisExtent: height + _textHeight,
                  ),
                  itemCount: groups.length,
                  itemBuilder: (context, i) {
                    final group = groups[i];
                    final tag = coverTag(group.name);
                    return Pressable(
                      onTap: () => _openGroup(context, group, heroTag: tag),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Hero(
                            tag: tag,
                            child: SizedBox(
                              width: width,
                              child: FittedBox(
                                child: SleevedCover(track: group.tracks.first, size: width),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(group.name,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: styles.rowTitle),
                          Text(group.subtitle,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: styles.rowDetail),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}

class _Groups extends StatelessWidget {
  const _Groups({required this.groups, required this.icon, this.round = false});

  final List<TrackGroup> groups;
  final IconData icon;
  final bool round;

  @override
  Widget build(BuildContext context) => _PermissionGate(
        child: groups.isEmpty
            ? EmptyState(icon: icon, text: 'Nothing here yet')
            : ListView.builder(
                padding: const EdgeInsets.only(top: 4, bottom: 16),
                itemCount: groups.length,
                itemBuilder: (context, i) {
                  final group = groups[i];
                  return GroupTile(
                    art: group.tracks.first,
                    title: group.name,
                    subtitle: group.subtitle,
                    round: round,
                    onTap: () => _openGroup(context, group),
                  );
                },
              ),
      );
}

class _Playlists extends StatelessWidget {
  const _Playlists();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    final c = context.colors;
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      children: [
        InkWell(
          onTap: () async {
            final name = await askText(context, 'New playlist');
            if (name != null) store.createPlaylist(name);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: c.raised,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.add_rounded, color: c.accent),
                ),
                const SizedBox(width: 14),
                Text('New playlist', style: context.styles.rowTitle),
              ],
            ),
          ),
        ),
        for (final p in store.playlists)
          GroupTile(
            art: p.tracks.isEmpty ? null : p.tracks.first,
            title: p.name,
            subtitle: '${p.tracks.length} tracks',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => PlaylistScreen(playlist: p)),
            ),
          ),
      ],
    );
  }
}
