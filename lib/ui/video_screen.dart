import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../audio/handler.dart';
import '../model/track.dart';
import '../native.dart';
import '../net/online.dart';
import 'link_sheet.dart';
import 'motion.dart';
import 'theme.dart';
import 'widgets.dart';

/// Video is watched on near-black whatever the theme, as in a cinema.
const _screen = Color(0xFF07090A);
const _onScreen = Color(0xFFF2F3F0);
const _jump = Duration(seconds: 10);
const _hideAfter = Duration(seconds: 3);
const _held = 2.0;

class VideoScreen extends StatefulWidget {
  const VideoScreen({super.key, required this.track, this.access = const {}, this.start = Duration.zero});

  final Track track;
  final Map<String, String> access;
  final Duration start;

  static Future<void> open(
    BuildContext context,
    Track track, {
    Map<String, String> access = const {},
    Duration start = Duration.zero,
  }) =>
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(builder: (_) => VideoScreen(track: track, access: access, start: start)),
      );

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  VideoPlayerController? _video;
  String? _error;
  bool _controls = true;
  bool _pip = false;
  bool _fullscreen = false;
  Timer? _hide;
  double? _scrub;

  /// Which side a double tap jumped on, shown briefly as a ripple.
  int _jumped = 0;
  Timer? _jumpFade;
  double _speedBeforeHold = 1;

  @override
  void initState() {
    super.initState();
    context.read<SeitifyHandler>().pause();
    Native.listen('pip', (active) {
      if (mounted) setState(() => _pip = active == true);
    });
    _open();
  }

  Future<void> _open() async {
    setState(() => _error = null);
    try {
      final source = await context.read<Online>().watch(widget.track, access: widget.access);
      final controller = switch (source.kind) {
        'dash' => VideoPlayerController.networkUrl(source.uri,
            formatHint: VideoFormat.dash, httpHeaders: source.headers),
        'hls' => VideoPlayerController.networkUrl(source.uri,
            formatHint: VideoFormat.hls, httpHeaders: source.headers),
        _ => source.uri.scheme == 'content'
            ? VideoPlayerController.contentUri(source.uri)
            : VideoPlayerController.networkUrl(source.uri, httpHeaders: source.headers),
      };
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      controller.addListener(_onTick);
      if (widget.start > Duration.zero) await controller.seekTo(widget.start);
      await controller.play();
      setState(() => _video = controller);
      unawaited(Native.setAutoPip(controller.value.size));
      unawaited(Native.keepScreenOn(true));
      _scheduleHide();
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  void _onTick() {
    final video = _video;
    if (video == null) return;
    // Rebuilds for position changes are driven by the controller listenables below.
    if (video.value.hasError && _error == null) setState(() => _error = video.value.errorDescription);
  }

  @override
  void dispose() {
    _hide?.cancel();
    _jumpFade?.cancel();
    _video?.removeListener(_onTick);
    _video?.dispose();
    unawaited(Native.setAutoPip(null));
    unawaited(Native.keepScreenOn(false));
    Native.listen('pip', (_) {});
    SystemChrome.setPreferredOrientations([]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(_hideAfter, () {
      if (mounted && (_video?.value.isPlaying ?? false)) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls) _scheduleHide();
  }

  Future<void> _togglePlay() async {
    final video = _video;
    if (video == null) return;
    Haptics.light();
    video.value.isPlaying ? await video.pause() : await video.play();
    unawaited(Native.keepScreenOn(video.value.isPlaying));
    setState(() => _controls = true);
    _scheduleHide();
  }

  Future<void> _seekBy(Duration offset) async {
    final video = _video;
    if (video == null) return;
    final target = video.value.position + offset;
    await video.seekTo(target < Duration.zero ? Duration.zero : target);
  }

  void _doubleTap(TapDownDetails details, double width) {
    final forward = details.localPosition.dx > width / 2;
    Haptics.select();
    _seekBy(forward ? _jump : -_jump);
    _jumpFade?.cancel();
    setState(() => _jumped = forward ? 1 : -1);
    _jumpFade = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _jumped = 0);
    });
  }

  Future<void> _fullscreenToggle() async {
    final video = _video;
    final wide = video == null || video.value.aspectRatio >= 1;
    _fullscreen = !_fullscreen;
    if (_fullscreen) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      if (wide) {
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      }
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
      await SystemChrome.setPreferredOrientations([]);
    }
    if (mounted) setState(() {});
  }

  /// Hands over to the music player at the same moment, so it keeps going with the screen off.
  Future<void> _asAudio() async {
    final position = _video?.value.position ?? Duration.zero;
    final handler = context.read<SeitifyHandler>();
    await _video?.pause();
    if (!mounted) return;
    Navigator.of(context).pop();
    await handler.playTracks([widget.track], start: position);
  }

  void _menu() {
    final video = _video;
    showModalBottomSheet(
      context: context,
      builder: (sheet) => SafeArea(
        child: Wrap(
          children: [
            if (video != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final speed in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
                      ChoiceChip(
                        label: Text(speed == speed.roundToDouble() ? '${speed.round()}x' : '${speed}x'),
                        selected: video.value.playbackSpeed == speed,
                        onSelected: (_) {
                          video.setPlaybackSpeed(speed);
                          Navigator.pop(sheet);
                        },
                      ),
                  ],
                ),
              ),
            ListTile(
              leading: const Icon(Icons.headphones_rounded),
              title: const Text('Keep listening as audio'),
              subtitle: const Text('Carries on from here, even with the screen off'),
              onTap: () {
                Navigator.pop(sheet);
                _asAudio();
              },
            ),
            if (widget.track.isOnline)
              ListTile(
                leading: const Icon(Icons.download_rounded),
                title: const Text('Save this video'),
                onTap: () {
                  Navigator.pop(sheet);
                  showLinkSheet(context, widget.track.uri, access: widget.access);
                },
              ),
            if (video != null)
              ListTile(
                leading: const Icon(Icons.picture_in_picture_alt_rounded),
                title: const Text('Floating window'),
                onTap: () {
                  Navigator.pop(sheet);
                  Native.enterPip(video.value.size);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final picture = video == null
        ? const SizedBox.shrink()
        : Center(
            child: AspectRatio(aspectRatio: video.value.aspectRatio, child: VideoPlayer(video)),
          );
    // In a floating window there is room for the picture and nothing else.
    if (_pip) return ColoredBox(color: _screen, child: picture);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: _screen,
        body: LayoutBuilder(
          builder: (context, box) => Stack(
            fit: StackFit.expand,
            children: [
              if (video == null) _Waiting(track: widget.track, error: _error, onRetry: _open, onAudio: _asAudio),
              picture,
              if (video != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggleControls,
                  onDoubleTapDown: (d) => _doubleTap(d, box.maxWidth),
                  onDoubleTap: () {},
                  onLongPressStart: (_) {
                    _speedBeforeHold = video.value.playbackSpeed;
                    Haptics.medium();
                    video.setPlaybackSpeed(_held);
                  },
                  onLongPressEnd: (_) => video.setPlaybackSpeed(_speedBeforeHold),
                  onHorizontalDragStart: (_) => setState(() {
                    _controls = true;
                    _scrub = video.value.position.inMilliseconds.toDouble();
                  }),
                  onHorizontalDragUpdate: (d) {
                    final total = video.value.duration.inMilliseconds.toDouble();
                    // Crossing the whole screen covers two minutes, fine enough to aim.
                    final step = 120000 / box.maxWidth;
                    setState(() => _scrub = ((_scrub ?? 0) + d.primaryDelta! * step).clamp(0, total));
                  },
                  onHorizontalDragEnd: (_) {
                    final target = _scrub;
                    setState(() => _scrub = null);
                    if (target != null) video.seekTo(Duration(milliseconds: target.round()));
                    _scheduleHide();
                  },
                ),
              if (_jumped != 0) _JumpRipple(forward: _jumped > 0),
              if (video != null)
                IgnorePointer(
                  ignoring: !_controls,
                  child: AnimatedOpacity(
                    opacity: _controls ? 1 : 0,
                    duration: Motion.medium,
                    child: _Controls(
                      video: video,
                      track: widget.track,
                      scrub: _scrub,
                      fullscreen: _fullscreen,
                      onPlay: _togglePlay,
                      onBack: () => _seekBy(-_jump),
                      onForward: () => _seekBy(_jump),
                      onMenu: _menu,
                      onFullscreen: _fullscreenToggle,
                      onSeek: (to) {
                        video.seekTo(to);
                        _scheduleHide();
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.track, required this.error, required this.onRetry, required this.onAudio});

  final Track track;
  final String? error;
  final VoidCallback onRetry;
  final VoidCallback onAudio;

  @override
  Widget build(BuildContext context) {
    final failed = error;
    return SafeArea(
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              icon: const Icon(Icons.keyboard_arrow_down_rounded, color: _onScreen, size: 30),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          const Spacer(),
          Opacity(opacity: failed == null ? 0.55 : 0.3, child: TrackArt(track, size: 140, radius: 14)),
          const SizedBox(height: 22),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              track.title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: _onScreen, fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 18),
          if (failed == null)
            const SizedBox.square(
              dimension: 26,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: _onScreen),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                'This video will not play here. $failed',
                textAlign: TextAlign.center,
                style: TextStyle(color: _onScreen.withValues(alpha: 0.7), fontSize: 14, height: 1.4),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: onRetry,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _onScreen,
                    side: BorderSide(color: _onScreen.withValues(alpha: 0.3)),
                  ),
                  child: const Text('Try again'),
                ),
                const SizedBox(width: 10),
                TextButton(
                  onPressed: onAudio,
                  style: TextButton.styleFrom(foregroundColor: _onScreen),
                  child: const Text('Play as audio'),
                ),
              ],
            ),
          ],
          const Spacer(flex: 2),
        ],
      ),
    );
  }
}

class _JumpRipple extends StatelessWidget {
  const _JumpRipple({required this.forward});

  final bool forward;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Align(
          alignment: forward ? Alignment.centerRight : Alignment.centerLeft,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.6, end: 1),
            duration: Motion.medium,
            curve: Curves.easeOutBack,
            builder: (context, t, child) => Transform.scale(scale: t, child: child),
            child: Container(
              width: 150,
              height: 150,
              margin: const EdgeInsets.symmetric(horizontal: 24),
              decoration: BoxDecoration(color: _onScreen.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded, color: _onScreen, size: 30),
                  const SizedBox(height: 4),
                  Text('${_jump.inSeconds}s', style: const TextStyle(color: _onScreen, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ),
        ),
      );
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.video,
    required this.track,
    required this.scrub,
    required this.fullscreen,
    required this.onPlay,
    required this.onBack,
    required this.onForward,
    required this.onMenu,
    required this.onFullscreen,
    required this.onSeek,
  });

  final VideoPlayerController video;
  final Track track;
  final double? scrub;
  final bool fullscreen;
  final VoidCallback onPlay;
  final VoidCallback onBack;
  final VoidCallback onForward;
  final VoidCallback onMenu;
  final VoidCallback onFullscreen;
  final ValueChanged<Duration> onSeek;

  @override
  Widget build(BuildContext context) {
    final accent = context.colors.accent;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xB3000000), Color(0x00000000), Color(0x00000000), Color(0xCC000000)],
          stops: [0, 0.28, 0.62, 1],
        ),
      ),
      child: SafeArea(
        child: ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: video,
          builder: (context, value, _) {
            final total = value.duration.inMilliseconds;
            final shown = scrub?.round() ?? value.position.inMilliseconds;
            final buffered = value.buffered.isEmpty ? 0 : value.buffered.last.end.inMilliseconds;
            return Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.keyboard_arrow_down_rounded, color: _onScreen, size: 30),
                      onPressed: () => Navigator.pop(context),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Marquee(
                            track.title,
                            style: const TextStyle(color: _onScreen, fontSize: 15, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: _onScreen.withValues(alpha: 0.7), fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.more_vert_rounded, color: _onScreen),
                      onPressed: onMenu,
                    ),
                  ],
                ),
                const Spacer(),
                if (scrub != null)
                  Text(
                    formatDuration(Duration(milliseconds: shown)),
                    style: const TextStyle(
                      color: _onScreen,
                      fontSize: 34,
                      fontWeight: FontWeight.w700,
                      fontFeatures: Fonts.figures,
                    ),
                  )
                else
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _Round(icon: Icons.replay_10_rounded, size: 52, onTap: onBack),
                      const SizedBox(width: 26),
                      _Round(
                        icon: value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        size: 74,
                        filled: true,
                        busy: value.isBuffering,
                        onTap: onPlay,
                      ),
                      const SizedBox(width: 26),
                      _Round(icon: Icons.forward_10_rounded, size: 52, onTap: onForward),
                    ],
                  ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 6, 4),
                  child: Row(
                    children: [
                      Text(
                        '${formatDuration(Duration(milliseconds: shown))} / ${formatDuration(value.duration)}',
                        style: const TextStyle(color: _onScreen, fontSize: 12, fontFeatures: Fonts.figures),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: Icon(
                          fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                          color: _onScreen,
                        ),
                        onPressed: onFullscreen,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: SliderTheme(
                    data: SliderThemeData(
                      trackHeight: 3,
                      activeTrackColor: accent,
                      inactiveTrackColor: _onScreen.withValues(alpha: 0.22),
                      secondaryActiveTrackColor: _onScreen.withValues(alpha: 0.45),
                      thumbColor: _onScreen,
                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
                    ),
                    child: Slider(
                      max: total > 0 ? total.toDouble() : 1,
                      value: shown.clamp(0, total > 0 ? total : 1).toDouble(),
                      secondaryTrackValue: buffered.clamp(0, total > 0 ? total : 1).toDouble(),
                      onChanged: total > 0 ? (v) => onSeek(Duration(milliseconds: v.round())) : null,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Round extends StatelessWidget {
  const _Round({
    required this.icon,
    required this.size,
    required this.onTap,
    this.filled = false,
    this.busy = false,
  });

  final IconData icon;
  final double size;
  final VoidCallback onTap;
  final bool filled;
  final bool busy;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        scale: 0.88,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: filled ? _onScreen.withValues(alpha: 0.16) : Colors.transparent,
            shape: BoxShape.circle,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(icon, color: _onScreen, size: size * (filled ? 0.56 : 0.6)),
              if (busy)
                SizedBox.square(
                  dimension: size - 6,
                  child: const CircularProgressIndicator(strokeWidth: 2, color: _onScreen),
                ),
            ],
          ),
        ),
      );
}
