import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/brand.dart';
import 'core/config.dart';
import 'core/lang.dart';
import 'core/settings.dart';
import 'core/theme.dart';
import 'screens/auth.dart';
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await Settings.instance.load();
  await AppConfig.load();
  runApp(const HuntedApp());
}

class HuntedApp extends StatelessWidget {
  const HuntedApp({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Settings.instance,
      builder: (_, _) => MaterialApp(
            title: 'HUNTED', debugShowCheckedModeBanner: false, theme: huntedTheme(),
            // The player's own text size setting multiplies the phone's.
            builder: (c, child) => Lang(code: languageCode, child: MediaQuery(
                data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear((MediaQuery.textScalerOf(c).scale(1) * Settings.instance.textScale).clamp(.8, 1.7))), child: child!)),
            home: const Gate(),
          ));
}

/// Launch, then server setup (only if the build has no server), then sign in, then the app.
class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  bool started = false;
  String? error;
  Session? session;
  StreamSubscription<AuthState>? _sub;

  @override
  void initState() {
    super.initState();
    if (AppConfig.ready) _boot();
  }

  Future<void> _boot() async {
    setState(() => error = null);
    try {
      await Supabase.initialize(url: AppConfig.url, publishableKey: AppConfig.key);
      session = Supabase.instance.client.auth.currentSession;
      _sub = Supabase.instance.client.auth.onAuthStateChange.listen((s) {
        if (mounted) setState(() => session = s.session);
      }, onError: (Object _) {});
      if (mounted) setState(() => started = true);
    } catch (e) {
      if (mounted) setState(() => error = 'Could not start: $e');
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!AppConfig.ready) return ServerSetup(onDone: _boot);
    if (error != null) return Scaffold(body: Problem(error!, _boot));
    if (!started) return const Scaffold(body: Center(child: Logo()));
    return session == null ? const AuthScreen() : Shell(key: ValueKey(session!.user.id));
  }
}
