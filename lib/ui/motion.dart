import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared timing, so everything in the app moves with the same character.
class Motion {
  static const quick = Duration(milliseconds: 180);
  static const medium = Duration(milliseconds: 320);
  static const slow = Duration(milliseconds: 560);

  /// A small overshoot, like something with a little weight settling into place.
  static const settle = Cubic(0.2, 1.3, 0.35, 1);

  /// True when the phone's "remove animations" setting is on, which decoration must respect.
  static bool off(BuildContext context) => MediaQuery.disableAnimationsOf(context);
}

/// Small taps of vibration, switched off as one from Settings.
class Haptics {
  static bool enabled = true;

  static void light() {
    if (enabled) HapticFeedback.lightImpact();
  }

  static void medium() {
    if (enabled) HapticFeedback.mediumImpact();
  }

  static void select() {
    if (enabled) HapticFeedback.selectionClick();
  }
}

/// A screen rises slightly and fades in while the one beneath sinks back.
class RisePageTransitions extends PageTransitionsBuilder {
  const RisePageTransitions();

  static final _rise = Tween(begin: const Offset(0, 0.035), end: Offset.zero)
      .chain(CurveTween(curve: Curves.easeOutCubic));
  static final _fade = CurveTween(curve: const Interval(0, 0.7, curve: Curves.easeOut));
  static final _sink = Tween(begin: 1.0, end: 0.965).chain(CurveTween(curve: Curves.easeOutCubic));

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      FadeTransition(
        opacity: animation.drive(_fade),
        child: SlideTransition(
          position: animation.drive(_rise),
          child: ScaleTransition(scale: secondaryAnimation.drive(_sink), child: child),
        ),
      );
}

/// Shrinks a little under the finger and springs back, which feels like pressing something real.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.scale = 0.95,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool down) {
    if (down != _down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: _down ? Motion.quick : Motion.medium,
          curve: _down ? Curves.easeOut : Motion.settle,
          child: widget.child,
        ),
      );
}

/// Fades and lifts a list row into place, one after another. Pass the moment the list appeared
/// as [since], so rows scrolled back into view later do not animate again.
class Reveal extends StatelessWidget {
  const Reveal({super.key, required this.index, required this.since, required this.child});

  static const _step = 45;
  static const _lastAnimated = 10;
  static const _window = Duration(milliseconds: 900);

  final int index;
  final DateTime since;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final late = DateTime.now().difference(since) > _window;
    if (late || index > _lastAnimated || Motion.off(context)) return child;
    final delay = index * _step;
    final total = delay + Motion.medium.inMilliseconds + 100;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: child),
      ),
    );
  }
}

/// Plays a short fade and lift whenever [value] changes. Used for switching tabs, which have to
/// stay alive in an IndexedStack and so cannot use an AnimatedSwitcher.
class ChangeFade extends StatelessWidget {
  const ChangeFade({super.key, required this.value, required this.child});

  final Object value;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        key: ValueKey(value),
        tween: Tween(begin: Motion.off(context) ? 1 : 0, end: 1),
        duration: Motion.medium,
        curve: Curves.easeOutCubic,
        child: child,
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, 10 * (1 - t)), child: child),
        ),
      );
}

/// Text that swaps with a short slide, for titles that change with the track.
class SwapText extends StatelessWidget {
  const SwapText(this.text, {super.key, required this.style, this.alignment = Alignment.centerLeft});

  final String text;
  final TextStyle style;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: Motion.medium,
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(
          alignment: alignment,
          children: [...previous, ?current],
        ),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: animation.drive(Tween(begin: const Offset(0, 0.3), end: Offset.zero)),
            child: child,
          ),
        ),
        child: Text(
          text,
          key: ValueKey(text),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      );
}

/// A single line that slowly slides to show the rest of a long title.
class Marquee extends StatefulWidget {
  const Marquee(this.text, {super.key, required this.style});

  static const _pixelsPerSecond = 26;

  final String text;
  final TextStyle style;

  @override
  State<Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<Marquee> with SingleTickerProviderStateMixin {
  late final AnimationController _slide;
  double _overflow = 0;

  static final _path = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(0), weight: 22),
    TweenSequenceItem(tween: CurveTween(curve: Curves.easeInOut), weight: 56),
    TweenSequenceItem(tween: ConstantTween(1), weight: 22),
  ]);

  @override
  void initState() {
    super.initState();
    _slide = AnimationController(vsync: this);
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  void _measure(double overflow) {
    if (overflow == _overflow) return;
    _overflow = overflow;
    _slide.stop();
    _slide.value = 0;
    if (overflow <= 0 || Motion.off(context)) return;
    final travel = overflow / Marquee._pixelsPerSecond;
    _slide
      ..duration = Duration(milliseconds: ((travel + 4) * 1000).round())
      ..repeat(reverse: true);
  }

  @override
  Widget build(BuildContext context) {
    final line = Text(widget.text, maxLines: 1, softWrap: false, style: widget.style);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final overflow = painter.width - box.maxWidth;
        final height = painter.height;
        painter.dispose();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _measure(overflow > 0 ? overflow : 0);
        });
        if (overflow <= 0) return line;
        return ClipRect(
          child: SizedBox(
            height: height,
            width: box.maxWidth,
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              maxWidth: double.infinity,
              child: AnimatedBuilder(
                animation: _slide,
                child: line,
                builder: (context, child) => Transform.translate(
                  offset: Offset(-overflow * _path.transform(_slide.value), 0),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
