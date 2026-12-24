import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart' hide Text;

import '../core/lang.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../services/feedback.dart';

typedef Submit = Future<Json?> Function(List<dynamic> answer);

const puzzleNames = {
  'circuit': 'Repair the circuit', 'circuit_adv': 'Rebuild the main circuit', 'memory': 'Repeat the sequence', 'memory_master': 'Master sequence',
  'container': 'Unlock the container', 'tiles': 'Restore the tiles', 'signal': 'Tune the signal', 'override': 'Security override', 'gears': 'Align the gears',
};

/// The circuit rules, matching game.rot in the database.
int rotate(int mask, int times) {
  for (var i = 0; i < times % 4; i++) {
    mask = ((mask << 1) & 15) | (mask >> 3);
  }
  return mask;
}

/// Cells the current reaches from the top-left. Complete when it leaves bottom-right to the east.
({Set<int> lit, bool done}) trace(int n, List<int> tiles) {
  var c = 0, port = 8;
  final lit = <int>{};
  for (var i = 0; i < n * n; i++) {
    if (tiles[c] & port == 0 || !lit.add(c)) break;
    final out = tiles[c] - port;
    if (c == n * n - 1 && out == 2) return (lit: lit, done: true);
    if ((out == 1 && c < n) || (out == 4 && c >= n * (n - 1)) || (out == 2 && c % n == n - 1) || (out == 8 && c % n == 0)) break;
    c += switch (out) { 1 => -n, 4 => n, 2 => 1, _ => -1 };
    port = switch (out) { 1 => 4, 4 => 1, 2 => 8, _ => 2 };
  }
  return (lit: lit, done: false);
}

List<int> turnGear(List<int> g, List<dynamic> links, int i, int dir) {
  final r = [...g];
  r[i] = (r[i] + dir + 8) % 8;
  for (final j in links[i] as List) {
    r[j as int] = (r[j] - dir + 8) % 8;
  }
  return r;
}

class PuzzleView extends StatelessWidget {
  const PuzzleView({super.key, required this.kind, required this.data, required this.submit});
  final String kind;
  final Json data;
  final Submit submit;
  @override
  Widget build(BuildContext context) => switch (kind) {
        'circuit' || 'circuit_adv' => _Circuit(data, submit),
        'memory' || 'memory_master' => _Memory(data, submit),
        'container' || 'override' => _Code(data, submit),
        'tiles' => _Tiles(data, submit),
        'signal' => _Signal(data, submit),
        _ => _Gears(data, submit),
      };
}

Widget _square(Widget child) => Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 340), child: AspectRatio(aspectRatio: 1, child: child)));
Widget _hint(String t) => Padding(padding: const EdgeInsets.only(bottom: 14), child: Text(t, textAlign: TextAlign.center, style: TextStyle(color: C.dim)));

class _Circuit extends StatefulWidget {
  const _Circuit(this.d, this.submit);
  final Json d;
  final Submit submit;
  @override
  State<_Circuit> createState() => _CircuitState();
}

class _CircuitState extends State<_Circuit> {
  late final int n = widget.d['n'] as int;
  late final List<int> base = List<int>.from(widget.d['tiles'] as List);
  late final List<int> turns = List.filled(n * n, 0);
  bool sent = false;

  @override
  Widget build(BuildContext context) {
    final now = [for (var i = 0; i < n * n; i++) rotate(base[i], turns[i])];
    final t = trace(n, now);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      _hint('Tap tiles to carry power from the top-left arrow to the bottom-right arrow.'),
      LayoutBuilder(builder: (context, box) {
        final side = min(340.0, box.maxWidth - 52), inset = max(0.0, side / n / 2 - 12);
        return Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: EdgeInsets.only(top: inset, right: 2), child: const Icon(Icons.arrow_right_alt, color: C.red)),
        SizedBox.square(dimension: side,
            child: GridView.count(crossAxisCount: n, mainAxisSpacing: 3, crossAxisSpacing: 3, physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.zero, children: [
          for (var i = 0; i < n * n; i++)
            Semantics(
                button: true, label: tr('Tile ${i + 1}${t.lit.contains(i) ? ', powered' : ''}'),
                child: GestureDetector(
                    onTap: () {
                      if (sent) return;
                      setState(() => turns[i]++);
                      Cue.buzz([0, 15]);
                      final after = trace(n, [for (var k = 0; k < n * n; k++) rotate(base[k], turns[k])]);
                      if (after.done) {
                        sent = true;
                        widget.submit([for (final x in turns) x % 4]).then((r) {
                          if (r?['ok'] != true && mounted) setState(() => sent = false);
                        });
                      }
                    },
                    // The tile turns; its background does not.
                    child: ColoredBox(
                        color: const Color(0xFF241C2B),
                        child: ClipRect(child: AnimatedRotation(turns: turns[i] / 4, duration: const Duration(milliseconds: 130), curve: Curves.easeOut, child: CustomPaint(size: Size.infinite, painter: _Wire(base[i], t.lit.contains(i)))))))) 
        ])),
        Padding(padding: EdgeInsets.only(top: side - inset - 24, left: 2), child: Icon(Icons.arrow_right_alt, color: t.done ? C.red : C.dim)),
      ]);
      }),
    ]);
  }
}

class _Wire extends CustomPainter {
  _Wire(this.mask, this.lit);
  final int mask;
  final bool lit;
  @override
  void paint(Canvas canvas, Size z) {
    final c = z.center(Offset.zero);
    final p = Paint()
      ..color = lit ? C.red : const Color(0xFF9A8CA6)
      ..strokeWidth = z.width * (lit ? .18 : .11) // Width as well as colour shows power.
      ..strokeCap = StrokeCap.round;
    if (mask & 1 != 0) canvas.drawLine(c, Offset(c.dx, 0), p);
    if (mask & 2 != 0) canvas.drawLine(c, Offset(z.width, c.dy), p);
    if (mask & 4 != 0) canvas.drawLine(c, Offset(c.dx, z.height), p);
    if (mask & 8 != 0) canvas.drawLine(c, Offset(0, c.dy), p);
  }

  @override
  bool shouldRepaint(_Wire o) => o.mask != mask || o.lit != lit;
}

class _Memory extends StatefulWidget {
  const _Memory(this.d, this.submit);
  final Json d;
  final Submit submit;
  @override
  State<_Memory> createState() => _MemoryState();
}

class _MemoryState extends State<_Memory> {
  late final int pads = widget.d['pads'] as int;
  late final List<int> seq = List<int>.from(widget.d['seq'] as List);
  final typed = <int>[];
  int? flash;
  bool playing = true;
  String text = 'Watch';

  @override
  void initState() {
    super.initState();
    _play();
  }

  Future<void> _play() async {
    setState(() {
      playing = true;
      typed.clear();
      text = 'Watch';
    });
    await Future<void>.delayed(const Duration(milliseconds: 600));
    for (final x in seq) {
      if (!mounted) return;
      setState(() => flash = x);
      await Future<void>.delayed(const Duration(milliseconds: 480));
      if (!mounted) return;
      setState(() => flash = null);
      await Future<void>.delayed(const Duration(milliseconds: 170));
    }
    if (mounted) {
      setState(() {
        playing = false;
        text = 'Repeat it';
      });
    }
  }

  void _tap(int i) {
    if (playing) return;
    Cue.buzz([0, 15]);
    setState(() => typed.add(i));
    if (seq[typed.length - 1] != i) {
      Cue.play('fail');
      setState(() {
        playing = true;
        text = 'Wrong. Watch again.';
      });
      Timer(const Duration(milliseconds: 900), () {
        if (mounted) _play();
      });
    } else if (typed.length == seq.length) {
      setState(() => playing = true);
      widget.submit([...typed]).then((r) {
        if (r?['ok'] != true && mounted) _play();
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        _hint('$text  ${typed.length}/${seq.length}'),
        _square(GridView.count(crossAxisCount: sqrt(pads).round(), mainAxisSpacing: 8, crossAxisSpacing: 8, physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.zero, children: [
          for (var i = 0; i < pads; i++)
            Material(
                color: flash == i ? C.red : const Color(0xFF241C2B), shape: cut(10, flash == i ? Colors.white : C.edge),
                child: InkWell(onTap: () => _tap(i), child: Center(child: Text('${i + 1}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)))))
        ])),
      ]);
}

class _Code extends StatefulWidget {
  const _Code(this.d, this.submit);
  final Json d;
  final Submit submit;
  @override
  State<_Code> createState() => _CodeState();
}

class _CodeState extends State<_Code> {
  late final List<int> v = List.filled(widget.d['digits'] as int, 5);
  List<String> hints = [];
  bool busy = false, wrong = false;

  @override
  Widget build(BuildContext context) {
    final clues = widget.d['clues'] as List?;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (clues == null) _hint('Set the dials and try the lock. It tells you which way each dial is off.'),
      if (clues != null) for (final c in clues) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('$c', style: const TextStyle(fontSize: 16))),
      const SizedBox(height: 10),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < v.length; i++)
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(children: [
                IconButton(tooltip: tr('Raise digit ${i + 1}'), iconSize: 34, onPressed: () => setState(() => v[i] = (v[i] + 1) % 10), icon: const Icon(Icons.keyboard_arrow_up)),
                Text('${v[i]}', style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800)),
                IconButton(tooltip: tr('Lower digit ${i + 1}'), iconSize: 34, onPressed: () => setState(() => v[i] = (v[i] + 9) % 10), icon: const Icon(Icons.keyboard_arrow_down)),
                if (hints.length > i)
                  Text(switch (hints[i]) { 'higher' => '▲ higher', 'lower' => '▼ lower', _ => '✓ right' }, style: TextStyle(color: hints[i] == 'correct' ? C.teal : C.gold, fontWeight: FontWeight.w700)),
              ])),
      ]),
      if (wrong && clues != null) const Padding(padding: EdgeInsets.all(8), child: Text('Wrong code. Check the clues.', style: TextStyle(color: C.gold))),
      const SizedBox(height: 14),
      FilledButton(
          onPressed: busy
              ? null
              : () async {
                  setState(() => busy = true);
                  final r = await widget.submit([...v]);
                  if (!mounted) return;
                  setState(() {
                    busy = r?['ok'] == true;
                    wrong = r != null && r['ok'] != true;
                    hints = [for (final h in (r?['hints'] as List?) ?? const []) '$h'];
                  });
                },
          child: const Text('TRY CODE')),
    ]);
  }
}

class _Tiles extends StatefulWidget {
  const _Tiles(this.d, this.submit);
  final Json d;
  final Submit submit;
  @override
  State<_Tiles> createState() => _TilesState();
}

class _TilesState extends State<_Tiles> {
  late final List<int> a = List<int>.from(widget.d['tiles'] as List);
  final swaps = <List<int>>[];
  int? pick;
  bool sent = false;

  void _tap(int i) {
    if (sent) return;
    Cue.buzz([0, 15]);
    setState(() {
      if (pick == null) {
        pick = i;
      } else {
        if (pick != i) {
          final t = a[i];
          a[i] = a[pick!];
          a[pick!] = t;
          swaps.add([pick!, i]);
        }
        pick = null;
      }
    });
    if ([for (var k = 0; k < 9; k++) a[k] == k + 1].every((x) => x)) {
      sent = true;
      widget.submit(swaps).then((r) => sent = r?['ok'] == true);
    }
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        _hint('Tap two tiles to swap them. Rebuild the symbol, 1 to 9.'),
        _square(GridView.count(crossAxisCount: 3, mainAxisSpacing: 4, crossAxisSpacing: 4, physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.zero, children: [
          for (var i = 0; i < 9; i++)
            Semantics(
                button: true, label: tr('Tile ${a[i]}'),
                child: GestureDetector(
                    onTap: () => _tap(i),
                    child: Container(
                        decoration: BoxDecoration(color: const Color(0xFF241C2B), border: Border.all(color: pick == i ? Colors.white : C.edge, width: pick == i ? 4 : 1)),
                        child: Stack(children: [
                          Positioned.fill(child: ClipRect(child: CustomPaint(painter: _Slice(a[i] - 1)))),
                          Padding(padding: const EdgeInsets.all(6), child: Text('${a[i]}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                        ]))))
        ])),
      ]);
}

/// One ninth of a crosshair.
class _Slice extends CustomPainter {
  _Slice(this.i);
  final int i;
  @override
  void paint(Canvas c, Size z) {
    c.translate(-(i % 3) * z.width, -(i ~/ 3) * z.height);
    final m = Offset(z.width * 1.5, z.height * 1.5);
    final p = Paint()
      ..color = C.red
      ..style = PaintingStyle.stroke
      ..strokeWidth = z.width * .13;
    c.drawCircle(m, z.width * 1.05, p);
    c.drawLine(Offset(m.dx, 0), Offset(m.dx, z.height * 3), p);
    c.drawLine(Offset(0, m.dy), Offset(z.width * 3, m.dy), p);
  }

  @override
  bool shouldRepaint(_Slice o) => o.i != i;
}

class _Signal extends StatefulWidget {
  const _Signal(this.d, this.submit);
  final Json d;
  final Submit submit;
  @override
  State<_Signal> createState() => _SignalState();
}

class _SignalState extends State<_Signal> {
  double f = 50, g = 50;
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    final tf = (widget.d['freq'] as num).toDouble(), tg = (widget.d['gain'] as num).toDouble(), tol = (widget.d['tolerance'] as num).toDouble();
    final match = (f - tf).abs() <= tol && (g - tg).abs() <= tol;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      _hint('Match your red wave to the dashed one, then lock it.'),
      SizedBox(height: 150, width: double.infinity, child: CustomPaint(painter: _Waves(f, g, tf, tg))),
      Row(children: [const SizedBox(width: 90, child: Text('Frequency')), Expanded(child: Slider(value: f, max: 100, onChanged: (v) => setState(() => f = v)))]),
      Row(children: [const SizedBox(width: 90, child: Text('Strength')), Expanded(child: Slider(value: g, max: 100, onChanged: (v) => setState(() => g = v)))]),
      FilledButton(
          onPressed: match && !busy
              ? () async {
                  setState(() => busy = true);
                  final r = await widget.submit([f, g]);
                  if (mounted) setState(() => busy = r?['ok'] == true);
                }
              : null,
          child: Text(match ? 'LOCK SIGNAL' : 'NO MATCH YET')),
    ]);
  }
}

class _Waves extends CustomPainter {
  _Waves(this.f, this.g, this.tf, this.tg);
  final double f, g, tf, tg;
  @override
  void paint(Canvas c, Size z) {
    c.drawRect(Offset.zero & z, Paint()..color = const Color(0xFF241C2B));
    double y(double x, double fr, double ga) => z.height / 2 - sin(x / z.width * 2 * pi * (1 + fr / 14)) * (8 + ga / 100 * (z.height / 2 - 14));
    final ghost = Paint()
      ..color = C.text
      ..strokeWidth = 3;
    for (double x = 0; x < z.width; x += 9) {
      c.drawLine(Offset(x, y(x, tf, tg)), Offset(x + 4, y(x + 4, tf, tg)), ghost);
    }
    final p = Path()..moveTo(0, y(0, f, g));
    for (double x = 0; x <= z.width; x += 2) {
      p.lineTo(x, y(x, f, g));
    }
    c.drawPath(
        p,
        Paint()
          ..color = C.red
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_Waves o) => true;
}

class _Gears extends StatefulWidget {
  const _Gears(this.d, this.submit);
  final Json d;
  final Submit submit;
  @override
  State<_Gears> createState() => _GearsState();
}

class _GearsState extends State<_Gears> {
  late List<int> g = List<int>.from(widget.d['gears'] as List);
  final moves = <List<int>>[];

  /// Eighths turned so far without wrapping, so a gear never spins back the long way.
  late final List<int> shown = [...g];
  bool sent = false;

  void _turn(int i, int dir) {
    if (sent) return;
    Cue.buzz([0, 15]);
    final links = widget.d['links'] as List;
    setState(() {
      g = turnGear(g, links, i, dir);
      shown[i] += dir;
      for (final j in links[i] as List) {
        shown[j as int] -= dir;
      }
    });
    // Undoing a move removes it, so long sessions stay short.
    if (moves.isNotEmpty && moves.last[0] == i && moves.last[1] == -dir) {
      moves.removeLast();
    } else {
      moves.add([i, dir]);
    }
    if (g.every((x) => x == 0)) {
      sent = true;
      widget.submit(moves).then((r) => sent = r?['ok'] == true);
    }
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        _hint('Point every marker up. Turning a gear turns its neighbours the other way.'),
        for (var i = 0; i < g.length; i++)
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(tooltip: tr('Turn gear ${i + 1} left'), iconSize: 34, onPressed: () => _turn(i, -1), icon: const Icon(Icons.rotate_left)),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: AnimatedRotation(turns: shown[i] / 8, duration: const Duration(milliseconds: 180), curve: Curves.easeOut, child: CustomPaint(size: const Size.square(64), painter: _Gear(g[i] == 0)))),
            IconButton(tooltip: tr('Turn gear ${i + 1} right'), iconSize: 34, onPressed: () => _turn(i, 1), icon: const Icon(Icons.rotate_right)),
          ]),
      ]);
}

class _Gear extends CustomPainter {
  _Gear(this.ok);
  final bool ok;
  @override
  void paint(Canvas c, Size z) {
    final m = z.center(Offset.zero), r = z.width / 2;
    final p = Paint()..color = ok ? C.teal : const Color(0xFF6B5C78);
    for (var i = 0; i < 8; i++) {
      c.save();
      c.translate(m.dx, m.dy);
      c.rotate(i * pi / 4);
      c.drawRect(Rect.fromCenter(center: Offset(0, -r * .86), width: r * .3, height: r * .28), p);
      c.restore();
    }
    c.drawCircle(m, r * .78, p);
    c.drawPath(Path()..addPolygon([m + Offset(0, -r * .66), m + Offset(r * .26, 0), m + Offset(-r * .26, 0)], true), Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_Gear o) => o.ok != ok;
}
