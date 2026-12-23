import 'package:material_ui/material_ui.dart' hide Text;

import '../core/lang.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../services/feedback.dart';

class ResultsScreen extends StatefulWidget {
  const ResultsScreen(this.id, {super.key, this.preset});
  final String id;
  final Json? preset;
  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  late Json? r = widget.preset;
  String? error;
  @override
  void initState() {
    super.initState();
    if (r == null) load();
  }

  Future<void> load() async {
    setState(() => error = null);
    try {
      final x = await Api.map('match_results', {'m': widget.id});
      if (!mounted) return;
      setState(() => r = x);
      await Cue.play((x['level'] as Map)['level'] as int > (x['level_before'] as int) ? 'level' : x['winner'] == x['team'] ? 'extract' : 'hunt');
    } on GameError catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final x = r;
    if (x == null) return Scaffold(body: error == null ? const Busy(text: 'Counting the results') : Problem(error!, load));
    final won = x['winner'] == x['team'], surv = x['team'] == 'survivor', t = x['team_stats'] as Map, l = x['level'] as Map, up = (l['level'] as int) > (x['level_before'] as int);
    Widget row(String a, Object b) => Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Expanded(child: Text(a, style: TextStyle(color: C.dim))), const SizedBox(width: 12), Text('$b', style: const TextStyle(fontWeight: FontWeight.w800))]));
    final outcome = switch (x['status']) { 'escaped' => 'Escaped', 'eliminated' => 'Hunted', 'abandoned' => 'Disconnected', _ => surv ? 'Survived' : 'Hunted to the end' };
    return Scaffold(
        body: SafeArea(
            child: Column(children: [
      Expanded(child: ListView(padding: const EdgeInsets.all(20), children: [
        const SizedBox(height: 12),
        FittedBox(fit: BoxFit.scaleDown, child: Text(x['winner'] == 'survivor' ? 'SURVIVORS WIN' : 'KILLERS WIN', style: TextStyle(fontSize: 38, fontWeight: FontWeight.w900, letterSpacing: 1, color: won ? C.text : C.red))),
        const SizedBox(height: 4),
        Text('${won ? 'Victory' : 'Defeat'} after ${clock(x['duration'] as int)}', textAlign: TextAlign.center, style: TextStyle(color: C.dim, fontSize: 16)),
        const SizedBox(height: 24),
        Row(children: [
          Expanded(child: Panel(accent: C.violet, child: Column(children: [Text('+${x['xp']}', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)), const Label('XP earned')]))),
          const SizedBox(width: 12),
          Expanded(child: Panel(accent: C.gold, child: Column(children: [Text('+${x['coins']}', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: C.gold)), const Label('Coins earned')]))),
        ]),
        const SizedBox(height: 12),
        Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (up)
            TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 900), curve: Curves.easeOutBack, builder: (_, v, _) => Transform.scale(scale: .6 + .4 * v, alignment: Alignment.centerLeft, child: Opacity(opacity: v.clamp(0, 1), child: ShaderMask(shaderCallback: C.brand.createShader, child: FittedBox(fit: BoxFit.scaleDown, child: Text('LEVEL ${l['level']} REACHED', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Colors.white)))))))
          else
            Text('Level ${l['level']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: (l['xp'] as num) / (l['needed'] as num)), duration: const Duration(milliseconds: 1100), curve: Curves.easeOutCubic, builder: (_, v, _) => Bar(v, height: 12)),
          const SizedBox(height: 6), Label('${l['xp']} of ${l['needed']} XP to the next level'),
        ])),
        const SizedBox(height: 24),
        Text('You, ${x['role']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)), const SizedBox(height: 8),
        Panel(child: Column(children: [
          row('Outcome', outcome), row('Objectives', '${x['objectives']}${surv && (x['hard'] as int) > 0 ? ' (${x['hard']} hard)' : ''}'),
          if (surv) row('Survival time', clock(x['survival'] as int)) else row('Tags', x['tags'] as Object),
        ])),
        const SizedBox(height: 24),
        const Text('The match', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)), const SizedBox(height: 8),
        Panel(child: Column(children: [row('Survivor objectives', t['objectives'] as Object), row('Escaped', '${t['escaped']} of ${t['survivors']}'), row('Hunted', '${t['eliminated']} of ${t['survivors']}'), row('Killers', t['killers'] as Object)])),
        if ((x['achievements'] as List).isNotEmpty) ...[
          const SizedBox(height: 24), const Text('New achievements', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)), const SizedBox(height: 8),
          for (final a in x['achievements'] as List) Padding(padding: const EdgeInsets.only(bottom: 8), child: Panel(accent: C.gold, child: Row(children: [const Icon(Icons.military_tech, color: C.gold), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${(a as Map)['name']}', style: const TextStyle(fontWeight: FontWeight.w800)), Label('${a['description']}')]))]))),
        ],
      ])),
      Padding(padding: const EdgeInsets.all(16), child: SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.of(context).popUntil((q) => q.isFirst), child: const Text('CONTINUE')))),
    ])));
  }
}
