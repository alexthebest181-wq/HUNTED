import 'dart:async';
import 'dart:typed_data';

import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/lang.dart';
import '../core/settings.dart';
import '../core/theme.dart';
import '../map/game_map.dart';
import '../puzzles/puzzles.dart';
import '../services/api.dart';
import '../services/location.dart';
import '../services/radio.dart';
import '../state/match_controller.dart';
import 'results.dart';

class MatchScreen extends StatefulWidget {
  const MatchScreen(this.id, {super.key});
  final String id;
  @override
  State<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends State<MatchScreen> {
  late final m = MatchController(widget.id);
  final mover = MapMover();
  String? selected; // objective id
  bool leaving = false, working = false;
  static const _shopId = 'shop';

  @override
  void initState() {
    super.initState();
    m.addListener(_watch);
    m.start();
  }

  void _watch() {
    if (m.over && !leaving) {
      leaving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ResultsScreen(widget.id)));
      });
    }
  }

  @override
  void dispose() {
    m.removeListener(_watch);
    m.dispose();
    super.dispose();
  }

  Spot at(Json j) => (lat: (j['lat'] as num).toDouble(), lng: (j['lng'] as num).toDouble());

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: false,
      child: ListenableBuilder(
          listenable: m,
          builder: (context, _) {
            final s = m.s;
            if (s == null) return Scaffold(body: m.offline ? Problem('${GameError('OFFLINE')}', m.beat) : const Busy(text: 'Entering the match'));
            if (!m.alive) return Scaffold(body: _Out(m));
            return Scaffold(body: Column(children: [_hud(s), Expanded(child: Stack(children: [_map(s), ..._overlays(s)])), _bottom(s)]));
          }));

  // ---- top: time, team, role, progress ----
  Widget _hud(Json s) {
    final p = s['progress'] as Map, role = s['role'] as Map, low = m.timeLeft < 60;
    return Container(
        color: C.panel,
        child: SafeArea(
            bottom: false,
            child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Column(children: [
                  Row(children: [
                    Expanded(child: InkWell(onTap: _team, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      FittedBox(fit: BoxFit.scaleDown, child: Text(m.survivor ? 'SURVIVOR' : 'KILLER', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5, color: m.survivor ? C.violet : C.red))),
                      Label('${role['name']}'),
                    ]))),
                    Column(children: [
                      Text(clock(m.timeLeft), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, fontFeatures: const [FontFeature.tabularFigures()], color: low ? C.gold : C.text)),
                      Label(m.phase == 'prep' ? 'Preparation' : 'Hunt'),
                    ]),
                    Expanded(child: Align(alignment: Alignment.centerRight, child: Semantics(label: tr('${s['coins']} coins'), excludeSemantics: true, child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.toll, size: 18, color: C.gold), const SizedBox(width: 4), Text('${s['coins']}', style: const TextStyle(fontWeight: FontWeight.w800))])))),
                  ]),
                  const SizedBox(height: 8),
                  Bar((p['done'] as num) / (p['need'] as num), height: 10, marks: p['need'] as int),
                  const SizedBox(height: 5),
                  Label(p['extraction'] == true ? 'Extraction is active' : 'Objectives ${p['done']} of ${p['need']}, hard ${p['hard_done']} of ${p['need_hard']}'),
                ]))));
  }

  // ---- map ----
  Widget _map(Json s) {
    final area = at(s), pos = m.gps.last, ex = s['extraction'] as Map?;
    return GameMap(
      center: area, radius: (s['radius'] as num).toDouble(), mover: mover, route: m.route, onTap: (_) => setState(() => selected = null),
      rings: [
        MapRing(area, (s['radius'] as num).toDouble(), C.red, fill: .04, width: 3),
        if (pos != null && pos.accuracy > 6) MapRing((lat: pos.latitude, lng: pos.longitude), pos.accuracy, C.text, width: 1),
        for (final t in m.list('traces')) MapRing(at(t), (t['radius'] as num).toDouble(), C.gold, fill: .18),
        if (ex != null) MapRing(at(Map.from(ex)), (ex['radius'] as num).toDouble(), C.teal, fill: .35, width: 4),
      ],
      pins: [
        for (final p in m.list('photos')) MapPin(at(p), const _Pin(Icons.photo_camera, C.gold), label: 'Old photo', onTap: () => _photo(p)),
        for (final o in m.list('objectives'))
          if (o['done'] != true)
            MapPin(at(o), _Pin(m.left(o['sabotaged_until']) > 0 ? Icons.flash_off : o['shielded'] == true ? Icons.shield : o['hard'] == true ? Icons.star : m.survivor ? Icons.circle : Icons.inventory_2,
                m.left(o['sabotaged_until']) > 0 ? const Color(0xFF6B5C78) : o['hard'] == true ? C.wine : C.red, on: selected == o['id']),
                size: 46, label: '${o['hard'] == true ? 'Hard objective' : 'Objective'}${m.left(o['sabotaged_until']) > 0 ? ', sabotaged' : ''}', onTap: () => setState(() => selected = o['id'] as String)),
        if (s['shop_at'] is Map) MapPin(at(Map.from(s['shop_at'] as Map)), _Pin(Icons.storefront, const Color(0xFF9A6A12), on: selected == _shopId), size: 46, label: 'Shop', onTap: () => setState(() => selected = _shopId)),
        if (ex != null) MapPin(at(Map.from(ex)), const _Pin(Icons.exit_to_app, C.teal), size: 46, label: 'Extraction'),
        for (final t in m.list('teammates')) MapPin(at(t), _Mate('${t['name']}', '${t['range']}'), size: 76, label: '${t['name']}, ${t['range']}'),
        if (pos != null) MapPin((lat: pos.latitude, lng: pos.longitude), Container(margin: const EdgeInsets.all(8), decoration: BoxDecoration(shape: BoxShape.circle, color: m.survivor ? C.violet : C.red, border: Border.all(color: Colors.white, width: 3))), size: 36, label: 'You'),
      ],
    );
  }

  List<Widget> _overlays(Json s) {
    final out = s['outside_left'] as num?, gps = m.gps.problem;
    Widget strip(String t, Color c, {IconData? i, VoidCallback? tap}) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Material(color: c, shape: cut(8), child: InkWell(onTap: tap, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: Row(children: [if (i != null) ...[Icon(i, size: 20), const SizedBox(width: 10)], Expanded(child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)))])))));
    final prox = (s['proximity'] as num?)?.toInt() ?? 0;
    return [
      Positioned(left: 10, right: 10, top: 10, child: Column(children: [
        if (m.offline) strip('Connection lost. Reconnecting.', const Color(0xFF4A3B12), i: Icons.wifi_off),
        if (gps != null)
          strip(switch (gps) { GpsProblem.off => 'Location is off. Tap to turn it on.', GpsProblem.denied => 'HUNTED needs your location. Tap to allow.', GpsProblem.blocked => 'Location is blocked. Tap to open settings.' }, const Color(0xFF5A1420), i: Icons.location_off, tap: () async {
            if (gps == GpsProblem.off) await Geolocator.openLocationSettings();
            if (gps == GpsProblem.blocked) await Geolocator.openAppSettings();
            await m.gps.start(background: true);
          })
        else if (s['gps_ok'] == false)
          strip('Weak GPS. Move into the open.', const Color(0xFF4A3B12), i: Icons.gps_not_fixed),
        if (s['moved_early'] == true) strip('HOLD YOUR POSITION until preparation ends.', const Color(0xFF5A1420), i: Icons.pan_tool),
        if (prox > 0) strip(prox == 3 ? 'DANGER' : prox == 2 ? 'Danger is close' : 'Something is near', prox == 3 ? const Color(0xFF9C1428) : const Color(0xFF5A1420), i: Icons.warning_amber),
        if (m.notice != null) strip(m.notice!.text, m.notice!.urgent ? C.wine : C.panel, i: m.notice!.urgent ? Icons.priority_high : null),
      ])),
      Positioned(left: 10, bottom: 24, child: Column(children: [
        FloatingActionButton.small(heroTag: 'me', tooltip: tr('Centre on me'), backgroundColor: C.panel, onPressed: () { final p = m.gps.last; if (p != null) mover.go((lat: p.latitude, lng: p.longitude)); }, child: const Icon(Icons.my_location)),
        if (m.phase == 'hunt') Padding(padding: const EdgeInsets.only(top: 8), child: FloatingActionButton.small(heroTag: 'deaf', tooltip: tr(m.radio.deafened ? 'Hear radio' : 'Silence radio'), backgroundColor: m.radio.deafened ? C.wine : C.panel, onPressed: m.radio.toggleDeafen, child: Icon(m.radio.deafened ? Icons.headset_off : Icons.headset))),
      ])),
      if (m.phase == 'hunt') Positioned.fill(child: _RadioButton(m)),
      if (out != null) Positioned.fill(child: IgnorePointer(child: Container(color: const Color(0xCC5A0A16), alignment: Alignment.center, padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.u_turn_left, size: 64), const SizedBox(height: 12),
        const Text('RETURN TO THE PLAYING AREA!', textAlign: TextAlign.center, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900)), const SizedBox(height: 12),
        Text(s['restricted'] == true ? 'You cannot act until you are back inside.' : '${out.toInt()}', style: TextStyle(fontSize: s['restricted'] == true ? 18 : 48, fontWeight: FontWeight.w900)),
      ])))),
    ];
  }

  // ---- bottom: context action plus a compact bar ----
  Widget _bottom(Json s) {
    final hunt = m.phase == 'hunt', role = s['role'] as Map;
    final list = m.list('objectives');
    Json? o;
    for (final x in list) {
      if (x['done'] != true && x['id'] == selected) o = x;
    }
    final shop = s['shop_at'] as Map?, atShop = shop?['in_range'] == true;
    if (o == null && selected != _shopId) {
      for (final x in list) {
        if (x['done'] != true && x['in_range'] == true) o = x;
      }
    }
    final wait = m.left(role['ready_at']), sab = m.left(s['sabotage_ready_at']);
    return Container(
        color: C.panel,
        child: SafeArea(
            top: false,
            child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (!hunt) Text(m.survivor ? 'Spread out. Photos you take become old clues for the Killers.' : 'Stay where you are. The hunt starts when the timer ends.', textAlign: TextAlign.center, style: TextStyle(color: C.dim)),
                  if (shop != null && (atShop || selected == _shopId)) Padding(padding: EdgeInsets.only(bottom: o == null ? 0 : 8), child: _shopRow(atShop)),
                  if (o != null) _objective(o),
                  if (hunt && m.survivor && s['extraction'] != null && o == null) Text((s['extraction'] as Map)['holding'] == true ? 'Hold this position. Do not leave the zone.' : 'Reach the extraction zone and stay inside it.', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, color: C.teal)),
                  const SizedBox(height: 8),
                  Row(children: [
                    if (!hunt && m.survivor) Expanded(child: FilledButton.icon(onPressed: working ? null : _camera, icon: const Icon(Icons.photo_camera), label: const Text('TAKE PHOTO'))),
                    if (hunt && m.survivor) Expanded(child: OutlinedButton.icon(onPressed: () => _items(false), icon: const Icon(Icons.backpack_outlined), label: const FittedBox(child: Text('ITEMS')))),
                    if (hunt && !m.survivor) ...[
                      Expanded(flex: 3, child: SizedBox(height: 64, child: FilledButton(onPressed: m.tagging ? null : m.tag, child: FittedBox(child: Text(m.tagging ? 'CHECKING' : 'TAG', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 3)))))),
                      const SizedBox(width: 8),
                      Expanded(flex: 2, child: SizedBox(height: 64, child: OutlinedButton(onPressed: sab > 0 ? null : () => m.act(() => Api.call('sabotage', {'m': m.id})), child: FittedBox(child: Text(sab > 0 ? 'SABOTAGE\n$sab s' : 'SABOTAGE', textAlign: TextAlign.center))))),
                    ],
                    if (hunt && role['ability'] != null) ...[
                      const SizedBox(width: 8),
                      Expanded(flex: 2, child: SizedBox(height: m.survivor ? 54 : 64, child: OutlinedButton(onPressed: wait > 0 ? null : _ability, child: FittedBox(child: Text(wait > 0 ? '${role['ability']}\n$wait s' : '${role['ability']}', textAlign: TextAlign.center))))),
                    ],
                  ]),
                ]))));
  }

  Widget _shopRow(bool near) => Row(children: [
        const Icon(Icons.storefront, color: C.gold), const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Shop', style: TextStyle(fontWeight: FontWeight.w800)),
          Label(near ? 'You are in range' : 'Get within 5 metres'),
        ])),
        FilledButton(onPressed: near ? () => _items(true) : null, child: const Text('OPEN SHOP')),
      ]);

  Widget _objective(Json o) {
    final sab = m.left(o['sabotaged_until']), near = o['in_range'] == true;
    final ses = s2(o['id']);
    final name = o['kind'] != null ? puzzleNames[o['kind']]! : o['hard'] == true ? 'Hard objective' : 'Objective';
    return Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(name, style: const TextStyle(fontWeight: FontWeight.w800)),
        Label(sab > 0 ? 'Sabotaged for $sab s' : near ? (ses?['solved'] == true ? 'Solved. Stay here until it finishes.' : 'You are in range') : 'Get within 5 metres', color: sab > 0 ? C.gold : null),
        if (ses?['solved'] == true) Padding(padding: const EdgeInsets.only(top: 6, right: 12), child: Bar((ses!['active'] as num) / (ses['required'] as num))),
      ])),
      FilledButton(onPressed: near && sab == 0 && !working && ses?['solved'] != true ? () => _start(o) : null, child: Text(ses == null ? 'START' : 'CONTINUE')),
    ]);
  }

  Json? s2(Object? id) {
    final x = m.s?['session'] as Map?;
    return x != null && x['objective'] == id ? Map.from(x) : null;
  }

  Future<void> _start(Json o) async {
    setState(() => working = true);
    final r = await m.act(() => Api.map('start_objective', {'m': m.id, 'objective': o['id']}));
    if (mounted) setState(() => working = false);
    if (r == null || !mounted) return;
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => _PuzzleSheet(m, r));
  }

  Future<void> _camera() async {
    final XFile? x;
    try {
      x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1024, maxHeight: 1024, imageQuality: 70, requestFullMetadata: false);
    } catch (_) {
      return m.say('The camera is not available.');
    }
    if (x == null || !mounted) return;
    setState(() => working = true);
    final path = '${m.id}/${Api.db.auth.currentUser!.id}/${DateTime.now().millisecondsSinceEpoch}.jpg';
    final ok = await m.act(() async {
      await Api.upload('match-photos', path, await x!.readAsBytes());
      await Api.call('add_photo', {'m': m.id, 'photo_path': path});
      return true;
    });
    if (ok == true) m.say('Photo saved. Move away before the hunt starts.');
    if (mounted) setState(() => working = false);
  }

  void _photo(Json p) => showDialog<void>(context: context, builder: (_) => Dialog(backgroundColor: C.panel, child: Column(mainAxisSize: MainAxisSize.min, children: [
        FutureBuilder<Uint8List>(future: Api.photo(p['path'] as String), builder: (_, f) => f.hasData ? Image.memory(f.data!, fit: BoxFit.contain, height: 380) : SizedBox(height: 200, child: f.hasError ? const Center(child: Text('Photo unavailable')) : const Busy())),
        Padding(padding: const EdgeInsets.all(14), child: Text('Taken about ${p['minutes_ago']} minutes ago. They have probably moved.', textAlign: TextAlign.center)),
      ])));

  Future<void> _ability() async {
    final role = m.s!['role'] as Map;
    if ((role['id'] == 'engineer' || role['id'] == 'hacker') && _objectiveId == null) return m.say('Tap an objective on the map first.');
    final r = await m.act(() => Api.map('use_ability', {'m': m.id, 'target': _objectiveId}));
    if (r == null || !mounted) return;
    if (r['objective'] != null) {
      setState(() => selected = r['objective'] as String);
      m.say('Best next: ${puzzleNames[r['kind']]}');
    } else {
      m.say('${role['ability']} active');
    }
  }

  void _team() => showModalBottomSheet<void>(context: context, builder: (_) => ListenableBuilder(listenable: m, builder: (_, _) {
        final role = m.s!['role'] as Map;
        return SafeArea(child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(20), children: [
          Text('${role['name']}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)), const SizedBox(height: 4), Text('${role['description']}', style: TextStyle(color: C.dim)),
          const SizedBox(height: 12),
          if (m.s!['role_revealed'] != true) OutlinedButton(onPressed: () => m.act(() => Api.call('reveal_role', {'m': m.id})), child: const Text('SHOW MY ROLE TO MY TEAM')) else const Label('Your team can see your role.'),
          const SizedBox(height: 16),
          for (final t in m.list('team_list')) ListTile(contentPadding: EdgeInsets.zero, leading: Icon(t['status'] == 'disconnected' ? Icons.signal_wifi_off : Icons.person, color: t['status'] == 'disconnected' ? C.dim : C.text), title: Text('${t['name']}${t['me'] == true ? ' (you)' : ''}'), subtitle: Text('${t['role'] ?? 'Role hidden'}${t['status'] == 'disconnected' ? ', disconnected' : ''}', style: TextStyle(color: C.dim))),
        ]));
      }));

  /// The shop (buy, only while standing there) or the player's own items (use, anywhere).
  void _items(bool store) => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => FractionallySizedBox(heightFactor: .75, child: _MatchShop(m, () => _objectiveId, store)));
  String? get _objectiveId => selected == _shopId ? null : selected;
}

class _Pin extends StatelessWidget {
  const _Pin(this.icon, this.color, {this.on = false});
  final IconData icon;
  final Color color;
  final bool on;
  @override
  Widget build(BuildContext context) => Center(child: Container(width: 34, height: 34, decoration: ShapeDecoration(color: color, shape: BeveledRectangleBorder(borderRadius: BorderRadius.circular(9), side: BorderSide(color: Colors.white, width: on ? 4 : 1.5))), child: Icon(icon, size: 18, color: Colors.white)));
}

class _Mate extends StatelessWidget {
  const _Mate(this.name, this.range);
  final String name, range;
  @override
  Widget build(BuildContext context) => FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 22, height: 22, decoration: BoxDecoration(color: C.teal, border: Border.all(color: Colors.white, width: 2)), child: const Icon(Icons.person, size: 14, color: C.bg)),
        Container(color: C.bg, padding: const EdgeInsets.symmetric(horizontal: 4), child: Text('$name, $range', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700))),
      ]));
}

class _RadioButton extends StatelessWidget {
  const _RadioButton(this.m);
  final MatchController m;

  Future<void> _down(BuildContext context) async {
    try {
      if (await m.radio.press() && context.mounted) {
        await m.radio.release();
        if (!context.mounted) return;
        final go = await showDialog<bool>(context: context, builder: (c) => AlertDialog(backgroundColor: C.panel, title: const Text('Radio disrupted'), content: const Text('Transmitting now shows Killers your rough area.'), actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('CANCEL')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('TRANSMIT'))]));
        // The finger has left the button, so this opens a short timed transmission instead.
        if (go == true) {
          await m.radio.press(confirmed: true);
          await Future<void>.delayed(const Duration(seconds: 6));
          await m.radio.release();
        }
      }
    } on GameError catch (e) {
      m.say('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = m.radio, s = Settings.instance, on = r.link == RadioLink.on, cut2 = m.left(m.s?['disrupted_until']) > 0;
    const z = 84.0;
    return LayoutBuilder(builder: (_, b) {
      final right = s.radioX > .5;
      return Stack(children: [
        Positioned(
            left: 8 + s.radioX * (b.maxWidth - z - 16), top: 8 + s.radioY * (b.maxHeight - z - 24),
            child: Semantics(
                button: true, label: tr(on ? 'Hold to talk' : 'Radio not connected'),
                child: Listener(
                    onPointerDown: on ? (_) => _down(context) : (_) => m.say(r.error ?? 'Radio is connecting'),
                    onPointerUp: (_) => r.release(), onPointerCancel: (_) => r.release(),
                    child: Container(
                        width: z, height: z,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: !on ? const Color(0xFF332A3A) : r.talking ? C.red : C.panel, border: Border.all(color: r.talking ? Colors.white : C.red, width: r.talking ? 5 : 3)),
                        child: Icon(cut2 ? Icons.portable_wifi_off : on ? Icons.mic : Icons.mic_off, size: 36))))),
        if (r.speakers.isNotEmpty || r.talking)
          Positioned(left: right ? 60 : null, right: right ? 8 + z : 8, bottom: 30, child: IgnorePointer(child: Align(alignment: Alignment.centerRight, child: Container(color: C.panel, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text(r.talking ? 'You are talking' : r.speakers.join(', '), raw: !r.talking, style: const TextStyle(fontWeight: FontWeight.w700)))))),
      ]);
    });
  }
}

class _PuzzleSheet extends StatefulWidget {
  const _PuzzleSheet(this.m, this.session);
  final MatchController m;
  final Json session;
  @override
  State<_PuzzleSheet> createState() => _PuzzleSheetState();
}

class _PuzzleSheetState extends State<_PuzzleSheet> {
  bool closing = false;
  String get id => widget.session['objective'] as String;

  Future<Json?> _submit(List<dynamic> a) async {
    final r = await widget.m.act(() => Api.map('submit_objective', {'m': widget.m.id, 'objective': id, 'answer': a}));
    if (r?['ok'] == true && r?['done'] != true) widget.m.say('Solved. Stay in range until it finishes.');
    if (r?['ok'] == true) _close();
    return r;
  }

  void _close() {
    if (closing || !mounted) return;
    closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: widget.m,
      builder: (_, _) {
        final o = widget.m.list('objectives').where((x) => x['id'] == id).firstOrNull;
        if (o == null || o['done'] == true || !widget.m.alive) _close();
        final sab = widget.m.left(o?['sabotaged_until']), away = o != null && o['in_range'] != true;
        final kind = widget.session['kind'] as String;
        return SafeArea(
            child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    Expanded(child: Text(puzzleNames[kind]!, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900))),
                    Text(clock(widget.m.timeLeft), style: const TextStyle(fontWeight: FontWeight.w700)),
                    IconButton(tooltip: tr('Close'), onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
                  ]),
                  if (widget.m.notice != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(widget.m.notice!.text, style: const TextStyle(color: C.gold))),
                  const SizedBox(height: 8),
                  Stack(alignment: Alignment.center, children: [
                    IgnorePointer(ignoring: away || sab > 0, child: Opacity(opacity: away || sab > 0 ? .25 : 1, child: PuzzleView(kind: kind, data: Map.from(widget.session['puzzle'] as Map), submit: _submit))),
                    if (away || sab > 0) Text(sab > 0 ? 'SABOTAGED\n$sab s' : 'PAUSED\nReturn to the objective', textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                  ]),
                ])));
      });
}

class _MatchShop extends StatefulWidget {
  const _MatchShop(this.m, this.selected, this.store);
  final MatchController m;
  final String? Function() selected;
  final bool store;
  @override
  State<_MatchShop> createState() => _MatchShopState();
}

class _MatchShopState extends State<_MatchShop> {
  String? busy;

  Future<void> _buy(Json i) async {
    setState(() => busy = i['id'] as String);
    await widget.m.act(() => Api.call('buy_item', {'m': widget.m.id, 'item': i['id']}));
    if (mounted) setState(() => busy = null);
  }

  Future<void> _use(Json i) async {
    final id = i['id'] as String, sel = widget.selected();
    String? text;
    if (const ['override', 'route_planner', 'relocator'].contains(id) && sel == null) {
      Navigator.pop(context);
      return widget.m.say('Tap an objective on the map, then use the item.');
    }
    if (id == 'emergency') {
      final t = TextEditingController();
      text = await showDialog<String>(context: context, builder: (c) => AlertDialog(backgroundColor: C.panel, title: const Text('Emergency transmission'), content: TextField(controller: t, autofocus: true, maxLength: 80, decoration: InputDecoration(labelText: tr('Message to your team'))), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(c, t.text), child: const Text('Send'))]));
      if (text == null || !mounted) return;
    }
    setState(() => busy = id);
    final r = await widget.m.act(() => Api.map('use_item', {'m': widget.m.id, 'item': id, 'target': sel, 'message': text}));
    if (r != null) widget.m.say(r['placed'] == true ? 'Decoy placed. Trigger it within 3 minutes.' : r['expired'] == true ? 'The decoy had expired.' : '${i['name']} used');
    if (r != null && id == 'route_planner') {
      final w = await widget.m.act(() => Api.function('route', {'match': widget.m.id}));
      if (w != null) widget.m.route = [for (final p in w['route'] as List) (lat: ((p as List)[0] as num).toDouble(), lng: (p[1] as num).toDouble())];
    }
    if (mounted) {
      setState(() => busy = null);
      if (r != null) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: widget.m,
      builder: (_, _) {
        final coins = (widget.m.s?['coins'] as num?) ?? 0, store = widget.store, items = [for (final i in widget.m.list('shop')) if (store || i['bought'] == true) i];
        final near = (widget.m.s?['shop_at'] as Map?)?['in_range'] == true;
        return Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(20, 14, 8, 6), child: Row(children: [
            Expanded(child: Text(store ? 'Survivor shop' : 'Your items', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900))),
            const Icon(Icons.toll, size: 20, color: C.gold), const SizedBox(width: 6), Text('$coins', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            IconButton(tooltip: tr('Close'), onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ])),
          if (widget.m.notice != null) Text(widget.m.notice!.text, style: const TextStyle(color: C.gold)),
          if (store && !near) Container(width: double.infinity, margin: const EdgeInsets.fromLTRB(20, 4, 20, 8), padding: const EdgeInsets.all(12), color: const Color(0xFF4A3B12), child: const Text('You left the shop. Go back to buy.', style: TextStyle(fontWeight: FontWeight.w700))),
          if (!store && items.isEmpty) Expanded(child: Center(child: Padding(padding: const EdgeInsets.all(28), child: Text('You have no items yet. Walk to the shop on the map to buy some.', textAlign: TextAlign.center, style: TextStyle(color: C.dim, height: 1.4)))))
          else Expanded(child: ListView.separated(padding: const EdgeInsets.fromLTRB(20, 4, 20, 20), itemCount: items.length, separatorBuilder: (_, _) => const Divider(height: 20), itemBuilder: (_, n) {
            final i = items[n], bought = i['bought'] == true, used = i['used'] == true, price = i['price'] as int, placed = (i['data'] as Map?)?['until'];
            return Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${i['name']}', style: const TextStyle(fontWeight: FontWeight.w800)), const SizedBox(height: 2), Text('${i['description']}', style: TextStyle(color: C.dim, height: 1.3)), const SizedBox(height: 4),
                Label(used ? 'Used' : placed != null ? 'Placed, ${clock(widget.m.left(placed))} left' : bought ? 'Ready' : coins < price ? '$price coins, ${price - coins} short' : '$price coins', color: bought && !used ? C.teal : C.gold),
              ])),
              const SizedBox(width: 12),
              if (used) Icon(Icons.check, semanticLabel: tr('Used'))
              else if (bought && i['id'] == 'last_chance') Icon(Icons.shield, color: C.teal, semanticLabel: tr('Active until needed'))
              else if (bought) FilledButton(onPressed: busy != null ? null : () => _use(i), child: Text(placed != null ? 'TRIGGER' : i['id'] == 'decoy' ? 'PLACE' : 'USE'))
              else OutlinedButton(onPressed: busy != null || coins < price || !near ? null : () => _buy(i), child: const Text('BUY')),
            ]);
          })),
        ]);
      });
}

class _Out extends StatelessWidget {
  const _Out(this.m);
  final MatchController m;
  @override
  Widget build(BuildContext context) {
    final st = m.s!['status'], hunted = st == 'eliminated';
    return Container(
        width: double.infinity,
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [hunted ? const Color(0xFF5A0A16) : const Color(0xFF17302C), C.bg])),
        child: SafeArea(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(hunted ? Icons.gps_fixed : st == 'escaped' ? Icons.exit_to_app : Icons.signal_wifi_off, size: 88, color: hunted ? C.red : C.teal), const SizedBox(height: 24),
          Text(hunted ? 'YOU HAVE BEEN HUNTED' : st == 'escaped' ? 'YOU ESCAPED' : 'YOU WERE AWAY TOO LONG', textAlign: TextAlign.center, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900)), const SizedBox(height: 16),
          Text(hunted ? 'Your radio is off. Walk back to the meeting point and keep what you know to yourself.' : 'Results appear here when the match ends.', textAlign: TextAlign.center, style: TextStyle(color: C.dim, height: 1.4)), const SizedBox(height: 32),
          Text('Match ends in ${clock(m.timeLeft)} at the latest', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)), const SizedBox(height: 24),
          OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('LEAVE THIS SCREEN')),
        ]))));
  }
}
