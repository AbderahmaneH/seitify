import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';

import '../audio/handler.dart';
import '../model/store.dart';
import '../model/track.dart';
import '../native.dart';
import '../net/lyrics.dart';
import 'theme.dart';
import 'widgets.dart';

const _tintLightness = 0.2;
const _tintMaxSaturation = 0.42;

final _tints = <String, Color>{};

/// A quiet colour taken from the cover. It is darkened and desaturated so that a bright cover
/// never makes the screen glare.
Future<Color> _tintOf(Track track) async {
  final known = _tints[track.id];
  if (known != null) return known;
  final ImageProvider? image;
  if (track.thumbnail != null) {
    image = CachedNetworkImageProvider(track.thumbnail!);
  } else if (track.isOnline) {
    image = null;
  } else {
    final path = await Native.artwork(track.uri, track.id);
    image = path == null ? null : FileImage(File(path));
  }
  if (image == null) return Palette.raised;
  try {
    final scheme = await ColorScheme.fromImageProvider(provider: image, brightness: Brightness.dark);
    final hsl = HSLColor.fromColor(scheme.primaryContainer);
    return _tints[track.id] = hsl
        .withSaturation(min(hsl.saturation, _tintMaxSaturation))
        .withLightness(_tintLightness)
        .toColor();
  } on Object catch (e) {
    debugPrint('No tint for ${track.title}: $e');
    return Palette.raised;
  }
}

/// The bar above the navigation that stays visible while browsing.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    return ValueListenableBuilder(
      valueListenable: handler.current,
      builder: (context, track, _) {
        if (track == null) return const SizedBox.shrink();
        return GestureDetector(
          onTap: () => Navigator.of(context, rootNavigator: true).push(NowPlayingScreen.route()),
          child: Container(
            margin: const EdgeInsets.fromLTRB(10, 4, 10, 4),
            decoration: BoxDecoration(
              color: Palette.raised,
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 7, 2, 7),
                  child: Row(
                    children: [
                      TrackArt(track, size: 42, radius: 7),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Styles.rowTitle.copyWith(fontSize: 14)),
                            Text(track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Styles.rowDetail.copyWith(fontSize: 12)),
                          ],
                        ),
                      ),
                      const _PlayButton(size: 30),
                      IconButton(
                        icon: const Icon(Icons.skip_next_rounded, color: Palette.text),
                        onPressed: handler.skipToNext,
                      ),
                    ],
                  ),
                ),
                const _MiniProgress(),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MiniProgress extends StatelessWidget {
  const _MiniProgress();

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    return StreamBuilder<Duration>(
      stream: handler.positionStream,
      builder: (context, position) => StreamBuilder<Duration?>(
        stream: handler.durationStream,
        builder: (context, duration) {
          final total = duration.data?.inMilliseconds ?? 0;
          final value = total == 0 ? 0.0 : (position.data?.inMilliseconds ?? 0) / total;
          return LinearProgressIndicator(
            value: value.clamp(0.0, 1.0),
            minHeight: 2,
            backgroundColor: Colors.transparent,
            color: Palette.accent,
          );
        },
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({this.size = 44, this.color = Palette.text});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    return StreamBuilder<PlaybackState>(
      stream: handler.playbackState,
      builder: (context, snap) {
        final state = snap.data;
        final busy = state?.processingState == AudioProcessingState.loading ||
            state?.processingState == AudioProcessingState.buffering;
        final playing = state?.playing ?? false;
        if (busy) {
          return SizedBox.square(
            dimension: size + 16,
            child: Padding(
              padding: EdgeInsets.all(size * 0.35),
              child: CircularProgressIndicator(strokeWidth: 2.5, color: color),
            ),
          );
        }
        return IconButton(
          iconSize: size,
          color: color,
          icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
          onPressed: playing ? handler.pause : handler.play,
        );
      },
    );
  }
}

class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({super.key});

  static Route<void> route() => PageRouteBuilder(
        pageBuilder: (_, _, _) => const NowPlayingScreen(),
        transitionsBuilder: (_, animation, _, child) => SlideTransition(
          position: Tween(begin: const Offset(0, 1), end: Offset.zero)
              .chain(CurveTween(curve: Curves.easeOutCubic))
              .animate(animation),
          child: child,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    return Scaffold(
      body: ValueListenableBuilder(
        valueListenable: handler.current,
        builder: (context, track, _) {
          if (track == null) return const SizedBox.shrink();
          return _Tinted(
            track: track,
            child: SafeArea(
              child: Column(
                children: [
                  _TopBar(track: track),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(28, 10, 28, 18),
                      child: Center(
                        child: LayoutBuilder(
                          builder: (context, box) => DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: const [
                                BoxShadow(color: Color(0x66000000), blurRadius: 32, offset: Offset(0, 14)),
                              ],
                            ),
                            child: TrackArt(track, size: box.biggest.shortestSide, radius: 14),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(28, 0, 16, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: Fonts.display,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3,
                                    color: Palette.text,
                                  )),
                              const SizedBox(height: 3),
                              Text(track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 15, color: Palette.muted)),
                            ],
                          ),
                        ),
                        _LikeButton(track: track),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  const _SeekBar(),
                  const SizedBox(height: 4),
                  const _Controls(),
                  const SizedBox(height: 10),
                  const _ExtraRow(),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Fades the background to the colour of each new cover.
class _Tinted extends StatefulWidget {
  const _Tinted({required this.track, required this.child});

  final Track track;
  final Widget child;

  @override
  State<_Tinted> createState() => _TintedState();
}

class _TintedState extends State<_Tinted> {
  Color _tint = Palette.raised;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_Tinted old) {
    super.didUpdateWidget(old);
    if (old.track != widget.track) _load();
  }

  Future<void> _load() async {
    final track = widget.track;
    final tint = await _tintOf(track);
    if (mounted && track == widget.track) setState(() => _tint = tint);
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: _tint),
        duration: const Duration(milliseconds: 500),
        builder: (context, color, child) => DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color ?? _tint, Palette.background],
              stops: const [0, 0.78],
            ),
          ),
          child: child,
        ),
        child: widget.child,
      );
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    return Row(
      children: [
        IconButton(
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30, color: Palette.text),
          onPressed: () => Navigator.pop(context),
        ),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: handler.streamLabel,
            builder: (context, label, _) => Text(
              track.isOnline ? label ?? 'Streaming' : (track.isVideo ? 'Video · audio only' : 'On this phone'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Palette.muted, letterSpacing: 0.3),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.more_vert_rounded, color: Palette.text),
          onPressed: () => showTrackMenu(context, track),
        ),
      ],
    );
  }
}

class _LikeButton extends StatelessWidget {
  const _LikeButton({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    final liked = store.isLiked(track);
    return IconButton(
      iconSize: 26,
      color: liked ? Palette.accent : Palette.muted,
      icon: Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded),
      onPressed: () => store.toggleLike(track),
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar();

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    return StreamBuilder<Duration?>(
      stream: handler.durationStream,
      builder: (context, durationSnap) {
        final fallback = handler.current.value?.duration ?? Duration.zero;
        final duration = durationSnap.data ?? fallback;
        return StreamBuilder<Duration>(
          stream: handler.positionStream,
          builder: (context, positionSnap) {
            final max = duration.inMilliseconds.toDouble();
            final position = positionSnap.data ?? Duration.zero;
            final value = (_drag ?? position.inMilliseconds.toDouble()).clamp(0.0, max > 0 ? max : 1.0);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Slider(
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 10),
                  max: max > 0 ? max : 1,
                  value: value,
                  onChanged: max > 0 ? (v) => setState(() => _drag = v) : null,
                  onChangeEnd: (v) {
                    handler.seek(Duration(milliseconds: v.round()));
                    setState(() => _drag = null);
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(formatDuration(Duration(milliseconds: value.round())), style: Styles.time),
                      Text(formatDuration(duration), style: Styles.time),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls();

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    return StreamBuilder<PlaybackState>(
      stream: handler.playbackState,
      builder: (context, snap) {
        final shuffle = snap.data?.shuffleMode == AudioServiceShuffleMode.all;
        final repeat = snap.data?.repeatMode ?? AudioServiceRepeatMode.none;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                color: shuffle ? Palette.accent : Palette.muted,
                icon: const Icon(Icons.shuffle_rounded),
                onPressed: () => handler.setShuffleMode(
                    shuffle ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all),
              ),
              IconButton(
                iconSize: 42,
                color: Palette.text,
                icon: const Icon(Icons.skip_previous_rounded),
                onPressed: handler.skipToPrevious,
              ),
              Container(
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Palette.text),
                child: const _PlayButton(size: 44, color: Palette.background),
              ),
              IconButton(
                iconSize: 42,
                color: Palette.text,
                icon: const Icon(Icons.skip_next_rounded),
                onPressed: handler.skipToNext,
              ),
              IconButton(
                color: repeat == AudioServiceRepeatMode.none ? Palette.muted : Palette.accent,
                icon: Icon(repeat == AudioServiceRepeatMode.one
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded),
                onPressed: () => handler.setRepeatMode(switch (repeat) {
                  AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
                  AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
                  _ => AudioServiceRepeatMode.none,
                }),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ExtraRow extends StatelessWidget {
  const _ExtraRow();

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _icon(Icons.lyrics_rounded, 'Lyrics', () => _sheet(context, const _LyricsSheet())),
          _icon(Icons.queue_music_rounded, 'Queue', () => _sheet(context, const _QueueSheet())),
          StreamBuilder<double>(
            stream: handler.speedStream,
            builder: (context, snap) {
              final speed = snap.data ?? 1;
              return TextButton(
                onPressed: () => _pickSpeed(context),
                style: TextButton.styleFrom(
                  foregroundColor: speed == 1 ? Palette.muted : Palette.accent,
                  minimumSize: const Size(48, 40),
                ),
                child: Text(_speedLabel(speed), style: const TextStyle(fontFeatures: Fonts.figures)),
              );
            },
          ),
          ValueListenableBuilder(
            valueListenable: handler.sleepAt,
            builder: (context, at, _) => _icon(
              at == null ? Icons.bedtime_outlined : Icons.bedtime_rounded,
              'Sleep timer',
              () => _pickSleep(context),
              active: at != null,
            ),
          ),
          _icon(Icons.equalizer_rounded, 'Equalizer', () => _sheet(context, const _EqualizerSheet())),
        ],
      ),
    );
  }

  String _speedLabel(double speed) =>
      speed == speed.roundToDouble() ? '${speed.round()}x' : '${speed}x';

  Widget _icon(IconData icon, String label, VoidCallback onTap, {bool active = false}) => IconButton(
        tooltip: label,
        icon: Icon(icon, size: 22, color: active ? Palette.accent : Palette.muted),
        onPressed: onTap,
      );

  void _sheet(BuildContext context, Widget child) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => SizedBox(height: MediaQuery.sizeOf(context).height * 0.75, child: child),
      );

  void _pickSpeed(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    showModalBottomSheet(
      context: context,
      builder: (sheet) => SafeArea(
        child: Wrap(
          children: [
            for (final speed in const [0.75, 1.0, 1.25, 1.5, 2.0])
              ListTile(
                title: Text(_speedLabel(speed)),
                onTap: () {
                  handler.setSpeed(speed);
                  Navigator.pop(sheet);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _pickSleep(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    showModalBottomSheet(
      context: context,
      builder: (sheet) => SafeArea(
        child: Wrap(
          children: [
            if (handler.sleepAt.value != null)
              ListTile(
                leading: const Icon(Icons.close_rounded),
                title: Text('Cancel timer (stops at ${_clock(handler.sleepAt.value!)})'),
                onTap: () {
                  handler.setSleepTimer(null);
                  Navigator.pop(sheet);
                },
              ),
            for (final minutes in const [15, 30, 45, 60, 90])
              ListTile(
                title: Text('Stop after $minutes minutes'),
                onTap: () {
                  handler.setSleepTimer(Duration(minutes: minutes));
                  Navigator.pop(sheet);
                },
              ),
          ],
        ),
      ),
    );
  }

  String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

class _QueueSheet extends StatelessWidget {
  const _QueueSheet();

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('Up next', style: Styles.section),
        ),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: handler.tracks,
            builder: (context, tracks, _) => ReorderableListView.builder(
              itemCount: tracks.length,
              onReorder: (from, to) => handler.moveItem(from, to > from ? to - 1 : to),
              itemBuilder: (context, i) => Dismissible(
                key: ValueKey('${tracks[i].id}#$i'),
                direction: i == handler.index ? DismissDirection.none : DismissDirection.endToStart,
                onDismissed: (_) => handler.removeAt(i),
                background: Container(
                  color: Palette.raised,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  child: const Icon(Icons.delete_outline_rounded),
                ),
                child: TrackTile(
                  track: tracks[i],
                  onTap: () => handler.jumpTo(i),
                  trailing: ReorderableDragStartListener(
                    index: i,
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.drag_handle_rounded, color: Palette.faint),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LyricsSheet extends StatefulWidget {
  const _LyricsSheet();

  @override
  State<_LyricsSheet> createState() => _LyricsSheetState();
}

class _LyricsSheetState extends State<_LyricsSheet> {
  static const _lineHeight = 52.0;
  final _scroll = ScrollController();
  int _line = -1;
  late Future<List<LyricLine>> _lyrics;
  Track? _track;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _track = context.read<SeitifyHandler>().current.value;
    _lyrics = _track == null ? Future.value([]) : fetchLyrics(_track!);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _follow(int line) {
    if (line == _line || !_scroll.hasClients) return;
    _line = line;
    _scroll.animateTo(
      (line * _lineHeight - 150).clamp(0.0, _scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    return FutureBuilder(
      future: _lyrics,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final lines = snap.data ?? const <LyricLine>[];
        if (lines.isEmpty) {
          return const EmptyState(icon: Icons.lyrics_outlined, text: 'No lyrics found for this track');
        }
        final synced = lines.first.time != null;
        return StreamBuilder<Duration>(
          stream: synced ? handler.positionStream : null,
          builder: (context, position) {
            final now = position.data ?? Duration.zero;
            final active = synced ? lines.lastIndexWhere((l) => l.time! <= now) : -1;
            if (active >= 0) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _follow(active));
            }
            return ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              itemCount: lines.length,
              itemExtent: _lineHeight,
              itemBuilder: (context, i) => GestureDetector(
                onTap: synced ? () => handler.seek(lines[i].time!) : null,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    lines[i].text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: i == active ? FontWeight.w700 : FontWeight.w400,
                      color: !synced || i == active ? Palette.text : Palette.faint,
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _EqualizerSheet extends StatefulWidget {
  const _EqualizerSheet();

  @override
  State<_EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends State<_EqualizerSheet> {
  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final store = context.watch<Store>();
    if (!handler.isLoaded) {
      return const EmptyState(
        icon: Icons.equalizer_rounded,
        text: 'Start playing something to use the equalizer',
      );
    }
    return Column(
      children: [
        SwitchListTile(
          title: const Text('Equalizer'),
          value: store.eqEnabled,
          onChanged: (on) => handler.setEqualizerEnabled(on),
        ),
        Expanded(
          child: FutureBuilder<AndroidEqualizerParameters>(
            future: handler.equalizer.parameters,
            builder: (context, snap) {
              final params = snap.data;
              if (snap.hasError) {
                return const EmptyState(
                  icon: Icons.equalizer_rounded,
                  text: 'This phone has no equalizer',
                );
              }
              if (params == null) return const Center(child: CircularProgressIndicator());
              return ListView(
                children: [
                  for (final (i, band) in params.bands.indexed)
                    StreamBuilder<double>(
                      stream: band.gainStream,
                      initialData: band.gain,
                      builder: (context, gain) => ListTile(
                        title: Text(_frequency(band.centerFrequency)),
                        subtitle: Slider(
                          min: params.minDecibels,
                          max: params.maxDecibels,
                          value: (gain.data ?? 0).clamp(params.minDecibels, params.maxDecibels),
                          onChanged: store.eqEnabled ? band.setGain : null,
                          onChangeEnd: (v) => store.update((s) {
                            final gains = [for (final b in params.bands) b.gain];
                            gains[i] = v;
                            s.eqGains = gains;
                          }),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  String _frequency(double hz) =>
      hz >= 1000 ? '${(hz / 1000).toStringAsFixed(hz >= 10000 ? 0 : 1)} kHz' : '${hz.round()} Hz';
}
