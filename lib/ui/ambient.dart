import 'dart:io';
import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../model/track.dart';
import '../native.dart';
import 'theme.dart';

const _darkLightness = 0.2;
const _darkSaturation = 0.42;
const _lightLightness = 0.84;
const _lightSaturation = 0.5;

/// Two colours from a cover, kept as hue and saturation so they can suit either theme.
class CoverHues {
  const CoverHues(this.first, this.second);

  final HSLColor first;
  final HSLColor second;
}

final _hues = <String, CoverHues>{};

Future<CoverHues?> coverHues(Track track) async {
  final known = _hues[track.id];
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
  if (image == null) return null;
  try {
    final scheme = await ColorScheme.fromImageProvider(provider: image, brightness: Brightness.dark);
    return _hues[track.id] = CoverHues(
      HSLColor.fromColor(scheme.primaryContainer),
      HSLColor.fromColor(scheme.tertiaryContainer),
    );
  } on Object catch (e) {
    debugPrint('No colours for ${track.title}: $e');
    return null;
  }
}

/// Darkened or lightened and desaturated, so that a bright cover never makes the screen glare.
Color coverTone(HSLColor hue, Palette c) => c.isDark
    ? hue.withSaturation(min(hue.saturation, _darkSaturation)).withLightness(_darkLightness).toColor()
    : hue.withSaturation(min(hue.saturation, _lightSaturation)).withLightness(_lightLightness).toColor();

/// The room a song plays in: soft pools of colour from its cover, over the plain background.
/// With [drifting] on they wander slowly, which keeps the screen alive without demanding
/// attention. It costs a repaint each frame, so it is only used while a song is on show.
class Aurora extends StatefulWidget {
  const Aurora({
    super.key,
    required this.track,
    this.drifting = false,
    this.reach = 1,
    this.child,
  });

  static const _cycle = Duration(seconds: 28);

  final Track? track;
  final bool drifting;

  /// How far down the screen the colour reaches, from 0 to 1.
  final double reach;
  final Widget? child;

  @override
  State<Aurora> createState() => _AuroraState();
}

class _AuroraState extends State<Aurora> with SingleTickerProviderStateMixin {
  late final _drift = AnimationController(vsync: this, duration: Aurora._cycle);
  CoverHues? _hues;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(Aurora old) {
    super.didUpdateWidget(old);
    if (old.track != widget.track) _load();
    _sync();
  }

  void _sync() {
    final run = widget.drifting && !MediaQuery.disableAnimationsOf(context);
    if (run && !_drift.isAnimating) _drift.repeat();
    if (!run && _drift.isAnimating) _drift.stop();
  }

  Future<void> _load() async {
    final track = widget.track;
    final hues = track == null ? null : await coverHues(track);
    if (mounted && track == widget.track) setState(() => _hues = hues);
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hues = _hues;
    final first = hues == null ? c.background : coverTone(hues.first, c);
    final second = hues == null ? c.background : coverTone(hues.second, c);
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: first),
      duration: const Duration(milliseconds: 700),
      builder: (context, one, _) => TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: second),
        duration: const Duration(milliseconds: 700),
        builder: (context, two, child) => CustomPaint(
          painter: _AuroraPainter(
            first: one ?? first,
            second: two ?? second,
            background: c.background,
            drift: _drift,
            reach: widget.reach,
          ),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter({
    required this.first,
    required this.second,
    required this.background,
    required this.drift,
    required this.reach,
  }) : super(repaint: drift);

  final Color first;
  final Color second;
  final Color background;
  final Animation<double> drift;
  final double reach;

  void _pool(Canvas canvas, Size size, Offset centre, double radius, Color color) {
    final rect = Rect.fromCircle(center: centre, radius: radius);
    final gradient = RadialGradient(colors: [color, color.withValues(alpha: 0)]);
    canvas.drawRect(Offset.zero & size, Paint()..shader = gradient.createShader(rect));
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    final turn = drift.value * 2 * pi;
    final w = size.width;
    final h = size.height * reach;
    _pool(
      canvas,
      size,
      Offset(w * (0.28 + 0.2 * sin(turn)), h * (0.1 + 0.07 * cos(turn))),
      max(w * 1.15, h * 0.7),
      first,
    );
    _pool(
      canvas,
      size,
      Offset(w * (0.82 + 0.16 * cos(turn)), h * (0.42 + 0.1 * sin(turn))),
      max(w * 0.95, h * 0.5),
      second,
    );
  }

  @override
  bool shouldRepaint(_AuroraPainter old) =>
      old.first != first ||
      old.second != second ||
      old.background != background ||
      old.reach != reach;
}
