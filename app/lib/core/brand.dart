import 'package:material_ui/material_ui.dart' hide Text;

import 'lang.dart';
import 'theme.dart';

/// The HUNTED symbol, drawn from branding/hunted-symbol.svg (100 x 120).
class SymbolPainter extends CustomPainter {
  const SymbolPainter({this.hole = C.bg});
  final Color hole;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 120);
    final pin = Path()
      ..moveTo(50, 112)
      ..cubicTo(41, 98, 9, 63, 9, 42)
      ..arcToPoint(const Offset(91, 42), radius: const Radius.circular(41), largeArc: true)
      ..cubicTo(91, 63, 59, 98, 50, 112)
      ..close();
    canvas.drawPath(pin, Paint()..shader = C.brand.createShader(const Rect.fromLTRB(9, 1, 91, 112)));
    final cutout = Paint()..color = hole;
    canvas.drawCircle(const Offset(50, 42), 21, cutout);
    for (final r in const [Rect.fromLTWH(47.5, 8, 5, 18), Rect.fromLTWH(47.5, 58, 5, 18), Rect.fromLTWH(16, 39.5, 18, 5), Rect.fromLTWH(66, 39.5, 18, 5)]) {
      canvas.drawRect(r, cutout);
    }
    canvas.drawPath(Path()..addPolygon(const [Offset(50, 33), Offset(59, 42), Offset(50, 51), Offset(41, 42)], true), Paint()..color = C.red);
  }

  @override
  bool shouldRepaint(SymbolPainter old) => old.hole != hole;
}

/// The wordmark, drawn from branding/hunted-logo.svg.
class WordmarkPainter extends CustomPainter {
  const WordmarkPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 349, size.height / 68);
    canvas.translate(-132, -28);
    final s = Paint()
      ..color = C.text
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeMiterLimit = 8;
    void line(List<double> p, [bool close = false]) =>
        canvas.drawPath(Path()..addPolygon([for (var i = 0; i < p.length; i += 2) Offset(p[i], p[i + 1])], close), s);
    line([137, 28, 137, 84]);
    line([173, 28, 173, 84]);
    line([137, 56, 173, 56]);
    line([197, 28, 197, 71, 205, 79, 225, 79, 233, 71, 233, 28]);
    line([257, 84, 257, 28]);
    line([293, 84, 293, 28]);
    line([312, 33, 356, 33]);
    line([334, 33, 334, 84]);
    line([416, 33, 380, 33, 380, 79, 416, 79]);
    line([380, 56, 410, 56]);
    line([440, 33, 464, 33, 476, 45, 476, 67, 464, 79, 440, 79], true);
    canvas.drawPath(Path()..addPolygon(const [Offset(252, 28), Offset(264, 28), Offset(298, 84), Offset(286, 84)], true), Paint()..color = C.text);
    canvas.drawRect(const Rect.fromLTWH(132, 93, 349, 2), Paint()..color = C.red);
  }

  @override
  bool shouldRepaint(WordmarkPainter old) => false;
}

class Logo extends StatelessWidget {
  const Logo({super.key, this.width = 240, this.symbol = true, this.tagline = true});
  final double width;
  final bool symbol, tagline;
  @override
  Widget build(BuildContext context) => Semantics(
      label: 'HUNTED. Hide. Survive. Escape.',
      excludeSemantics: true,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (symbol) Padding(padding: EdgeInsets.only(bottom: width * .1), child: CustomPaint(size: Size(width * .42, width * .504), painter: const SymbolPainter())),
        CustomPaint(size: Size(width, width * 68 / 349), painter: const WordmarkPainter()),
        if (tagline)
          Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SizedBox(width: width, child: FittedBox(child: Text('HIDE. SURVIVE. ESCAPE.', style: TextStyle(color: C.dim, fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 5))))),
      ]));
}
