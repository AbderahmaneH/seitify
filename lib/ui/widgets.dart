import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/handler.dart';
import '../model/store.dart';
import '../model/track.dart';
import '../native.dart';
import '../net/online.dart';
import 'ambient.dart';
import 'link_sheet.dart';
import 'motion.dart';
import 'record.dart';
import 'theme.dart';
import 'video_screen.dart';

final _artPaths = <String, Future<String?>>{};

/// YouTube's hqdefault pictures are 4:3 with black bars around a 16:9 frame. Zooming by this
/// much crops the bars away, leaving a clean square.
const _letterboxZoom = 4 / 3;

/// Cover art: a web thumbnail, embedded art or video frame, or a tinted placeholder.
class TrackArt extends StatelessWidget {
  const TrackArt(this.track, {super.key, this.size = 52, this.radius = 8});

  final Track? track;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final t = track;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: t == null
            ? _placeholder(context)
            : t.thumbnail != null
                ? _web(context, t.thumbnail!)
                : t.isOnline
                    ? _placeholder(context)
                    : FutureBuilder(
                        future: _artPaths[t.id] ??= Native.artwork(t.uri, t.id),
                        builder: (context, snap) => snap.data == null
                            ? _placeholder(context)
                            : Image.file(
                                File(snap.data!),
                                fit: BoxFit.cover,
                                cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
                              ),
                      ),
      ),
    );
  }

  Widget _web(BuildContext context, String url) {
    final image = CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      memCacheWidth: (size * 1.4 * MediaQuery.devicePixelRatioOf(context)).round(),
      fadeInDuration: const Duration(milliseconds: 160),
      placeholder: (context, _) => _placeholder(context),
      errorWidget: (context, _, _) => _placeholder(context),
    );
    if (!url.contains('hqdefault')) return image;
    return Transform.scale(scale: _letterboxZoom, child: image);
  }

  Widget _placeholder(BuildContext context) {
    final c = context.colors;
    final seed = track?.id.hashCode ?? 0;
    return ColoredBox(
      color: c.covers[seed.abs() % c.covers.length],
      child: Icon(
        track?.isVideo ?? false ? Icons.movie_rounded : Icons.music_note_rounded,
        color: c.text.withValues(alpha: 0.5),
        size: size * 0.4,
      ),
    );
  }
}

/// Three moving bars over the cover of whatever is playing right now.
class PlayingBars extends StatefulWidget {
  const PlayingBars({super.key, this.size = 18});

  final double size;

  @override
  State<PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<PlayingBars> with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final color = context.colors.accent;
    return StreamBuilder<PlaybackState>(
      stream: handler.playbackState,
      builder: (context, snap) {
        final playing = (snap.data?.playing ?? false) && !Motion.off(context);
        if (playing && !_motion.isAnimating) _motion.repeat();
        if (!playing && _motion.isAnimating) _motion.stop();
        return SizedBox.square(
          dimension: widget.size,
          child: CustomPaint(painter: _BarsPainter(_motion, color)),
        );
      },
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.motion, this.color) : super(repaint: motion);

  final Animation<double> motion;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = size.width / 5
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final wave = sin((motion.value + i * 0.3) * 2 * pi) * 0.5 + 0.5;
      final x = size.width * (0.2 + i * 0.3);
      final height = size.height * (0.3 + 0.7 * wave);
      canvas.drawLine(Offset(x, size.height), Offset(x, size.height - height), paint);
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.color != color;
}

class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.trailing,
    this.onRemove,
    this.removeLabel,
  });

  final Track track;
  final VoidCallback onTap;
  final Widget? trailing;
  final VoidCallback? onRemove;
  final String? removeLabel;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final c = context.colors;
    final styles = context.styles;
    void menu() => showTrackMenu(context, track, onRemove: onRemove, removeLabel: removeLabel);
    return ValueListenableBuilder(
      valueListenable: handler.current,
      builder: (context, current, _) {
        final playing = current == track;
        return InkWell(
          onTap: onTap,
          onLongPress: menu,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 7, 6, 7),
            child: Row(
              children: [
                Stack(
                  alignment: Alignment.center,
                  children: [
                    TrackArt(track),
                    Positioned.fill(
                      child: AnimatedSwitcher(
                        duration: Motion.medium,
                        child: playing
                            ? Container(
                                decoration: BoxDecoration(
                                  color: c.background.withValues(alpha: 0.66),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                alignment: Alignment.center,
                                child: const PlayingBars(),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedDefaultTextStyle(
                        duration: Motion.medium,
                        style: playing ? styles.rowTitle.copyWith(color: c.accent) : styles.rowTitle,
                        child: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.isVideo ? 'Video · ${track.artist}' : track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: styles.rowDetail,
                      ),
                    ],
                  ),
                ),
                if (track.duration > Duration.zero) ...[
                  const SizedBox(width: 10),
                  Text(formatDuration(track.duration), style: styles.time),
                ],
                trailing ??
                    IconButton(
                      icon: Icon(Icons.more_vert_rounded, color: c.faint, size: 20),
                      onPressed: menu,
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A plain row for artists, folders and playlists.
class GroupTile extends StatelessWidget {
  const GroupTile({
    super.key,
    required this.art,
    required this.title,
    required this.onTap,
    this.subtitle = '',
    this.round = false,
  });

  final Track? art;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final styles = context.styles;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
        child: Row(
          children: [
            TrackArt(art, radius: round ? 26 : 8),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: styles.rowTitle),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: styles.rowDetail),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The large heading that replaces an app bar on the four main tabs.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.text, {super.key, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 14, action == null ? 20 : 8, 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.styles.screenTitle,
              ),
            ),
            ?action,
          ],
        ),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.onMore});

  final String text;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 24, onMore == null ? 20 : 8, 10),
        child: Row(
          children: [
            Expanded(child: Text(text, style: context.styles.section)),
            if (onMore != null)
              Pressable(
                onTap: onMore,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Text(
                    'See all',
                    style: TextStyle(color: context.colors.muted, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
          ],
        ),
      );
}

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<void> showTrackMenu(
  BuildContext context,
  Track track, {
  VoidCallback? onRemove,
  String? removeLabel,
}) {
  final handler = context.read<SeitifyHandler>();
  final store = context.read<Store>();
  final online = context.read<Online>();
  final opened = DateTime.now();
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (sheet) {
      final c = sheet.colors;
      final styles = sheet.styles;
      void act(VoidCallback action) {
        Navigator.pop(sheet);
        action();
      }

      final liked = store.isLiked(track);
      final rows = <Widget>[
        ListTile(
          leading: const Icon(Icons.playlist_play_rounded),
          title: const Text('Play next'),
          onTap: () => act(() => handler.playNext(track)),
        ),
        ListTile(
          leading: const Icon(Icons.queue_music_rounded),
          title: const Text('Add to queue'),
          onTap: () => act(() => handler.addToQueue(track)),
        ),
        ListTile(
          leading: Icon(
            liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            color: liked ? c.accent : null,
          ),
          title: Text(liked ? 'Remove from liked' : 'Add to liked'),
          onTap: () => act(() => store.toggleLike(track)),
        ),
        ListTile(
          leading: const Icon(Icons.playlist_add_rounded),
          title: const Text('Add to playlist'),
          onTap: () => act(() => pickPlaylist(context, track)),
        ),
        if (track.isYouTube)
          ListTile(
            leading: const Icon(Icons.radio_rounded),
            title: const Text('Start radio'),
            onTap: () => act(() async {
              showMessage(context, 'Finding similar songs');
              try {
                await handler.playTracks(await online.radio(track));
              } on Object catch (e) {
                if (context.mounted) showMessage(context, errorText(e));
              }
            }),
          ),
        if (track.isOnline || track.isVideo)
          ListTile(
            leading: const Icon(Icons.smart_display_rounded),
            title: const Text('Watch video'),
            onTap: () => act(() => VideoScreen.open(context, track)),
          ),
        if (track.isOnline)
          ListTile(
            leading: const Icon(Icons.download_rounded),
            title: const Text('Download'),
            onTap: () => act(() => showLinkSheet(context, track.uri)),
          ),
        if (onRemove != null)
          ListTile(
            leading: const Icon(Icons.remove_circle_outline_rounded),
            title: Text(removeLabel ?? 'Remove'),
            onTap: () => act(onRemove),
          ),
      ];
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                child: Row(
                  children: [
                    TrackArt(track),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(track.title,
                              maxLines: 2, overflow: TextOverflow.ellipsis, style: styles.rowTitle),
                          const SizedBox(height: 2),
                          Text(track.artist,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: styles.rowDetail),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(),
              const SizedBox(height: 6),
              for (final (i, row) in rows.indexed) Reveal(index: i, since: opened, child: row),
              const SizedBox(height: 6),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> pickPlaylist(BuildContext context, Track track) {
  final store = context.read<Store>();
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.6),
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: Icon(Icons.add_rounded, color: sheet.colors.accent),
              title: const Text('New playlist'),
              onTap: () async {
                Navigator.pop(sheet);
                final name = await askText(context, 'New playlist');
                if (name != null) store.addToPlaylist(store.createPlaylist(name), track);
              },
            ),
            for (final p in store.playlists)
              ListTile(
                leading: const Icon(Icons.queue_music_rounded),
                title: Text(p.name),
                subtitle: Text('${p.tracks.length} tracks'),
                onTap: () {
                  store.addToPlaylist(p, track);
                  Navigator.pop(sheet);
                  showMessage(context, 'Added to ${p.name}');
                },
              ),
          ],
        ),
      ),
    ),
  );
}

Future<String?> askText(BuildContext context, String title, {String initial = ''}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Name'),
        onSubmitted: (v) => Navigator.pop(dialog, v.trim().isEmpty ? null : v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          style: TextButton.styleFrom(foregroundColor: dialog.colors.muted),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            final v = controller.text.trim();
            Navigator.pop(dialog, v.isEmpty ? null : v);
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

/// A quiet note for an empty list. It stays small so an empty screen does not feel like an error.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 30, color: c.faint),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, fontSize: 14, height: 1.4),
            ),
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

/// Play and Shuffle above a list of tracks.
class PlayAllBar extends StatelessWidget {
  const PlayAllBar(this.tracks, {super.key, this.trailing});

  final List<Track> tracks;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 8, 10),
      child: Row(
        children: [
          FilledButton.icon(
            onPressed: () => handler.playTracks(tracks),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
            icon: const Icon(Icons.play_arrow_rounded, size: 22),
            label: const Text('Play'),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            onPressed: () => handler.playTracks(tracks, shuffle: true),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
            icon: Icon(Icons.shuffle_rounded, size: 18, color: context.colors.muted),
            label: const Text('Shuffle'),
          ),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

/// The hero tag that connects an album in the grid to its big cover on the album screen.
String coverTag(String name) => 'cover:$name';

/// A list of tracks under a large cover, used for albums, artists, folders, likes and history.
class TrackListScreen extends StatefulWidget {
  const TrackListScreen({super.key, required this.title, required this.tracks, this.heroTag});

  final String title;
  final List<Track> tracks;
  final String? heroTag;

  @override
  State<TrackListScreen> createState() => _TrackListScreenState();
}

class _TrackListScreenState extends State<TrackListScreen> {
  static const _headerHeight = 330.0;
  static const _coverWidth = 228.0;

  final _opened = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final c = context.colors;
    final tracks = widget.tracks;
    final cover = tracks.isEmpty ? null : tracks.first;
    final art = SizedBox(
      width: _coverWidth,
      child: FittedBox(child: SleevedCover(track: cover, size: _coverWidth)),
    );
    final tag = widget.heroTag;
    return Scaffold(
      bottomNavigationBar: const MiniPlayerSlot(),
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: _headerHeight,
            backgroundColor: c.background,
            flexibleSpace: FlexibleSpaceBar(
              expandedTitleScale: 1.3,
              titlePadding: const EdgeInsetsDirectional.only(start: 56, end: 16, bottom: 15),
              title: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.styles.section,
              ),
              background: Aurora(
                track: cover,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 28, bottom: 56),
                    child: Center(child: tag == null ? art : Hero(tag: tag, child: art)),
                  ),
                ),
              ),
            ),
          ),
          if (tracks.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(icon: Icons.music_off_rounded, text: 'Nothing here yet'),
            )
          else ...[
            SliverToBoxAdapter(
              child: PlayAllBar(
                tracks,
                trailing: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text('${tracks.length}', style: context.styles.time),
                ),
              ),
            ),
            SliverList.builder(
              itemCount: tracks.length,
              itemBuilder: (context, i) => Reveal(
                index: i,
                since: _opened,
                child: TrackTile(
                  track: tracks[i],
                  onTap: () => handler.playTracks(tracks, index: i),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Filled in by the shell so pushed screens show the mini player too.
class MiniPlayerSlot extends StatelessWidget {
  const MiniPlayerSlot({super.key});

  static Widget Function()? builder;

  @override
  Widget build(BuildContext context) => builder?.call() ?? const SizedBox.shrink();
}
