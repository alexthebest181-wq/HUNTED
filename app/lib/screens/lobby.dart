import 'dart:async';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show RealtimeChannel;

import '../core/lang.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../map/game_map.dart';
import '../services/api.dart';
import '../services/feedback.dart';
import '../services/location.dart';
import 'match.dart';

class Avatar extends StatelessWidget {
  const Avatar(this.path, this.name, {super.key, this.size = 44, this.frame});
  final String? path;
  final String name;
  final double size;
  final Color? frame;
  @override
  Widget build(BuildContext context) {
    final url = Api.avatar(path);
    final letter = Center(child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: TextStyle(fontSize: size * .42, fontWeight: FontWeight.w800)));
    return Container(
        width: size, height: size,
        decoration: ShapeDecoration(color: const Color(0xFF332A3A), shape: BeveledRectangleBorder(borderRadius: BorderRadius.circular(size * .22), side: BorderSide(color: frame ?? C.edge, width: frame == null ? 1 : 3))),
        clipBehavior: Clip.antiAlias,
        child: url == null
            ? letter
            : Image.network(url, fit: BoxFit.cover, cacheWidth: 256, errorBuilder: (_, _, _) => letter, gaplessPlayback: true,
                frameBuilder: (_, pic, frame, now) => now ? pic : AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: frame == null ? letter : SizedBox.expand(child: pic))));
  }
}

class LobbyScreen extends StatefulWidget {
  const LobbyScreen({super.key});
  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  Json? p;
  String? error;
  RealtimeChannel? channel;
  Timer? timer;
  bool busy = false, left = false;

  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(seconds: 8), (_) => load()); // Safety net if Realtime drops.
  }

  @override
  void dispose() {
    timer?.cancel();
    final c = channel;
    if (c != null) unawaited(Api.db.removeChannel(c));
    super.dispose();
  }

  Future<void> load() async {
    try {
      final r = await Api.map('party_state');
      if (!mounted || left) return;
      if (r['party'] == null) {
        left = true;
        if (r['removed'] == true) {
          unawaited(Cue.play('fail'));
          await showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(backgroundColor: C.panel, title: const Text('REMOVED FROM PARTY'), content: const Text('The host removed you from this party.'), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))]));
        }
        if (mounted) Navigator.pop(context);
        return;
      }
      channel ??= Api.watch('party_pulse', 'party_id', r['party'] as String, load);
      setState(() {
        p = r;
        error = null;
      });
      if (r['match'] != null) {
        left = true;
        timer?.cancel();
        await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => MatchScreen(r['match'] as String)));
      }
    } on GameError catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> run(String fn, [Json a = const {}]) async {
    setState(() => busy = true);
    try {
      await Api.call(fn, a);
      await load();
    } on GameError catch (e) {
      if (mounted) toast(context, '$e');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = p;
    if (s == null) return Scaffold(appBar: AppBar(), body: error == null ? const Busy() : Problem(error!, load));
    final members = [for (final m in s['members'] as List) Map<String, dynamic>.from(m as Map)];
    final host = s['is_host'] == true;
    final me = members.firstWhere((m) => m['id'] == Api.db.auth.currentUser?.id, orElse: () => members.first);
    final waiting = members.where((m) => m['ready'] != true).length, short = (s['min'] as num) - members.length;
    final points = s['points_ready'] as int, need = s['points_needed'] as int;
    final blocked = short > 0
        ? 'Waiting for $short more player${short == 1 ? '' : 's'}'
        : waiting > 0
            ? '$waiting not ready yet'
            : s['lat'] == null
                ? 'Choose the playing area'
                : points < need
                    ? 'Add safe spots: $points of $need'
                    : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Lobby'), actions: [TextButton(onPressed: busy ? null : () => run('leave_party'), child: const Text('Leave'))]),
      body: SafeArea(
          child: Column(children: [
        if (error != null) Container(width: double.infinity, color: C.wine, padding: const EdgeInsets.all(8), child: Text('$error Trying again.', textAlign: TextAlign.center)),
        Expanded(
            child: ListView(padding: const EdgeInsets.all(20), children: [
          Panel(
              child: Row(children: [
            Container(color: Colors.white, padding: const EdgeInsets.all(6), child: QrImageView(data: 'hunted:${s['code']}', size: 116, padding: EdgeInsets.zero, semanticsLabel: tr('Party QR code'))),
            const SizedBox(width: 18),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Label('Party code'),
              FittedBox(child: Text('${s['code']}', style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, letterSpacing: 3))),
              TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: '${s['code']}'));
                    toast(context, 'Code copied');
                  },
                  icon: const Icon(Icons.copy, size: 18), label: const Text('Copy')),
            ])),
          ])),
          const SizedBox(height: 16),
          Panel(
              accent: s['lat'] == null ? C.red : null,
              onTap: host ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AreaScreen(s))).then((_) => load()) : null,
              child: Row(children: [
                const Icon(Icons.map_outlined, color: C.red),
                const SizedBox(width: 14),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s['lat'] == null ? 'Playing area not chosen' : 'Radius ${s['radius']} m', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Label(s['lat'] == null ? (host ? 'Tap to choose' : 'The host is choosing') : '$points safe spots ready, $need needed'),
                ])),
                if (host) const Icon(Icons.chevron_right),
              ])),
          const SizedBox(height: 24),
          Text('Players ${members.length} of ${s['max']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          for (final (i, m) in members.indexed)
            Rise(key: ValueKey(m['id']), order: i, child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                    accent: m['ready'] == true ? const Color(0xFF2F6B62) : null,
                    padding: const EdgeInsets.all(10),
                    child: Row(children: [
                      Avatar(m['avatar'] as String?, '${m['username']}', frame: hex(m['frame'] as String?)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${m['username']}', raw: true, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                        Label(['Level ${m['level']}', if (m['title'] != null) m['title'], if (m['host'] == true) 'Host'].join(', ')),
                      ])),
                      AnimatedSwitcher(
                          duration: const Duration(milliseconds: 250), transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
                          child: Icon(m['ready'] == true ? Icons.check_circle : Icons.hourglass_empty, key: ValueKey(m['ready'] == true), color: m['ready'] == true ? C.teal : C.dim, semanticLabel: tr(m['ready'] == true ? 'Ready' : 'Not ready'))),
                      if (host && m['host'] != true) IconButton(tooltip: tr('Remove ${m['username']}'), onPressed: busy ? null : () => _kick(m), icon: const Icon(Icons.person_remove_outlined)),
                    ])))),
        ])),
        Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: SizedBox(
                width: double.infinity,
                child: host
                    ? FilledButton(onPressed: busy || blocked != null ? null : () => run('start_match'), child: Text(blocked ?? 'START MATCH'))
                    : FilledButton(onPressed: busy ? null : () => run('set_ready', {'is_ready': me['ready'] != true}), child: Text(me['ready'] == true ? 'NOT READY' : 'READY')))),
      ])),
    );
  }

  Future<void> _kick(Json m) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(backgroundColor: C.panel, title: Text('Remove ${m['username']}?'), content: const Text('They cannot rejoin this party.'), actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
            ]));
    if (ok == true) await run('kick_player', {'target': m['id']});
  }
}

/// Host only: centre, radius and safe objective spots.
class AreaScreen extends StatefulWidget {
  const AreaScreen(this.party, {super.key});
  final Json party;
  @override
  State<AreaScreen> createState() => _AreaScreenState();
}

class _AreaScreenState extends State<AreaScreen> {
  final mover = MapMover();
  late Json p = widget.party;
  Spot? center;
  int radius = 100;
  bool spots = false, busy = false;
  String? problem;

  @override
  void initState() {
    super.initState();
    radius = p['radius'] as int;
    if (p['lat'] != null) {
      center = (lat: (p['lat'] as num).toDouble(), lng: (p['lng'] as num).toDouble());
    } else {
      locate();
    }
  }

  Future<void> locate() async {
    setState(() => problem = null);
    final bad = await LocationService.check();
    if (bad != null) {
      if (mounted) setState(() => problem = bad == GpsProblem.off ? 'Turn on location to place the area.' : 'Allow location so the area can start where you are.');
      return;
    }
    try {
      final at = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)));
      if (!mounted) return;
      final had = center != null;
      setState(() => center = (lat: at.latitude, lng: at.longitude));
      if (had) mover.go(center!, radius.toDouble());
    } catch (_) {
      if (mounted) setState(() => problem = 'No GPS signal yet. Step outside and try again.');
    }
  }

  Future<void> go(Future<dynamic> Function() f) async {
    setState(() => busy = true);
    try {
      await f();
      p = await Api.map('party_state');
    } on GameError catch (e) {
      if (mounted) toast(context, '$e');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> saveArea() => go(() async {
        await Api.call('set_area', {'new_lat': center!.lat, 'new_lng': center!.lng, 'new_radius': radius});
        if (mounted) setState(() => spots = true);
        await Api.findSpots();
      });

  Future<void> custom() async {
    final t = TextEditingController(text: '$radius');
    final v = await showDialog<int>(
        context: context,
        builder: (c) => AlertDialog(backgroundColor: C.panel, title: const Text('Custom radius'), content: TextField(controller: t, autofocus: true, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('Metres, 30 to 2000'))), actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(c, int.tryParse(t.text)), child: const Text('Use')),
            ]));
    if (v == null || !mounted) return;
    if (v < 30 || v > 2000) return toast(context, 'Choose between 30 and 2000 metres.');
    setState(() => radius = v);
    mover.go(center!, v.toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final c = center;
    if (c == null) return Scaffold(appBar: AppBar(title: const Text('Playing area')), body: problem == null ? const Busy(text: 'Finding you') : Problem(problem!, locate));
    final pts = [for (final x in p['points'] as List) Map<String, dynamic>.from(x as Map)];
    final on = pts.where((x) => x['on'] == true).length, need = p['points_needed'] as int;
    return Scaffold(
      appBar: AppBar(title: Text(spots ? 'Safe spots' : 'Playing area')),
      body: Column(children: [
        Expanded(
            child: Stack(children: [
          GameMap(
              center: c, radius: radius.toDouble(), mover: mover,
              onTap: busy ? null : (at) => spots ? go(() => Api.call('add_safe_point', {'at_lat': at.lat, 'at_lng': at.lng})) : setState(() => center = at),
              rings: [MapRing(c, radius.toDouble(), C.red)],
              pins: [
                if (!spots) MapPin(c, const Icon(Icons.gps_fixed, color: C.red, size: 36), label: 'Centre'),
                if (spots)
                  for (final x in pts)
                    MapPin((lat: (x['lat'] as num).toDouble(), lng: (x['lng'] as num).toDouble()), Icon(x['on'] == true ? Icons.check_circle : Icons.cancel, color: x['on'] == true ? C.teal : const Color(0xFFFF6B7A), size: 26),
                        size: 34, label: x['on'] == true ? 'Safe spot' : 'Spot switched off', onTap: busy ? null : () => go(() => Api.call('toggle_safe_point', {'point': x['id']}))),
              ]),
          if (!spots) Positioned(right: 12, bottom: 24, child: FloatingActionButton(tooltip: tr('My location'), backgroundColor: C.panel, onPressed: locate, child: const Icon(Icons.my_location))),
          if (busy) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(color: C.red)),
        ])),
        Container(
            color: C.panel, width: double.infinity, padding: const EdgeInsets.all(16),
            child: SafeArea(
                top: false,
                child: spots
                    ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text('$on spots, $need needed', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: on >= need ? C.teal : C.gold)),
                        const SizedBox(height: 4),
                        Text('Objectives appear at random on these. Check each one: tap a spot to switch it off if it is near a road, water, private or unsafe. Tap the map to add your own.', style: TextStyle(color: C.dim)),
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(child: OutlinedButton(onPressed: busy ? null : () => setState(() => spots = false), child: const Text('AREA'))),
                          const SizedBox(width: 12),
                          Expanded(child: FilledButton(onPressed: busy || on < need ? null : () => Navigator.pop(context), child: const Text('DONE'))),
                        ]),
                      ])
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text('Tap the map to move the centre. Choose a public place away from traffic.', style: TextStyle(color: C.dim)),
                        const SizedBox(height: 12),
                        Row(children: [
                          for (final r in [50, 100, 250])
                            Expanded(
                                child: Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: _pick('$r m', radius == r, () {
                                      setState(() => radius = r);
                                      mover.go(c, r.toDouble());
                                    }))),
                          Expanded(child: _pick([50, 100, 250].contains(radius) ? 'Custom' : '$radius m', ![50, 100, 250].contains(radius), custom)),
                        ]),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: busy ? null : saveArea, child: const Text('FIND SAFE SPOTS')),
                      ]))),
      ]),
    );
  }

  Widget _pick(String t, bool on, VoidCallback f) => OutlinedButton(
      style: OutlinedButton.styleFrom(padding: EdgeInsets.zero, backgroundColor: on ? C.wine : null, side: BorderSide(color: on ? C.red : C.edge)), onPressed: f, child: FittedBox(child: Text(t)));
}
