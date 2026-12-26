import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/links.dart';
import '../../core/map.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/push.dart';
import '../../data/session.dart';
import '../customer/onboarding.dart';
import '../customer/shell.dart';
import '../partner/setup.dart';
import '../partner/shell.dart';
import '../../core/i18n.dart';

/// Decides where a signed-in person lands. Used at start, after login and after setup.
Future<Widget> landing() async {
  if (api.role == 'partner') {
    final p = await session.loadPartner();
    if (!p.b('setup')) return const SetupBusiness();
    if (p.s('role') == 'member') return const PartnerShell(member: true);
    if (p.l('areas').isEmpty || p.m('partner')!.strings('slots').isEmpty) return const SetupAreas();
    return const PartnerShell();
  }
  final me = await session.loadMe();
  if (me.m('address') == null || me.m('user')!.sOrNull('name') == null) return const SetHome();
  return const CustomerShell();
}

Future<void> enter() async {
  try {
    final page = await landing();
    registerPush().ignore();
    goRoot(page);
  } on ApiException catch (e) {
    goRoot(StartError(message: e.message));
  }
}

// ============================================================ splash

class Splash extends StatefulWidget {
  const Splash({super.key});
  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> {
  @override
  void initState() {
    super.initState();
    api.onSignedOut = () => goRoot(const Login());
    _go();
  }

  Future<void> _go() async {
    final started = DateTime.now();
    final tiles = loadMapTiles();
    final signedIn = await api.load();
    await tiles;
    final wait = const Duration(milliseconds: 900) - DateTime.now().difference(started);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    if (!signedIn) return goRoot(const Login());
    await enter();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: C.ink,
          body: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Jar(fill: 0.62, width: 132, label: 'JalLink'),
              const SizedBox(height: 18),
              Tr('JalLink', style: Tx.d(40, color: Colors.white)),
              const SizedBox(height: 6),
              const Tr('Water jars, every morning', style: TextStyle(fontSize: 16, color: C.inkSoft)),
            ]),
          ),
        ),
      );
}

/// Shown when the first load fails (no internet, server down).
class StartError extends StatelessWidget {
  const StartError({super.key, required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ErrorView(message: message, onRetry: enter),
        ),
      );
}

// ============================================================ login

class Login extends StatefulWidget {
  const Login({super.key, this.partner = false});
  final bool partner;
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  late bool partner = widget.partner;
  final phone = TextEditingController();
  String? error;

  Future<void> _send() async {
    final p = phone.text.trim();
    if (!validPhone(p)) {
      setState(() => error = 'Enter your 10-digit mobile number.');
      return;
    }
    setState(() => error = null);
    try {
      final r = await api.post('/auth/otp', {'phone': p});
      if (!mounted) return;
      push(context, Otp(phone: p, partner: partner, test: r.b('test')));
    } on ApiException catch (e) {
      setState(() => error = e.message);
    }
  }

  Widget _choice(String title, String sub, bool value) => Expanded(
        child: Semantics(
          selected: partner == value,
          button: true,
          child: Material(
            color: C.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: partner == value ? C.ink : C.line, width: partner == value ? 2 : 1.5)),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => setState(() => partner = value),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Tr(title, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Tr(sub, style: Tx.small),
                ]),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(24, 36, 24, 12), children: [
                Row(children: [const MiniJar(size: 34), const SizedBox(width: 10), Tr('JalLink', style: Tx.d(24)), const Spacer(), const LangSwitch()]),
                const SizedBox(height: 30),
                Tr('20 litre jars at your door, without the phone calls.', style: Tx.d(32)),
                const SizedBox(height: 22),
                Row(children: [_choice('I need water', 'For my home', false), const SizedBox(width: 10), _choice('I deliver water', 'Partner or team', true)]),
                const SizedBox(height: 20),
                PhoneField(controller: phone, error: error, onChanged: (_) => error == null ? null : setState(() => error = null)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(children: [
                Btn('Send code', onTap: _send),
                const SizedBox(height: 8),
                Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  const Tr('By continuing you agree to the ', style: Tx.small),
                  GestureDetector(onTap: () => openWeb('$siteUrl/terms'), child: const Tr('Terms', style: TextStyle(fontSize: 13.5, color: C.teal, fontWeight: FontWeight.w600))),
                  const Tr(' and ', style: Tx.small),
                  GestureDetector(onTap: () => openWeb('$siteUrl/privacy'), child: const Tr('Privacy policy', style: TextStyle(fontSize: 13.5, color: C.teal, fontWeight: FontWeight.w600))),
                  const Tr(' of JalLink.', style: Tx.small),
                ]),
              ]),
            ),
          ]),
        ),
      );
}

// ============================================================ code

class Otp extends StatefulWidget {
  const Otp({super.key, required this.phone, required this.partner, this.test = false});
  final String phone;
  final bool partner, test;
  @override
  State<Otp> createState() => _OtpState();
}

class _OtpState extends State<Otp> {
  final code = TextEditingController();
  String? error;
  int wait = 30;
  Timer? timer;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _tick();
  }

  void _tick() {
    timer?.cancel();
    wait = 30;
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => wait = wait > 0 ? wait - 1 : 0);
      if (wait == 0) t.cancel();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _verify() async {
    if (code.text.length < 4 || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await api.post('/auth/verify', {'phone': widget.phone, 'code': code.text, 'role': widget.partner ? 'partner' : 'customer'});
      await api.save(r.s('token'), r.s('role'));
      await enter();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        error = e.message;
        busy = false;
      });
      code.clear();
    }
  }

  Future<void> _resend() async {
    final r = await run(() => api.post('/auth/otp', {'phone': widget.phone}), done: 'New code sent.');
    if (r != null) setState(_tick);
  }

  @override
  Widget build(BuildContext context) {
    final digits = code.text.split('');
    return Screen(
      title: 'Enter the code',
      sub: 'Sent by SMS to +91 ${showPhone(widget.phone)}',
      children: [
        // One hidden field drives the four boxes, so paste and SMS autofill work.
        Stack(children: [
          Row(children: [
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  height: 66,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: C.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: error != null ? C.red : (i == digits.length ? C.teal : C.line), width: i == digits.length ? 2 : 1.5),
                  ),
                  child: Tr(i < digits.length ? digits[i] : '', style: Tx.d(28)),
                ),
              ),
            ],
          ]),
          Positioned.fill(
            child: Opacity(
              opacity: 0.01,
              child: TextField(
                controller: code,
                autofocus: true,
                keyboardType: TextInputType.number,
                maxLength: 4,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                showCursor: false,
                decoration: const InputDecoration(counterText: '', border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, filled: false),
                onChanged: (v) {
                  setState(() => error = null);
                  if (v.length == 4) _verify();
                },
              ),
            ),
          ),
        ]),
        if (error != null) Tr(error!, style: const TextStyle(color: C.redText, fontSize: 14.5)),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          wait > 0 ? Tr('Send again in 0:${wait.toString().padLeft(2, '0')}', style: Tx.bodyMuted) : LinkBtn('Send the code again', onTap: _resend),
          if (widget.test)
            LinkBtn('Fill test code', onTap: () {
              code.text = '1234';
              setState(() {});
              _verify();
            }),
        ]),
        if (widget.test) const Note('Test mode: SMS is not connected yet, so the code is 1234.', tone: Tone.marigold),
      ],
      bottom: Btn(busy ? 'Checking…' : 'Verify', onTap: code.text.length == 4 && !busy ? _verify : null),
    );
  }
}
