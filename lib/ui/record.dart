import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../model/track.dart';
import 'motion.dart';
import 'widgets.dart';

const _vinyl = Color(0xFF121416);
const _groove = Color(0x12FFFFFF);
const _grooves = 26;

/// Lighter streaks in the pressing, as start angle, length and distance from the centre. A perfect
/// disc looks the same at every angle, and these are what make the spin visible past the sleeve.
const _marks = [(0.3, 0.9, 0.86), (2.4, 0.7, 0.78), (4.2, 1.1, 0.9), (5.4, 0.5, 0.72)];
const _markColor = Color(0x26FFFFFF);

/// 33⅓ turns a minute, the speed of a real LP.
const _spinPerSecond = 2 * pi * 33.3 / 60;

/// How quickly the platter reaches speed or runs down. Lower is heavier.
const _inertia = 2.6;

const _labelShare = 0.38;

/// The black disc on its own, without the spinning label. Light enough for a scrolling grid.
class RecordDisc extends StatelessWidget {
  const RecordDisc({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: const _DiscPainter(),
        foregroundPainter: const _SheenPainter(),
      );
}

class _DiscPainter extends CustomPainter {
  const _DiscPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.width / 2;
    canvas.drawCircle(centre, radius, Paint()..color = _vinyl);
    final line = Paint()
      ..color = _groove
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(0.6, radius / 180);
    for (var i = 0; i < _grooves; i++) {
      final r = radius * (_labelShare + 0.04 + (0.94 - _labelShare - 0.04) * i / _grooves);
      canvas.drawCircle(centre, r, line);
    }
    final mark = Paint()
      ..color = _markColor
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = radius * 0.03;
    for (final (start, length, distance) in _marks) {
      canvas.drawArc(
        Rect.fromCircle(center: centre, radius: radius * distance),
        start,
        length,
        false,
        mark,
      );
    }
    // A wider gap between tracks, as on a real pressing.
    canvas.drawCircle(
      centre,
      radius * 0.7,
      Paint()
        ..color = _vinyl
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.012,
    );
  }

  @override
  bool shouldRepaint(_DiscPainter old) => false;
}

/// The light on a record stays still while the record turns under it, so this is painted on top
/// of the rotating part. That one detail is most of what makes the spin look real.
class _SheenPainter extends CustomPainter {
  const _SheenPainter();

  static const _shine = Color(0x24FFFFFF);
  static const _clear = Color(0x00FFFFFF);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final centre = rect.center;
    final radius = size.width / 2;
    final shine = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [_clear, _shine, _clear, _clear, _shine, _clear],
      stops: [0.14, 0.26, 0.38, 0.62, 0.74, 0.86],
    ).createShader(rect);
    final ring = Path()
      ..addOval(Rect.fromCircle(center: centre, radius: radius))
      ..addOval(Rect.fromCircle(center: centre, radius: radius * _labelShare))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(ring, Paint()..shader = shine);
  }

  @override
  bool shouldRepaint(_SheenPainter old) => false;
}

/// A record with the track's cover as its centre label. It speeds up and runs down with some
/// weight, the way a turntable does, instead of starting and stopping dead.
class SpinningRecord extends StatefulWidget {
  const SpinningRecord({super.key, required this.track, required this.size, required this.spinning});

  final Track track;
  final double size;
  final bool spinning;

  @override
  State<SpinningRecord> createState() => _SpinningRecordState();
}

class _SpinningRecordState extends State<SpinningRecord> with SingleTickerProviderStateMixin {
  final _angle = ValueNotifier<double>(0);
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  double _speed = 0;

  bool get _wanted => widget.spinning && !Motion.off(context);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
  }

  void _tick(Duration now) {
    final seconds = (now - _last).inMicroseconds / Duration.microsecondsPerSecond;
    _last = now;
    final target = _wanted ? _spinPerSecond : 0.0;
    _speed += (target - _speed) * (1 - exp(-seconds * _inertia));
    _angle.value = (_angle.value + _speed * seconds) % (2 * pi);
    if (!_wanted && _speed < 0.02) {
      _speed = 0;
      _ticker.stop();
    }
  }

  void _sync() {
    if (_wanted && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SpinningRecord old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _angle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final label = size * _labelShare;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ValueListenableBuilder(
            valueListenable: _angle,
            builder: (context, angle, child) => Transform.rotate(angle: angle, child: child),
            child: RepaintBoundary(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(size: Size.square(size), painter: const _DiscPainter()),
                  TrackArt(widget.track, size: label, radius: label / 2),
                  Container(
                    width: size * 0.028,
                    height: size * 0.028,
                    decoration: const BoxDecoration(color: _vinyl, shape: BoxShape.circle),
                  ),
                ],
              ),
            ),
          ),
          IgnorePointer(
            child: CustomPaint(size: Size.square(size), painter: const _SheenPainter()),
          ),
        ],
      ),
    );
  }
}

/// A record with the track's cover as its label, standing still.
class SpinningRecordStill extends StatelessWidget {
  const SpinningRecordStill({super.key, required this.track, required this.size});

  final Track track;
  final double size;

  @override
  Widget build(BuildContext context) {
    final label = size * _labelShare;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RecordDisc(size: size),
          TrackArt(track, size: label, radius: label / 2),
        ],
      ),
    );
  }
}

/// A cover with the edge of its record showing, used wherever albums are shown as objects.
class SleevedCover extends StatelessWidget {
  const SleevedCover({super.key, required this.track, required this.size, this.peek = 0.1});

  final Track? track;
  final double size;

  /// How much of the record shows past the sleeve, as a share of the sleeve's width.
  final double peek;

  @override
  Widget build(BuildContext context) {
    final sleeve = size / (1 + peek);
    final disc = sleeve * 0.94;
    return SizedBox(
      width: size,
      height: sleeve,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Positioned(right: 0, child: RecordDisc(size: disc)),
          TrackArt(track, size: sleeve, radius: 10),
        ],
      ),
    );
  }
}
