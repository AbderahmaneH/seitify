import 'package:flutter/material.dart';

import 'motion.dart';
import 'theme.dart';

/// The logo writes itself once at launch, then lifts away. It never blocks the app: taps pass
/// straight through, and the screens underneath are already loading.
class Intro extends StatefulWidget {
  const Intro({super.key, required this.child});

  final Widget child;

  @override
  State<Intro> createState() => _IntroState();
}

class _IntroState extends State<Intro> with SingleTickerProviderStateMixin {
  late final _play = AnimationController(vsync: this, duration: const Duration(milliseconds: 1150));
  bool _done = false;

  static const _fade = Interval(0.74, 1, curve: Curves.easeIn);

  @override
  void initState() {
    super.initState();
    _play.forward().whenComplete(() {
      if (mounted) setState(() => _done = true);
    });
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (_done || Motion.off(context)) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        IgnorePointer(
          child: AnimatedBuilder(
            animation: _play,
            builder: (context, _) {
              final fade = 1 - _fade.transform(_play.value);
              return Opacity(
                opacity: fade,
                child: ColoredBox(
                  color: c.background,
                  child: Center(
                    child: Transform.scale(
                      scale: 1 + (1 - fade) * 0.2,
                      child: CustomPaint(
                        size: const Size.square(150),
                        painter: _LogoPainter(_play.value, c.accent),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The curves of branding/logo-mark.svg, drawn along their length.
class _LogoPainter extends CustomPainter {
  _LogoPainter(this.progress, this.color);

  static const _artwork = 1024.0;
  static const _stroke = 112.0;
  static const _write = Interval(0, 0.5, curve: Curves.easeInOutCubic);
  static const _pop = Interval(0.44, 0.66, curve: Curves.easeOutBack);

  static final _curve = Path()
    ..moveTo(676, 330)
    ..cubicTo(650, 262, 585, 226, 508, 226)
    ..cubicTo(414, 226, 342, 276, 342, 356)
    ..cubicTo(342, 436, 410, 468, 508, 494)
    ..cubicTo(606, 520, 682, 556, 682, 648)
    ..cubicTo(682, 732, 604, 790, 500, 790)
    ..cubicTo(458, 790, 424, 782, 396, 768);

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _artwork);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round;
    final length = _write.transform(progress);
    for (final metric in _curve.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * length), line);
    }
    final note = _pop.transform(progress);
    if (note <= 0) return;
    canvas
      ..save()
      ..translate(352, 742)
      ..rotate(-0.349)
      ..scale(note);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 200, height: 156),
      Paint()..color = color,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.progress != progress || old.color != color;
}
