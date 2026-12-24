import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Text;
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/lang.dart';
import '../core/brand.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../services/api.dart';
import 'lobby.dart';
import 'match.dart';
import 'profile.dart';
import 'settings.dart';
import 'shop.dart';

/// Main navigation. Holds the profile and hands it to each tab.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  final seen = {0}; // Tabs already built. They keep their place when you come back.
  DateTime loaded = DateTime(0);
  bool busy = false;
  Json? me;
  String? error;

  @override
  void initState() {
    super.initState();
    load(first: true);
  }

  Future<void> load({bool first = false}) async {
    try {
      final p = await Api.map('my_profile');
      if (!mounted) return;
      setState(() {
        me = p;
        error = null;
        loaded = DateTime.now();
      });
      // Coming back after a crash or restart: straight into the running match or lobby.
      if (first && p['active_match'] != null) {
        await _push(MatchScreen(p['active_match'] as String));
      } else if (first && p['party'] != null) {
        await _push(const LobbyScreen());
      }
    } on GameError catch (e) {
      if (mounted) setState(() => error = '$e');
      if (mounted && me != null && !first) toast(context, '$e');
    }
  }

  Future<void> _push(Widget w) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => w));
    if (mounted) await load();
  }

  Future<bool> _ready() async {
    if (me!['safety_accepted'] == true) return true;
    final ok = await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const SafetyScreen()));
    if (ok == true) await load();
    return ok == true;
  }

  Future<void> _enter(Future<dynamic> Function() f) async {
    if (busy || !await _ready() || !mounted || busy) return; // A double tap must not open two lobbies.
    setState(() => busy = true);
    try {
      if (me!['party'] == null) await f();
      if (mounted) setState(() => busy = false);
      if (mounted) await _push(const LobbyScreen());
    } on GameError catch (e) {
      if (mounted) toast(context, '$e');
      if (e.code == 'ALREADY_IN_PARTY') await load();
    } finally {
      if (mounted && busy) setState(() => busy = false);
    }
  }

  void create() => _enter(() => Api.call('create_party'));
  Future<void> join() async {
    if (!await _ready() || !mounted) return;
    final code = await Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => const JoinScreen()));
    if (code != null) await _enter(() => Api.call('join_party', {'party_code': code}));
  }

  @override
  Widget build(BuildContext context) {
    Lang.watch(context); // The tab labels below are plain strings.
    if (me == null) return Scaffold(body: error == null ? const Center(child: Logo()) : Problem(error!, () => load(first: true)));
    return Scaffold(
      body: SafeArea(
          child: Stack(children: [
        IndexedStack(index: tab, children: [
          for (var i = 0; i < 5; i++)
            if (!seen.contains(i))
              const SizedBox.shrink()
            else
              // Runs only while visible, and slides in each time the tab is opened.
              TickerMode(
                  enabled: i == tab,
                  child: AnimatedSlide(
                      offset: i == tab ? Offset.zero : const Offset(0, .015), duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic,
                      child: AnimatedOpacity(opacity: i == tab ? 1 : 0, duration: const Duration(milliseconds: 180), child: _tab(i)))),
        ]),
        if (busy) const Positioned(left: 0, right: 0, top: 0, child: LinearProgressIndicator(color: C.red, backgroundColor: Colors.transparent, minHeight: 3)),
      ])),
      bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: C.edge))),
          child: NavigationBar(
              backgroundColor: C.panel, indicatorColor: C.wine, indicatorShape: cut(8), selectedIndex: tab, onDestinationSelected: _open,
              destinations: [
                NavigationDestination(icon: const Icon(Icons.home_outlined), label: tr('Home')),
                NavigationDestination(icon: const Icon(Icons.gps_fixed), label: tr('Play')),
                NavigationDestination(icon: const Icon(Icons.person_outline), label: tr('Profile')),
                NavigationDestination(icon: const Icon(Icons.storefront_outlined), label: tr('Shop')),
                NavigationDestination(icon: const Icon(Icons.tune), label: tr('Settings')),
              ])),
    );
  }

  void _open(int i) {
    setState(() {
      tab = i;
      seen.add(i);
    });
    // Everything that changes the profile reloads it already; this only catches news from elsewhere.
    if (DateTime.now().difference(loaded).inSeconds > 20) load();
  }

  Widget _tab(int i) => switch (i) {
        0 => _Home(me!, onPlay: () => _open(1), create: create, join: join, reload: load),
        1 => _Play(me!, create: create, join: join, resume: () => _push(me!['active_match'] != null ? MatchScreen(me!['active_match'] as String) : const LobbyScreen())),
        2 => ProfileScreen(me!, reload: load),
        3 => ShopScreen(me!, reload: load),
        _ => SettingsScreen(me!, reload: load),
      };
}

class Coins extends StatelessWidget {
  const Coins(this.n, {super.key});
  final Object? n;
  @override
  Widget build(BuildContext context) => Semantics(
      label: tr('$n coins'),
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.toll, size: 20, color: C.gold), const SizedBox(width: 6), Count((n as num?)?.toInt() ?? 0, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17))]));
}

class LevelBar extends StatelessWidget {
  const LevelBar(this.l, {super.key});
  final Json l;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('Level ${l['level']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)), Label('${l['xp']} / ${l['needed']} XP')]),
        const SizedBox(height: 8),
        Bar((l['xp'] as num) / (l['needed'] as num)),
      ]);
}

class _Home extends StatelessWidget {
  const _Home(this.me, {required this.onPlay, required this.create, required this.join, required this.reload});
  final Json me;
  final VoidCallback onPlay, create, join;
  final Future<void> Function() reload;
  @override
  Widget build(BuildContext context) {
    final history = me['history'] as List;
    return RefreshIndicator(
        onRefresh: reload,
        child: ListView(padding: const EdgeInsets.all(20), children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Expanded(child: Text('${me['username']}', raw: true, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))), Coins(me['coins'])]),
          const SizedBox(height: 28),
          const Rise(from: 24, child: Center(child: Logo(width: 260))),
          const SizedBox(height: 32),
          Rise(
              order: 2,
              child: Container(
                  height: 76, clipBehavior: Clip.none,
                  decoration: ShapeDecoration(shape: cut(16), gradient: C.brand, shadows: const [BoxShadow(color: Color(0x66E1263C), blurRadius: 26, offset: Offset(0, 6))]),
                  child: TextButton(
                      style: TextButton.styleFrom(shape: cut(16), foregroundColor: Colors.white, minimumSize: const Size.fromHeight(76)),
                      onPressed: onPlay, child: const Text('PLAY', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 6))))),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: create, child: const Text('CREATE PARTY', textAlign: TextAlign.center))),
            const SizedBox(width: 12),
            Expanded(child: OutlinedButton(onPressed: join, child: const Text('JOIN PARTY', textAlign: TextAlign.center))),
          ]),
          const SizedBox(height: 24),
          Panel(child: LevelBar(Map.from(me['level'] as Map))),
          const SizedBox(height: 24),
          const Text('Last match', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          if (history.isEmpty) Text('No matches yet. Get at least 4 people together outdoors.', style: TextStyle(color: C.dim)) else MatchRow(Map.from(history.first as Map)),
        ]));
  }
}

class MatchRow extends StatelessWidget {
  const MatchRow(this.m, {super.key});
  final Json m;
  @override
  Widget build(BuildContext context) {
    final won = m['winner'] == m['team'];
    return Panel(
        accent: won ? C.red : null,
        child: Row(children: [
          Icon(won ? Icons.emoji_events : Icons.close, color: won ? C.gold : C.dim, semanticLabel: tr(won ? 'Won' : 'Lost')),
          const SizedBox(width: 14),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${won ? 'Won' : 'Lost'} as ${m['role']}', style: const TextStyle(fontWeight: FontWeight.w700)),
            Label('${DateTime.parse('${m['ended_at']}').toLocal().toString().substring(0, 16)}, ${m['status']}'),
          ])),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text('+${m['xp']} XP'), Label('+${m['coins']} coins', color: C.gold)]),
        ]));
  }
}

class _Play extends StatelessWidget {
  const _Play(this.me, {required this.create, required this.join, required this.resume});
  final Json me;
  final VoidCallback create, join, resume;
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(20), children: [
        const Text('Play', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
        const SizedBox(height: 16),
        if (me['party'] != null || me['active_match'] != null)
          Panel(
              accent: C.red,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(me['active_match'] != null ? 'Your match is still running.' : 'You are in a party.', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
                const SizedBox(height: 12),
                FilledButton(onPressed: resume, child: const Text('RETURN')),
              ]))
        else ...[
          _card(Icons.add_circle_outline, 'Create party', 'Host a match. Friends scan your QR code.', create),
          const SizedBox(height: 12),
          _card(Icons.qr_code_scanner, 'Join party', 'Scan a QR code or type a party code.', join),
        ],
        const SizedBox(height: 24),
        const Text('How a match works', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        for (final t in const [
          '4 to 15 players. Teams and roles are random.',
          '3 minutes to prepare. Survivors spread out and may leave photo clues. Killers stay put.',
          '15 minutes to hunt. Survivors complete 6 objectives, 2 of them hard, then hold the extraction zone.',
          'The shop is at a random spot on the map. Survivors must walk there to buy items.',
          'Killers must catch every Survivor first. A tag is a button press at about 2 metres. Never touch anyone.',
        ])
          Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(t, style: TextStyle(color: C.dim, height: 1.4))),
        TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SafetyScreen(readOnly: true))), child: const Text('Read the safety rules')),
      ]);
  Widget _card(IconData i, String t, String d, VoidCallback f) => Panel(
      onTap: f,
      child: Row(children: [
        Icon(i, size: 34, color: C.red),
        const SizedBox(width: 16),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), const SizedBox(height: 4), Text(d, style: TextStyle(color: C.dim))])),
      ]));
}

/// Party codes travel as "hunted:ABC123".
String? readPartyCode(String? raw) => RegExp(r'^(?:hunted:)?([A-Z0-9]{6})$').firstMatch((raw ?? '').trim().toUpperCase().replaceFirst('HUNTED:', 'hunted:'))?.group(1);

class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key});
  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  final text = TextEditingController();
  bool done = false;
  void _finish(String? raw) {
    final c = readPartyCode(raw);
    if (done) return;
    if (c == null) return toast(context, 'That is not a HUNTED party code.');
    done = true;
    Navigator.pop(context, c);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Join party')),
      body: Column(children: [
        Expanded(
            child: MobileScanner(
                onDetect: (b) => _finish(b.barcodes.firstOrNull?.rawValue),
                errorBuilder: (_, _) => const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('The camera is not available. Allow it in system settings, or type the code below.', textAlign: TextAlign.center))))),
        SafeArea(
            top: false,
            child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(children: [
                  Expanded(child: TextField(controller: text, textCapitalization: TextCapitalization.characters, autocorrect: false, onSubmitted: _finish, decoration: InputDecoration(labelText: tr('Party code')))),
                  const SizedBox(width: 12),
                  FilledButton(onPressed: () => _finish(text.text), child: const Text('JOIN')),
                ]))),
      ]));
}

class SafetyScreen extends StatefulWidget {
  const SafetyScreen({super.key, this.readOnly = false});
  final bool readOnly;
  @override
  State<SafetyScreen> createState() => _SafetyScreenState();
}

class _SafetyScreenState extends State<SafetyScreen> {
  bool busy = false;
  static const rules = [
    ('Look up', 'Watch where you walk. Stop before you use the screen.'),
    ('Stay off roads', 'No objective is worth crossing traffic. Walk near roads.'),
    ('Public places only', 'No private property, restricted areas or buildings. Ask permission where it is needed.'),
    ('Feet on the ground', 'No climbing trees, walls or roofs. No dangerous hiding places.'),
    ('Never touch anyone', 'Tags are a button press. No grabbing, pushing or tackling.'),
    ('Leave others alone', 'Do not chase, follow or photograph people who are not playing.'),
    ('Know when to stop', 'If someone is hurt, lost or uncomfortable, end the game and help. Call emergency services if needed.'),
  ];
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Safety rules')),
      body: SafeArea(
          child: Column(children: [
        Expanded(
            child: ListView(padding: const EdgeInsets.all(20), children: [
          const Text('Your safety matters more than winning.', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          for (final (t, d) in rules)
            Padding(padding: const EdgeInsets.only(bottom: 16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: C.text)), const SizedBox(height: 2), Text(d, style: TextStyle(color: C.dim, height: 1.4))])),
          Text('During a match the server uses your location to run the game. Teammates within 30 metres can see you. The other team never can. Your location is erased when the match ends.', style: TextStyle(color: C.dim, height: 1.4)),
        ])),
        if (!widget.readOnly)
          Padding(
              padding: const EdgeInsets.all(20),
              child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                      onPressed: busy
                          ? null
                          : () async {
                              setState(() => busy = true);
                              try {
                                await Api.call('accept_safety');
                                if (context.mounted) Navigator.pop(context, true);
                              } on GameError catch (e) {
                                if (context.mounted) toast(context, '$e');
                                if (mounted) setState(() => busy = false);
                              }
                            },
                      child: const Text('I WILL PLAY SAFELY')))),
      ])));
}
