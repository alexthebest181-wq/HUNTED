import 'dart:math';

import 'package:material_ui/material_ui.dart' hide Text;

import 'lang.dart';
import 'theme.dart';

/// Small shared movements. All of them stand still when the phone is set to reduce animations.
bool still(BuildContext c) => MediaQuery.maybeDisableAnimationsOf(c) ?? false;

/// Slides and fades its child in once, when it first appears. [order] staggers items in a list.
class Rise extends StatelessWidget {
  const Rise({super.key, required this.child, this.order = 0, this.from = 14});
  final Widget child;
  final int order;
  final double from;
  @override
  Widget build(BuildContext context) {
    if (still(context)) return child;
    final wait = min(order, 8) * 45, total = 320 + wait;
    return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1), duration: Duration(milliseconds: total), curve: Interval(wait / total, 1, curve: Curves.easeOutCubic),
        builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, (1 - v) * from), child: c)), child: child);
  }
}

/// A whole number that counts to its new value.
class Count extends StatelessWidget {
  const Count(this.n, {super.key, this.style, this.from, this.prefix = ''});
  final int n;
  final int? from;
  final String prefix;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
      tween: Tween(begin: from?.toDouble(), end: n.toDouble()), duration: Duration(milliseconds: still(context) ? 0 : 700), curve: Curves.easeOutCubic,
      builder: (_, v, _) => Text('$prefix${v.round()}', raw: true, style: style));
}

/// Runs 0 to 1 and back for as long as it is on screen. Only for things that need attention.
class Pulse extends StatefulWidget {
  const Pulse({super.key, required this.builder, this.ms = 900, this.child});
  final Widget Function(double v, Widget? child) builder;
  final int ms;
  final Widget? child;
  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: Duration(milliseconds: widget.ms));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    still(context) ? c.value = 1 : c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(Pulse old) {
    super.didUpdateWidget(old);
    if (old.ms == widget.ms) return;
    c.duration = Duration(milliseconds: widget.ms);
    if (!still(context)) c.repeat(reverse: true);
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: AnimatedBuilder(animation: c, builder: (_, w) => widget.builder(Curves.easeInOut.transform(c.value), w), child: widget.child));
}

/// The waiting sign: the crosshair from the logo, turning.
class Reticle extends StatefulWidget {
  const Reticle({super.key, this.size = 52});
  final double size;
  @override
  State<Reticle> createState() => _ReticleState();
}

class _ReticleState extends State<Reticle> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: RotationTransition(turns: c, child: CustomPaint(size: Size.square(widget.size), painter: const _ReticlePainter())));
}

class _ReticlePainter extends CustomPainter {
  const _ReticlePainter();
  @override
  void paint(Canvas canvas, Size z) {
    final m = z.center(Offset.zero), r = z.width / 2, box = Offset.zero & z;
    final p = Paint()
      ..shader = C.brand.createShader(box)
      ..style = PaintingStyle.stroke
      ..strokeWidth = z.width * .09;
    for (var i = 0; i < 4; i++) {
      canvas.drawArc(Rect.fromCircle(center: m, radius: r * .72), i * pi / 2 + .25, pi / 2 - .5, false, p);
      final d = Offset.fromDirection(i * pi / 2);
      canvas.drawLine(m + d * r * .55, m + d * r, p);
    }
    final k = r * .2;
    canvas.drawPath(Path()..addPolygon([m + Offset(0, -k), m + Offset(k, 0), m + Offset(0, k), m + Offset(-k, 0)], true), Paint()..color = C.red);
  }

  @override
  bool shouldRepaint(_ReticlePainter old) => false;
}
