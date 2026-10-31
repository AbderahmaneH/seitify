import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/handler.dart';
import '../model/store.dart';
import '../model/track.dart';
import 'theme.dart';
import 'widgets.dart';

class PlaylistScreen extends StatelessWidget {
  const PlaylistScreen({super.key, required this.playlist});

  final Playlist playlist;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    final handler = context.read<SeitifyHandler>();
    final tracks = playlist.tracks;
    return Scaffold(
      appBar: AppBar(
        title: Text(playlist.name),
        actions: [
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert_rounded, color: context.colors.text),
            onSelected: (action) async {
              if (action == 'rename') {
                final name = await askText(context, 'Rename playlist', initial: playlist.name);
                if (name != null) store.renamePlaylist(playlist, name);
              } else {
                store.deletePlaylist(playlist);
                if (context.mounted) Navigator.pop(context);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('Rename')),
              PopupMenuItem(value: 'delete', child: Text('Delete playlist')),
            ],
          ),
        ],
      ),
      bottomNavigationBar: const MiniPlayerSlot(),
      body: tracks.isEmpty
          ? const EmptyState(
              icon: Icons.queue_music_rounded,
              text: 'Add songs with the ⋮ menu on any track',
            )
          : Column(
              children: [
                PlayAllBar(tracks),
                Expanded(
                  child: ReorderableListView.builder(
                    itemCount: tracks.length,
                    onReorder: (from, to) =>
                        store.reorderPlaylist(playlist, from, to > from ? to - 1 : to),
                    itemBuilder: (context, i) => TrackTile(
                      key: ValueKey(tracks[i].id),
                      track: tracks[i],
                      onTap: () => handler.playTracks(tracks, index: i),
                      onRemove: () => store.removeFromPlaylist(playlist, tracks[i]),
                      removeLabel: 'Remove from playlist',
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
