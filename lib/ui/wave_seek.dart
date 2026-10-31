import 'dart:math';

import 'package:flutter/material.dart';

import 'motion.dart';
import 'theme.dart';

const _barWidth = 3.0;
const _barGap = 2.4;
const _height = 58.0;
const _lensReach = 9.0;

/// A seek bar drawn as a sound wave. The shape is generated from the track's id and is decoration,
/// not the real audio, which would mean downloading and decoding the whole song first.
///
/// Touching it opens a magnifying swell under the finger, which makes small seeks easier.
class WaveSeek extends StatefulWidget {
  const WaveSeek({
    super.key,
    required this.seed,
    required this.value,
    required this.playing,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String seed;

  /// Played share of the track, from 0 to 1.
  final double value;
  final bool playing;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  State<WaveSeek> createState() => _WaveSeekState();
}

class _WaveSeekState extends State<WaveSeek> with TickerProviderStateMixin {
  late final _grow = AnimationController(vsync: this, duration: Motion.slow)..forward();
  late final _lens = AnimationController(vsync: this, duration: Motion.quick);
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  double _touch = 0;

  void _sync() {
    final run = widget.playing && !MediaQuery.disableAnimationsOf(context);
    if (run && !_pulse.isAnimating) _pulse.repeat();
    if (!run && _pulse.isAnimating) _pulse.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(WaveSeek old) {
    super.didUpdateWidget(old);
    if (old.seed != widget.seed) _grow.forward(from: 0);
    _sync();
  }

  @override
  void dispose() {
    _grow.dispose();
    _lens.dispose();
    _pulse.dispose();
    super.dispose();
  }

  double _share(Offset local, double width) => (local.dx / width).clamp(0.0, 1.0);

  void _start(Offset local, double width) {
    _lens.forward();
    _touch = _share(local, width);
    widget.onChanged?.call(_touch);
  }

  void _move(Offset local, double width) {
    _touch = _share(local, width);
    widget.onChanged?.call(_touch);
  }

  void _end() {
    _lens.reverse();
    widget.onChangeEnd?.call(_touch);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      slider: true,
      label: 'Seek',
      value: '${(widget.value * 100).round()}%',
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) => _start(d.localPosition, width),
            onHorizontalDragUpdate: (d) => _move(d.localPosition, width),
            onHorizontalDragEnd: (_) => _end(),
            onHorizontalDragCancel: _end,
            onTapDown: (d) => _start(d.localPosition, width),
            onTapUp: (_) => _end(),
            onTapCancel: _end,
            child: CustomPaint(
              size: Size(width, _height),
              painter: _WavePainter(
                bars: _WaveShape.of(widget.seed, (width / (_barWidth + _barGap)).floor()),
                value: widget.value,
                played: c.accent,
                unplayed: c.text.withValues(alpha: c.isDark ? 0.2 : 0.17),
                grow: _grow,
                lens: _lens,
                pulse: _pulse,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Bar heights are remembered so a redraw never has to rebuild them.
class _WaveShape {
  static final _cache = <String, List<double>>{};

  static List<double> of(String seed, int count) => _cache.putIfAbsent('$seed#$count', () {
        final random = Random(seed.hashCode);
        final a = random.nextDouble() * 6;
        final b = random.nextDouble() * 6;
        return List.generate(count, (i) {
          final t = i / count;
          // Songs tend to build and fall, so the outline follows slow swells with quick detail.
          final swell = 0.55 + 0.3 * sin(t * 5.3 + a) * sin(t * 2.1 + b);
          final fade = min(1.0, min(t, 1 - t) * 9 + 0.25);
          return ((swell + (random.nextDouble() - 0.5) * 0.5) * fade).clamp(0.12, 1.0);
        });
      });
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.bars,
    required this.value,
    required this.played,
    required this.unplayed,
    required this.grow,
    required this.lens,
    required this.pulse,
  }) : super(repaint: Listenable.merge([grow, lens, pulse]));

  final List<double> bars;
  final double value;
  final Color played;
  final Color unplayed;
  final Animation<double> grow;
  final Animation<double> lens;
  final Animation<double> pulse;

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    final step = size.width / bars.length;
    final middle = size.height / 2;
    final head = value * bars.length;
    final turn = pulse.value * 2 * pi;
    final swell = Curves.easeOut.transform(lens.value);
    final paint = Paint()
      ..strokeWidth = _barWidth
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < bars.length; i++) {
      // Each bar rises a moment after the one before it, so a new track sweeps in from the left.
      final rise = Curves.easeOutCubic.transform(
        ((grow.value * 1.5) - i / bars.length * 0.5).clamp(0.0, 1.0),
      );
      final distance = (i + 0.5 - head).abs();
      var height = bars[i];
      if (distance < _lensReach) {
        final near = 1 - distance / _lensReach;
        height += near * near * 0.08 * (sin(turn * 2 + i * 0.9) + 1);
        height += swell * near * near * 0.75;
      }
      final half = max(_barWidth / 2, height * rise * size.height * 0.4);
      paint.color = i + 0.5 <= head ? played : unplayed;
      final x = step * (i + 0.5);
      canvas.drawLine(Offset(x, middle - half), Offset(x, middle + half), paint);
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.value != value || old.bars != bars || old.played != played || old.unplayed != unplayed;
}
