import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';

import '../audio/handler.dart';
import '../model/store.dart';
import '../model/track.dart';
import '../net/lyrics.dart';
import 'ambient.dart';
import 'motion.dart';
import 'record.dart';
import 'theme.dart';
import 'video_screen.dart';
import 'wave_seek.dart';
import 'widgets.dart';

const _artTag = 'now-art';

/// The bar above the navigation that stays visible while browsing. It opens into the full player,
/// and swiping it sideways changes the song.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    return ValueListenableBuilder(
      valueListenable: handler.current,
      builder: (context, track, _) => AnimatedSize(
        duration: Motion.medium,
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: track == null ? const SizedBox(width: double.infinity) : _MiniBar(track: track),
      ),
    );
  }
}

class _MiniBar extends StatefulWidget {
  const _MiniBar({required this.track});

  final Track track;

  @override
  State<_MiniBar> createState() => _MiniBarState();
}

class _MiniBarState extends State<_MiniBar> {
  static const _swipe = 280.0;
  static const _swipeUp = -160.0;

  CoverHues? _hues;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_MiniBar old) {
    super.didUpdateWidget(old);
    if (old.track != widget.track) _load();
  }

  Future<void> _load() async {
    final track = widget.track;
    final hues = await coverHues(track);
    if (mounted && track == widget.track) setState(() => _hues = hues);
  }

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final track = widget.track;
    final c = context.colors;
    final styles = context.styles;
    final hues = _hues;
    return GestureDetector(
      onTap: () => PlayerRoute.open(context),
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) < _swipeUp) PlayerRoute.open(context);
      },
      onHorizontalDragEnd: (d) {
        final speed = d.primaryVelocity ?? 0;
        if (speed < -_swipe) handler.skipToNext();
        if (speed > _swipe) handler.skipToPrevious();
      },
      child: AnimatedContainer(
        duration: Motion.slow,
        margin: const EdgeInsets.fromLTRB(10, 4, 10, 4),
        decoration: BoxDecoration(
          color: hues == null ? c.raised : Color.lerp(c.raised, coverTone(hues.first, c), 0.6),
          borderRadius: BorderRadius.circular(14),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 2, 7),
              child: Row(
                children: [
                  Hero(
                    tag: _artTag,
                    transitionOnUserGestures: true,
                    child: AnimatedSwitcher(
                      duration: Motion.medium,
                      child: TrackArt(track, key: ValueKey(track.id), size: 42, radius: 8),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SwapText(track.title, style: styles.rowTitle.copyWith(fontSize: 14)),
                        SwapText(track.artist, style: styles.rowDetail.copyWith(fontSize: 12)),
                      ],
                    ),
                  ),
                  const _PlayButton(size: 30),
                  IconButton(
                    icon: Icon(Icons.skip_next_rounded, color: c.text),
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
          );
        },
      ),
    );
  }
}

/// Play and pause morph into each other, and the shape softens while music plays.
class _PlayButton extends StatelessWidget {
  const _PlayButton({this.size = 44, this.big = false});

  final double size;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final c = context.colors;
    final color = big ? c.background : c.text;
    return StreamBuilder<PlaybackState>(
      stream: handler.playbackState,
      builder: (context, snap) {
        final state = snap.data;
        final busy = state?.processingState == AudioProcessingState.loading ||
            state?.processingState == AudioProcessingState.buffering;
        final playing = state?.playing ?? false;
        final icon = TweenAnimationBuilder<double>(
          tween: Tween(end: playing ? 1 : 0),
          duration: Motion.medium,
          curve: Curves.easeInOutCubic,
          builder: (context, t, _) => AnimatedIcon(
            icon: AnimatedIcons.play_pause,
            progress: AlwaysStoppedAnimation(t),
            color: color,
            size: size,
          ),
        );
        final face = Stack(
          alignment: Alignment.center,
          children: [
            AnimatedOpacity(opacity: busy ? 0.25 : 1, duration: Motion.quick, child: icon),
            if (busy)
              SizedBox.square(
                dimension: size * 0.9,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: color),
              ),
          ],
        );
        void toggle() {
          Haptics.light();
          playing ? handler.pause() : handler.play();
        }

        if (!big) return IconButton(onPressed: toggle, icon: face);
        return Pressable(
          onTap: toggle,
          scale: 0.9,
          child: AnimatedContainer(
            duration: Motion.medium,
            curve: Curves.easeOutCubic,
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: c.text,
              borderRadius: BorderRadius.circular(playing ? 24 : 36),
            ),
            child: face,
          ),
        );
      },
    );
  }
}

/// Grows out of the mini player, and can be pulled back into it with a finger. The cover flies
/// between the two as a hero, so it reads as one object changing size.
class PlayerRoute extends PageRoute<void> {
  PlayerRoute({this.origin});

  static const _closeSpeed = 600.0;
  static const _closeShare = 0.72;
  static const _settle = Duration(milliseconds: 240);

  final Rect? origin;
  bool _dragging = false;

  static void open(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
    Navigator.of(context, rootNavigator: true).push(PlayerRoute(origin: origin));
  }

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 460);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 360);

  void startDrag() {
    _dragging = true;
    navigator?.didStartUserGesture();
  }

  void updateDrag(double share) => controller?.value -= share;

  /// Also called when a sideways swipe beats the drag to the gesture, before it ever started.
  void endDrag(double speed) {
    final motion = controller;
    final nav = navigator;
    if (!_dragging || motion == null || nav == null) return;
    _dragging = false;
    if (speed > _closeSpeed || motion.value < _closeShare) {
      nav.pop();
    } else {
      motion.animateTo(1, duration: _settle, curve: Curves.easeOutCubic);
    }
    if (!motion.isAnimating) {
      nav.didStopUserGesture();
      return;
    }
    late AnimationStatusListener finish;
    finish = (status) {
      if (status.isAnimating) return;
      nav.didStopUserGesture();
      motion.removeStatusListener(finish);
    };
    motion.addStatusListener(finish);
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) =>
      NowPlayingScreen(route: this);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final size = MediaQuery.sizeOf(context);
    final from = origin ?? Rect.fromLTWH(10, size.height - 150, size.width - 20, 64);
    final surface = context.colors.raised;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final raw = animation.value;
        // A finger moves the screen directly, so only hands-free motion gets a curve.
        final held = navigator?.userGestureInProgress ?? false;
        final t = held ? raw : Curves.easeOutCubic.transform(raw);
        return ClipPath(
          clipBehavior: raw >= 1 ? Clip.none : Clip.antiAlias,
          clipper: _GrowClipper(Rect.lerp(from, Offset.zero & size, t)!, 14 * (1 - t) + 22 * t * (1 - t)),
          child: ColoredBox(
            color: surface,
            child: Opacity(
              opacity: const Interval(0.08, 0.6, curve: Curves.easeOut).transform(raw),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class _GrowClipper extends CustomClipper<Path> {
  const _GrowClipper(this.rect, this.radius);

  final Rect rect;
  final double radius;

  @override
  Path getClip(Size size) =>
      Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));

  @override
  bool shouldReclip(_GrowClipper old) => old.rect != rect || old.radius != radius;
}

class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({super.key, required this.route});

  /// Pulling down this far closes the screen fully.
  static const _pullShare = 0.8;

  final PlayerRoute route;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final height = MediaQuery.sizeOf(context).height;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        onVerticalDragStart: (_) => route.startDrag(),
        onVerticalDragUpdate: (d) => route.updateDrag((d.primaryDelta ?? 0) / (height * _pullShare)),
        onVerticalDragEnd: (d) => route.endDrag(d.primaryVelocity ?? 0),
        onVerticalDragCancel: () => route.endDrag(0),
        child: ValueListenableBuilder(
          valueListenable: handler.current,
          builder: (context, track, _) {
            if (track == null) return const SizedBox.shrink();
            final ambient = context.select<Store, bool>((s) => s.ambient);
            return Aurora(
              track: ambient ? track : null,
              drifting: ambient,
              child: SafeArea(
                child: Column(
                  children: [
                    _TopBar(track: track),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                        child: _Deck(track: track),
                      ),
                    ),
                    _Title(track: track),
                    const SizedBox(height: 6),
                    _SeekBar(track: track),
                    const SizedBox(height: 6),
                    const _Controls(),
                    const SizedBox(height: 10),
                    _UpNext(track: track),
                    const SizedBox(height: 2),
                    const _ExtraRow(),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A sleeve with a record that slides out and spins when the music starts, and tucks back in when
/// it stops. Swipe the sleeve to change the song.
class _Deck extends StatefulWidget {
  const _Deck({required this.track});

  final Track track;

  @override
  State<_Deck> createState() => _DeckState();
}

class _DeckState extends State<_Deck> with TickerProviderStateMixin {
  static const _skipSpeed = 700.0;
  static const _skipShare = 0.26;
  static const _tilt = 0.14;
  static const _restPeek = 0.05;
  static const _playPeek = 0.2;

  late final _out = AnimationController(vsync: this, duration: const Duration(milliseconds: 720));
  late final _slide = AnimationController.unbounded(vsync: this);
  double _width = 1;

  late final _outCurve = CurvedAnimation(
    parent: _out,
    curve: Curves.easeOutBack,
    reverseCurve: Curves.easeInOutCubic,
  );

  @override
  void dispose() {
    _outCurve.dispose();
    _out.dispose();
    _slide.dispose();
    super.dispose();
  }

  void _onDrag(DragUpdateDetails d) => _slide.value += d.primaryDelta ?? 0;

  Future<void> _onDragEnd(DragEndDetails d) async {
    final handler = context.read<SeitifyHandler>();
    final speed = d.primaryVelocity ?? 0;
    final limit = _width * _skipShare;
    final next = _slide.value < -limit || speed < -_skipSpeed;
    final previous = _slide.value > limit || speed > _skipSpeed;
    if (!next && !previous) {
      await _slide.animateTo(0, duration: Motion.medium, curve: Curves.easeOutBack);
      return;
    }
    final direction = next ? -1.0 : 1.0;
    Haptics.select();
    await _slide.animateTo(direction * _width, duration: Motion.quick, curve: Curves.easeIn);
    if (!mounted) return;
    unawaited(next ? handler.skipToNext() : handler.skipToPrevious());
    _slide.value = -direction * _width;
    await _slide.animateTo(0, duration: Motion.medium, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    return StreamBuilder<PlaybackState>(
      stream: handler.playbackState,
      initialData: handler.playbackState.value,
      builder: (context, snap) {
        final playing = snap.data?.playing ?? false;
        if (Motion.off(context)) {
          _out.value = playing ? 1 : 0;
        } else if (playing && _out.status != AnimationStatus.forward && _out.value < 1) {
          _out.forward();
        } else if (!playing && _out.status != AnimationStatus.reverse && _out.value > 0) {
          _out.reverse();
        }
        return LayoutBuilder(
          builder: (context, box) {
            _width = box.maxWidth;
            final record = context.select<Store, bool>((s) => s.playerStyle == 'record');
            final reach = record ? _playPeek : 0.0;
            final side = min(box.maxWidth / (1 + reach), box.maxHeight);
            final disc = side * 0.95;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: _onDrag,
              onHorizontalDragEnd: _onDragEnd,
              child: AnimatedBuilder(
                animation: Listenable.merge([_outCurve, _slide]),
                builder: (context, _) {
                  final peek = record ? side * (_restPeek + (_playPeek - _restPeek) * _outCurve.value) : 0.0;
                  final left = (box.maxWidth - side - peek) / 2;
                  return Transform.translate(
                    offset: Offset(_slide.value, 0),
                    child: Transform.rotate(
                      angle: _slide.value / box.maxWidth * _tilt,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          if (record)
                            Positioned(
                              left: left + side + peek - disc,
                              top: (box.maxHeight - disc) / 2,
                              child: SpinningRecord(track: widget.track, size: disc, spinning: playing),
                            ),
                          Positioned(
                            left: left,
                            top: (box.maxHeight - side) / 2,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x59000000),
                                    blurRadius: 28,
                                    offset: Offset(6, 12),
                                  ),
                                ],
                              ),
                              child: Hero(
                                tag: _artTag,
                                transitionOnUserGestures: true,
                                child: TrackArt(widget.track, size: side, radius: 12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}

class _Title extends StatelessWidget {
  const _Title({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 0, 14, 0),
      child: Row(
        children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: Motion.medium,
              switchInCurve: Curves.easeOutCubic,
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.centerLeft,
                children: [...previous, ?current],
              ),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: animation.drive(Tween(begin: const Offset(0.06, 0), end: Offset.zero)),
                  child: child,
                ),
              ),
              child: Column(
                key: ValueKey(track.id),
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Marquee(
                    track.title,
                    style: TextStyle(
                      fontFamily: Fonts.display,
                      fontSize: 25,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: c.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, color: c.muted),
                  ),
                ],
              ),
            ),
          ),
          _LikeButton(track: track),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final c = context.colors;
    return Row(
      children: [
        IconButton(
          icon: Icon(Icons.keyboard_arrow_down_rounded, size: 30, color: c.text),
          onPressed: () => Navigator.pop(context),
        ),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: handler.streamLabel,
            builder: (context, label, _) => SwapText(
              track.isOnline ? label ?? 'Streaming' : (track.isVideo ? 'Video · audio only' : 'On this phone'),
              alignment: Alignment.center,
              style: TextStyle(fontSize: 12, color: c.muted, letterSpacing: 0.3),
            ),
          ),
        ),
        if (track.isOnline || track.isVideo)
          IconButton(
            tooltip: 'Watch video',
            icon: Icon(Icons.smart_display_rounded, color: c.text),
            onPressed: () {
              final at = handler.position;
              handler.pause();
              VideoScreen.open(context, track, start: at);
            },
          ),
        IconButton(
          icon: Icon(Icons.more_vert_rounded, color: c.text),
          onPressed: () => showTrackMenu(context, track),
        ),
      ],
    );
  }
}

/// The heart pops and throws a ring of sparks when a song is liked.
class _LikeButton extends StatefulWidget {
  const _LikeButton({required this.track});

  final Track track;

  @override
  State<_LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends State<_LikeButton> with SingleTickerProviderStateMixin {
  late final _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));

  static final _pop = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.4).chain(CurveTween(curve: Curves.easeOut)), weight: 28),
    TweenSequenceItem(tween: Tween(begin: 1.4, end: 1.0).chain(CurveTween(curve: Curves.elasticOut)), weight: 72),
  ]);

  @override
  void dispose() {
    _burst.dispose();
    super.dispose();
  }

  void _toggle(Store store) {
    final liking = !store.isLiked(widget.track);
    store.toggleLike(widget.track);
    if (!liking) return;
    Haptics.medium();
    if (!Motion.off(context)) _burst.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<Store>();
    final liked = store.isLiked(widget.track);
    final c = context.colors;
    return AnimatedBuilder(
      animation: _burst,
      builder: (context, _) => CustomPaint(
        painter: _SparkPainter(_burst.value, c.accent),
        child: Transform.scale(
          scale: _pop.transform(_burst.value),
          child: IconButton(
            iconSize: 26,
            color: liked ? c.accent : c.muted,
            icon: Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded),
            onPressed: () => _toggle(store),
          ),
        ),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  const _SparkPainter(this.t, this.color);

  static const _sparks = 9;

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final centre = size.center(Offset.zero);
    final eased = Curves.easeOutCubic.transform(t);
    final paint = Paint()..color = color.withValues(alpha: 1 - t);
    for (var i = 0; i < _sparks; i++) {
      final angle = i / _sparks * 2 * pi;
      final distance = 14 + 26 * eased + (i.isEven ? 6 : 0);
      canvas.drawCircle(
        centre + Offset(cos(angle), sin(angle)) * distance,
        (i.isEven ? 2.6 : 1.8) * (1 - t),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.t != t || old.color != color;
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.track});

  final Track track;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final styles = context.styles;
    return StreamBuilder<PlaybackState>(
      stream: handler.playbackState,
      initialData: handler.playbackState.value,
      builder: (context, state) => StreamBuilder<Duration?>(
        stream: handler.durationStream,
        builder: (context, durationSnap) {
          final duration = durationSnap.data ?? widget.track.duration;
          return StreamBuilder<Duration>(
            stream: handler.positionStream,
            builder: (context, positionSnap) {
              final total = duration.inMilliseconds;
              final position = positionSnap.data ?? Duration.zero;
              final share = _drag ?? (total > 0 ? position.inMilliseconds / total : 0.0);
              final value = share.clamp(0.0, 1.0);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 26),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    WaveSeek(
                      seed: widget.track.id,
                      value: value,
                      playing: state.data?.playing ?? false,
                      onChanged: total > 0 ? (v) => setState(() => _drag = v) : null,
                      onChangeEnd: total > 0
                          ? (v) {
                              handler.seek(Duration(milliseconds: (v * total).round()));
                              setState(() => _drag = null);
                            }
                          : null,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(formatDuration(Duration(milliseconds: (value * total).round())), style: styles.time),
                        Text(formatDuration(duration), style: styles.time),
                      ],
                    ),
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

class _Controls extends StatelessWidget {
  const _Controls();

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final c = context.colors;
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
                color: shuffle ? c.accent : c.muted,
                icon: const Icon(Icons.shuffle_rounded),
                onPressed: () => handler.setShuffleMode(
                    shuffle ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all),
              ),
              Pressable(
                onTap: handler.skipToPrevious,
                scale: 0.82,
                child: Icon(Icons.skip_previous_rounded, size: 44, color: c.text),
              ),
              const _PlayButton(size: 40, big: true),
              Pressable(
                onTap: handler.skipToNext,
                scale: 0.82,
                child: Icon(Icons.skip_next_rounded, size: 44, color: c.text),
              ),
              IconButton(
                color: repeat == AudioServiceRepeatMode.none ? c.muted : c.accent,
                icon: AnimatedSwitcher(
                  duration: Motion.quick,
                  child: Icon(
                    repeat == AudioServiceRepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                    key: ValueKey(repeat),
                  ),
                ),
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

/// A glance at the next song, which also opens the queue.
class _UpNext extends StatelessWidget {
  const _UpNext({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final c = context.colors;
    return ValueListenableBuilder(
      valueListenable: handler.tracks,
      builder: (context, tracks, _) {
        final next = handler.index + 1;
        final hasNext = next < tracks.length;
        return Pressable(
          scale: 0.98,
          onTap: () => _showSheet(context, const _QueueSheet()),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 4),
            child: SizedBox(
              height: 18,
              child: Row(
                children: [
                  Text(
                    hasNext ? 'Up next  ' : 'End of queue',
                    style: TextStyle(fontSize: 12, color: c.faint, fontWeight: FontWeight.w600),
                  ),
                  if (hasNext)
                    Expanded(
                      child: SwapText(tracks[next].title, style: TextStyle(fontSize: 12, color: c.muted)),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

void _showSheet(BuildContext context, Widget child) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => SizedBox(height: MediaQuery.sizeOf(context).height * 0.75, child: child),
    );

class _ExtraRow extends StatelessWidget {
  const _ExtraRow();

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _icon(context, Icons.lyrics_rounded, 'Lyrics', () => _showSheet(context, const _LyricsSheet())),
          _icon(context, Icons.queue_music_rounded, 'Queue', () => _showSheet(context, const _QueueSheet())),
          StreamBuilder<double>(
            stream: handler.speedStream,
            builder: (context, snap) {
              final speed = snap.data ?? 1;
              return TextButton(
                onPressed: () => _pickSpeed(context),
                style: TextButton.styleFrom(
                  foregroundColor: speed == 1 ? c.muted : c.accent,
                  minimumSize: const Size(48, 40),
                ),
                child: Text(_speedLabel(speed), style: const TextStyle(fontFeatures: Fonts.figures)),
              );
            },
          ),
          ListenableBuilder(
            listenable: Listenable.merge([handler.sleepAt, handler.sleepAtEnd]),
            builder: (context, _) {
              final active = handler.sleepAt.value != null || handler.sleepAtEnd.value;
              return _icon(
                context,
                active ? Icons.bedtime_rounded : Icons.bedtime_outlined,
                'Sleep timer',
                () => _pickSleep(context),
                active: active,
              );
            },
          ),
          _icon(context, Icons.equalizer_rounded, 'Equalizer', () => _showSheet(context, const _EqualizerSheet())),
        ],
      ),
    );
  }

  String _speedLabel(double speed) =>
      speed == speed.roundToDouble() ? '${speed.round()}x' : '${speed}x';

  Widget _icon(BuildContext context, IconData icon, String label, VoidCallback onTap, {bool active = false}) {
    final c = context.colors;
    return IconButton(
      tooltip: label,
      icon: Icon(icon, size: 22, color: active ? c.accent : c.muted),
      onPressed: onTap,
    );
  }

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
            if (handler.sleepAt.value != null || handler.sleepAtEnd.value)
              ListTile(
                leading: const Icon(Icons.close_rounded),
                title: Text(handler.sleepAtEnd.value
                    ? 'Cancel timer (stops after this song)'
                    : 'Cancel timer (stops at ${_clock(handler.sleepAt.value!)})'),
                onTap: () {
                  handler.setSleepTimer(null);
                  Navigator.pop(sheet);
                },
              ),
            ListTile(
              title: const Text('At the end of this song'),
              onTap: () {
                handler.setSleepTimer(null);
                handler.sleepAtEnd.value = true;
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
    final c = context.colors;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('Up next', style: context.styles.section),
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
                  color: c.raised,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  child: const Icon(Icons.delete_outline_rounded),
                ),
                child: TrackTile(
                  track: tracks[i],
                  onTap: () => handler.jumpTo(i),
                  trailing: ReorderableDragStartListener(
                    index: i,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Icon(Icons.drag_handle_rounded, color: c.faint),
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
  static const _lineHeight = 56.0;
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
      duration: Motion.slow,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final handler = context.read<SeitifyHandler>();
    final c = context.colors;
    return FutureBuilder(
      future: _lyrics,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final lines = snap.data ?? const <LyricLine>[];
        if (lines.isEmpty) {
          return const EmptyState(icon: Icons.lyrics_rounded, text: 'No lyrics found for this track');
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
                  child: AnimatedScale(
                    scale: i == active ? 1.04 : 1,
                    alignment: Alignment.centerLeft,
                    duration: Motion.medium,
                    curve: Curves.easeOutCubic,
                    child: AnimatedDefaultTextStyle(
                      duration: Motion.medium,
                      style: TextStyle(
                        fontFamily: Fonts.text,
                        fontSize: 18,
                        fontWeight: i == active ? FontWeight.w700 : FontWeight.w500,
                        color: !synced || i == active
                            ? c.text
                            : (i < active ? c.faint : c.muted),
                      ),
                      child: Text(lines[i].text, maxLines: 2, overflow: TextOverflow.ellipsis),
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
