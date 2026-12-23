import 'package:material_ui/material_ui.dart' hide Text;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/lang.dart';
import '../core/brand.dart';
import '../core/config.dart';
import '../core/theme.dart';
import '../services/api.dart';

/// Shown only when the app was built without a server address.
class ServerSetup extends StatefulWidget {
  const ServerSetup({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  State<ServerSetup> createState() => _ServerSetupState();
}

class _ServerSetupState extends State<ServerSetup> {
  final url = TextEditingController(), key = TextEditingController();
  String? error;
  @override
  Widget build(BuildContext context) => Scaffold(
          body: SafeArea(
              child: ListView(padding: const EdgeInsets.all(24), children: [
        const SizedBox(height: 24),
        const Center(child: Logo(width: 220)),
        const SizedBox(height: 32),
        const Text('Connect to your server', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text('This build has no server address yet. In Supabase, open Project Settings, then API, and copy the project URL and the publishable (anon) key. Everyone who plays together must use the same two values.', style: TextStyle(color: C.dim)),
        const SizedBox(height: 20),
        TextField(controller: url, keyboardType: TextInputType.url, autocorrect: false, decoration: InputDecoration(labelText: tr('Project URL'))),
        const SizedBox(height: 12),
        TextField(controller: key, autocorrect: false, decoration: InputDecoration(labelText: tr('Publishable key'))),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Color(0xFFFF6B7A)))),
        const SizedBox(height: 20),
        FilledButton(
            onPressed: () async {
              final u = url.text.trim().replaceAll(RegExp(r'/+$'), ''), k = key.text.trim();
              final p = AppConfig.problem(u, k);
              if (p != null) return setState(() => error = p);
              await AppConfig.save(u, k);
              widget.onDone();
            },
            child: const Text('CONNECT')),
      ])));
}

enum _Mode { login, register, forgot, reset, confirm }

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  var mode = _Mode.login;
  final email = TextEditingController(), pass = TextEditingController(), name = TextEditingController(), code = TextEditingController();
  String? error, info;
  bool busy = false;
  GoTrueClient get auth => Api.db.auth;

  Future<void> _go() async {
    setState(() {
      busy = true;
      error = info = null;
    });
    try {
      final e = email.text.trim();
      switch (mode) {
        case _Mode.login:
          await auth.signInWithPassword(email: e, password: pass.text);
        case _Mode.register:
          if (!RegExp(r'^[A-Za-z0-9_]{3,16}$').hasMatch(name.text)) throw GameError('BAD_USERNAME');
          if (pass.text.length < 8) throw const AuthException('Use a password of at least 8 characters.');
          if (await Api.call('username_available', {'name': name.text}) != true) throw GameError('USERNAME_TAKEN');
          final r = await auth.signUp(email: e, password: pass.text, data: {'username': name.text});
          if (r.session == null) {
            mode = _Mode.confirm;
            info = 'Enter the code we sent to $e.';
          }
        case _Mode.confirm:
          await auth.verifyOTP(type: OtpType.signup, email: e, token: code.text.trim());
        case _Mode.forgot:
          await auth.resetPasswordForEmail(e);
          mode = _Mode.reset;
          pass.clear();
          info = 'If that account exists, a code is on its way to $e.';
        case _Mode.reset:
          if (pass.text.length < 8) throw const AuthException('Use a password of at least 8 characters.');
          await auth.verifyOTP(type: OtpType.recovery, email: e, token: code.text.trim());
          await auth.updateUser(UserAttributes(password: pass.text));
      }
    } on AuthException catch (e) {
      error = e.message;
    } on GameError catch (e) {
      error = '$e';
    } catch (_) {
      error = '${GameError('OFFLINE')}';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final (title, button) = switch (mode) {
      _Mode.login => ('Sign in', 'SIGN IN'),
      _Mode.register => ('Create your account', 'CREATE ACCOUNT'),
      _Mode.confirm => ('Confirm your email', 'CONFIRM'),
      _Mode.forgot => ('Reset your password', 'SEND CODE'),
      _Mode.reset => ('Choose a new password', 'SAVE PASSWORD'),
    };
    void to(_Mode m) => setState(() {
          mode = m;
          error = info = null;
        });
    return Scaffold(
        body: SafeArea(
            child: AutofillGroup(
                child: ListView(padding: const EdgeInsets.all(24), children: [
      const SizedBox(height: 24),
      const Center(child: Logo(width: 250)),
      const SizedBox(height: 36),
      Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
      if (info != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(info!, style: TextStyle(color: C.dim))),
      const SizedBox(height: 16),
      if (mode == _Mode.register) ...[
        TextField(controller: name, maxLength: 16, autofillHints: const [AutofillHints.newUsername], decoration: InputDecoration(labelText: tr('Username'))),
        const SizedBox(height: 4),
      ],
      if (mode != _Mode.confirm && mode != _Mode.reset) TextField(controller: email, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], decoration: InputDecoration(labelText: tr('Email'))),
      if (mode == _Mode.confirm || mode == _Mode.reset) TextField(controller: code, keyboardType: TextInputType.number, autofillHints: const [AutofillHints.oneTimeCode], decoration: InputDecoration(labelText: tr('Code from the email'))),
      if (mode != _Mode.forgot && mode != _Mode.confirm) ...[
        const SizedBox(height: 12),
        TextField(controller: pass, obscureText: true, autofillHints: [mode == _Mode.login ? AutofillHints.password : AutofillHints.newPassword], decoration: InputDecoration(labelText: tr(mode == _Mode.reset ? 'New password' : 'Password'))),
      ],
      if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Color(0xFFFF6B7A)))),
      const SizedBox(height: 20),
      FilledButton(onPressed: busy ? null : _go, child: Text(busy ? 'PLEASE WAIT' : button)),
      const SizedBox(height: 8),
      if (mode == _Mode.login) ...[
        OutlinedButton(onPressed: () => to(_Mode.register), child: const Text('CREATE ACCOUNT')),
        TextButton(onPressed: () => to(_Mode.forgot), child: const Text('Forgot password')),
      ] else
        TextButton(onPressed: () => to(_Mode.login), child: const Text('Back to sign in')),
    ]))));
  }
}
