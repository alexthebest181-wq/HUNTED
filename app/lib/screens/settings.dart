import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/lang.dart';
import '../core/config.dart';
import '../core/settings.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../services/feedback.dart';
import '../services/location.dart';
import 'shell.dart' show SafetyScreen;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen(this.me, {super.key, required this.reload});
  final Json me;
  final Future<void> Function() reload;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final s = Settings.instance;
  String gps = 'Checking';

  @override
  void initState() {
    super.initState();
    _gps(false);
  }

  Future<void> _gps(bool ask) async {
    final p = await LocationService.check(ask: ask);
    if (ask && p == GpsProblem.blocked) await Geolocator.openAppSettings();
    if (ask && p == GpsProblem.off) await Geolocator.openLocationSettings();
    if (mounted) setState(() => gps = switch (p) { null => 'Allowed', GpsProblem.off => 'Location is turned off on this phone', GpsProblem.denied => 'Not allowed yet', GpsProblem.blocked => 'Blocked in system settings' });
  }

  Future<String?> _ask(String title, String label, String ok) {
    final t = TextEditingController();
    return showDialog<String>(context: context, builder: (c) => AlertDialog(backgroundColor: C.panel, title: Text(title), content: TextField(controller: t, autofocus: true, decoration: InputDecoration(labelText: tr(label))), actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(c, t.text.trim()), child: Text(ok))]));
  }

  Future<void> _try(Future<void> Function() f, String done) async {
    try {
      await f();
      if (mounted) toast(context, done);
    } on GameError catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget head(String t) => Padding(padding: const EdgeInsets.fromLTRB(20, 26, 20, 4), child: Text(t, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.red)));
    Widget sw(String t, String? d, bool v, void Function(bool) f) => SwitchListTile(title: Text(t), subtitle: d == null ? null : Text(d, style: TextStyle(color: C.dim)), value: v, onChanged: (x) => setState(() => f(x)));
    Widget tile(String t, String? d, VoidCallback f, {Color? c}) => ListTile(title: Text(t, style: TextStyle(color: c)), subtitle: d == null ? null : Text(d, style: TextStyle(color: C.dim)), trailing: const Icon(Icons.chevron_right), onTap: f);
    return ListView(padding: const EdgeInsets.symmetric(vertical: 20), children: [
      const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: Text('Settings', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900))),
      ListTile(title: const Text('Language'), trailing: DropdownButton<String>(value: s.language, dropdownColor: C.panel, underline: const SizedBox(), onChanged: (v) => setState(() => s.language = v!), items: [for (final e in languages.entries) DropdownMenuItem(value: e.key, child: Text(e.value))])),
      head('Sound and vibration'),
      ListTile(title: const Text('Effects volume'), subtitle: Slider(value: s.effects, onChanged: (v) => setState(() => s.effects = v), onChangeEnd: (_) => Cue.play('beep'))),
      sw('Vibration', 'Also used for the warning when a Killer is near', s.vibration, (v) => s.vibration = v),
      sw('Alerts when the phone is locked', 'Danger, sabotage and extraction during a match', s.alerts, (v) => s.alerts = v),
      head('Radio'),
      sw('Radio static', 'Background hiss while someone talks', s.radioStatic, (v) => s.radioStatic = v),
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Radio button position', style: TextStyle(fontSize: 16)), const SizedBox(height: 4), const Label('Drag it to where your thumb rests.'), const SizedBox(height: 10), const RadioPlacer(),
      ])),
      head('Display and map'),
      ListTile(title: const Text('Text size'), subtitle: Slider(value: s.textScale, min: .9, max: 1.4, divisions: 5, label: '${(s.textScale * 100).round()}%', onChanged: (v) => setState(() => s.textScale = v))),
      sw('High contrast', 'Brighter outlines and secondary text', s.highContrast, (v) => s.highContrast = v),
      sw('Dark map', 'Turn off for bright sunlight', s.darkMap, (v) => s.darkMap = v),
      head('Battery'),
      sw('Battery-saving mode', 'Fewer GPS updates and simpler map. Tags and objectives may respond a little later.', s.batterySaver, (v) => s.batterySaver = v),
      head('Privacy and permissions'),
      tile('Location', gps, () => _gps(true)),
      sw('Bluetooth tag check', 'Broadcasts a random code during a match so close tags are more accurate', s.bluetooth, (v) => s.bluetooth = v),
      tile('Safety and location use', null, () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SafetyScreen(readOnly: true)))),
      head('Account'),
      tile('Change username', '${widget.me['username']}', () async {
        final n = await _ask('Change username', 'New username', 'Save');
        if (n == null || n.isEmpty) return;
        await _try(() async {
          await Api.call('set_username', {'name': n});
          await widget.reload();
        }, 'Username changed');
      }),
      tile('Sign out', null, () => Api.db.auth.signOut()),
      tile('Delete account', 'Erases your profile, progress and coins', () async {
        final n = await _ask('Delete your account? This cannot be undone.', 'Type your username to confirm', 'Delete');
        if (n == null) return;
        if (n != widget.me['username']) {
          if (context.mounted) toast(context, 'The username did not match. Nothing was deleted.');
          return;
        }
        await _try(() async {
          await Api.call('delete_account');
          await Api.db.auth.signOut();
        }, 'Account deleted');
      }, c: const Color(0xFFFF6B7A)),
      Padding(padding: const EdgeInsets.all(20), child: Text('HUNTED ${AppConfig.version}', raw: true, style: TextStyle(color: C.dim))),
    ]);
  }
}

class RadioPlacer extends StatelessWidget {
  const RadioPlacer({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Settings.instance,
      builder: (_, _) => Container(
          height: 200, decoration: BoxDecoration(color: C.panel, border: Border.all(color: C.edge)),
          child: LayoutBuilder(builder: (_, b) {
            const z = 56.0;
            final w = b.maxWidth - z, h = b.maxHeight - z, s = Settings.instance;
            return Stack(children: [
              Positioned(left: s.radioX * w, top: s.radioY * h, child: GestureDetector(
                  onPanUpdate: (d) => s.moveRadio(s.radioX + d.delta.dx / w, s.radioY + d.delta.dy / h),
                  child: Container(width: z, height: z, decoration: const BoxDecoration(shape: BoxShape.circle, color: C.red), child: Icon(Icons.mic, semanticLabel: tr('Radio button'))))),
            ]);
          })));
}
