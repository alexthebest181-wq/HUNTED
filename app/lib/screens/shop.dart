import 'package:material_ui/material_ui.dart' hide Text;

import '../core/lang.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../services/feedback.dart';
import 'shell.dart';

/// Permanent cosmetics only. Match items are sold inside the hunt.
class ShopScreen extends StatefulWidget {
  const ShopScreen(this.me, {super.key, required this.reload});
  final Json me;
  final Future<void> Function() reload;
  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  String? busy;
  Future<void> _do(String fn, String id) async {
    setState(() => busy = id);
    try {
      await Api.call(fn, {'cosmetic': id});
      if (fn == 'buy_cosmetic') await Cue.play('done');
      await widget.reload();
    } on GameError catch (e) {
      if (mounted) toast(context, '$e');
    }
    if (mounted) setState(() => busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final all = [for (final c in widget.me['cosmetics'] as List) Map<String, dynamic>.from(c as Map)];
    return RefreshIndicator(
        onRefresh: widget.reload,
        child: ListView(padding: const EdgeInsets.all(20), children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Cosmetics', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900)), Coins(widget.me['coins'])]),
          const SizedBox(height: 8),
          Text('These change how your profile looks and never affect a match. Match items are sold to Survivors during the hunt.', style: TextStyle(color: C.dim, height: 1.4)),
          for (final (kind, title) in const [('frame', 'Profile frames'), ('title', 'Titles'), ('badge', 'Badges')]) ...[
            Padding(padding: const EdgeInsets.only(top: 26, bottom: 10), child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
            for (final c in all.where((c) => c['kind'] == kind)) Padding(padding: const EdgeInsets.only(bottom: 8), child: _row(c)),
          ],
        ]));
  }

  Widget _row(Json c) {
    final own = c['owned'] == true, on = c['equipped'] == true, price = c['price'] as int?;
    final color = hex(c['color'] as String?) ?? C.gold;
    return Panel(
        padding: const EdgeInsets.all(12), accent: on ? C.red : null,
        child: Row(children: [
          Container(width: 36, height: 36, decoration: ShapeDecoration(shape: BeveledRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: color, width: 3))),
              child: Icon(switch (c['kind']) { 'badge' => Icons.shield, 'title' => Icons.text_fields, _ => Icons.person }, size: 18, color: color)),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${c['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
            Label(own ? (on ? 'Equipped' : 'Owned') : price != null ? '$price coins' : c['level'] != null ? 'Reach level ${c['level']}' : 'Unlocked by an achievement'),
          ])),
          if (own)
            OutlinedButton(onPressed: busy != null ? null : () => _do('equip_cosmetic', c['id'] as String), child: Text(on ? 'TAKE OFF' : 'WEAR'))
          else if (price != null)
            FilledButton(onPressed: busy != null || (widget.me['coins'] as int) < price ? null : () => _do('buy_cosmetic', c['id'] as String), child: const Text('BUY'))
          else
            Icon(Icons.lock_outline, color: C.dim, semanticLabel: tr('Locked')),
        ]));
  }
}
