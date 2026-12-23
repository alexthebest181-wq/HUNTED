import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/lang.dart';
import '../core/theme.dart';
import '../services/api.dart';
import 'lobby.dart' show Avatar;
import 'shell.dart';

Json? cosmetic(Json me, Object? id) {
  for (final c in me['cosmetics'] as List) {
    if ((c as Map)['id'] == id) return Map.from(c);
  }
  return null;
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen(this.me, {super.key, required this.reload});
  final Json me;
  final Future<void> Function() reload;
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool busy = false;

  Future<void> _picture() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512, maxHeight: 512, imageQuality: 80, requestFullMetadata: false);
    if (x == null) return;
    setState(() => busy = true);
    try {
      final path = '${widget.me['id']}/${DateTime.now().millisecondsSinceEpoch}.jpg';
      await Api.upload('avatars', path, await x.readAsBytes());
      await Api.call('set_avatar', {'path': path});
      await widget.reload();
    } on GameError catch (e) {
      if (mounted) toast(context, '$e');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me, s = Map<String, dynamic>.from(me['stats'] as Map);
    final ach = me['achievements'] as List, roles = me['roles'] as List, history = me['history'] as List;
    final sm = s['survivor_matches'] as int, km = (s['matches'] as int) - sm;
    final title = cosmetic(me, me['title']), badge = cosmetic(me, me['badge']);
    Widget stat(String l, Object v) => Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Expanded(child: Text(l, style: TextStyle(color: C.dim))), const SizedBox(width: 12), Text('$v', style: const TextStyle(fontWeight: FontWeight.w800))]));
    Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 28, bottom: 10), child: Text(t, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)));
    String rate(Object w, int n) => n == 0 ? '0' : '$w (${((w as int) * 100 / n).round()}%)';
    return RefreshIndicator(
        onRefresh: widget.reload,
        child: ListView(padding: const EdgeInsets.all(20), children: [
          Row(children: [
            Semantics(button: true, label: tr('Change profile picture'), child: GestureDetector(onTap: busy ? null : _picture, child: Stack(children: [
              Avatar(me['avatar'] as String?, '${me['username']}', size: 92, frame: hex(cosmetic(me, me['frame'])?['color'] as String?)),
              if (busy) const Positioned.fill(child: Center(child: CircularProgressIndicator())) else const Positioned(right: 4, bottom: 4, child: Icon(Icons.edit, size: 20)),
            ]))),
            const SizedBox(width: 18),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${me['username']}', raw: true, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
              if (title != null) Text('${title['name']}', style: const TextStyle(color: C.gold, fontWeight: FontWeight.w600)),
              if (badge != null) Row(children: [Icon(Icons.shield, size: 18, color: hex(badge['color'] as String?)), const SizedBox(width: 6), Label('${badge['name']}')]),
              const SizedBox(height: 6),
              Coins(me['coins']),
            ])),
          ]),
          const SizedBox(height: 20),
          Panel(child: LevelBar(Map.from(me['level'] as Map))),
          head('As a Survivor'),
          Panel(child: Column(children: [
            stat('Matches', sm), stat('Wins', rate(s['survivor_wins'] as Object, sm)), stat('Escapes', s['escapes'] as Object), stat('Times eliminated', s['eliminated'] as Object),
            stat('Average survival', clock(sm == 0 ? 0 : (s['survival_seconds'] as int) ~/ sm)),
          ])),
          head('As a Killer'),
          Panel(child: Column(children: [stat('Matches', km), stat('Wins', rate(s['killer_wins'] as Object, km)), stat('Successful tags', s['tags'] as Object)])),
          head('Overall'),
          Panel(child: Column(children: [stat('Matches', s['matches'] as Object), stat('Objectives', s['objectives'] as Object), stat('Hard objectives', s['hard_objectives'] as Object), stat('Total XP', (me['level'] as Map)['total'] as Object)])),
          if (roles.isNotEmpty) ...[
            head('Roles played'),
            Panel(child: Column(children: [for (final r in roles) stat('${(r as Map)['name']}', '${r['played']} played, ${r['won']} won')])),
          ],
          head('Achievements ${ach.where((a) => (a as Map)['at'] != null).length} of ${ach.length}'),
          for (final a in ach)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: Panel(padding: const EdgeInsets.all(12), accent: (a as Map)['at'] != null ? C.gold : null, child: Row(children: [
              Icon(a['at'] != null ? Icons.military_tech : Icons.lock_outline, color: a['at'] != null ? C.gold : C.dim, semanticLabel: tr(a['at'] != null ? 'Unlocked' : 'Locked')),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${a['name']}', style: const TextStyle(fontWeight: FontWeight.w700)), Label('${a['description']}')])),
            ]))),
          head('Match history'),
          if (history.isEmpty) Text('Your matches will be listed here.', style: TextStyle(color: C.dim)),
          for (final m in history) Padding(padding: const EdgeInsets.only(bottom: 8), child: MatchRow(Map.from(m as Map))),
        ]));
  }
}
