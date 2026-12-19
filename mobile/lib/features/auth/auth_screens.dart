import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/remote.dart';
import '../../data/store.dart';

const _teal = Color(0xFF3FD8D2);
const _authGradient = LinearGradient(colors: [Color(0xFF52E5DC), Color(0xFF1592C4)]);
const _authBg = Color(0xFF03070D);

class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 24});
  final double size;
  @override
  Widget build(BuildContext context) => Text.rich(TextSpan(children: [
        TextSpan(text: 'Jal', style: sora(size, color: const Color(0xFFB9CDD6), weight: FontWeight.w800)),
        TextSpan(text: 'Link', style: sora(size, color: _teal, weight: FontWeight.w800)),
      ]));
}

/// Near-black background with soft teal / blue glows (sign-in screens).
class _AuthBackground extends StatelessWidget {
  const _AuthBackground({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: _authBg,
        body: Stack(children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(center: const Alignment(0.75, -0.85), radius: 0.9, colors: [const Color(0xFF0E4A4A).withValues(alpha: 0.7), _authBg.withValues(alpha: 0)]),
              ),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(center: const Alignment(-1.1, 0.3), radius: 0.8, colors: [const Color(0xFF0B2E5A).withValues(alpha: 0.55), _authBg.withValues(alpha: 0)]),
              ),
            ),
          ),
          SafeArea(child: Theme(data: AppTheme.dark, child: child)),
        ]),
      );
}

/// Teal → blue pill button ("Send the code →").
class _AuthButton extends StatelessWidget {
  const _AuthButton({required this.label, this.onTap, this.arrow = false});
  final String label;
  final VoidCallback? onTap;
  final bool arrow;
  @override
  Widget build(BuildContext context) => GradButton(
        label: label,
        onTap: onTap,
        height: 62,
        gradient: _authGradient,
        textColor: const Color(0xFF07263A),
        trailingIcon: arrow ? Icons.arrow_forward_rounded : null,
      );
}

/// Red-bordered message panel with "Continue offline".
class _AuthError extends StatelessWidget {
  const _AuthError({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF7A3A33)),
          gradient: const LinearGradient(colors: [Color(0xFF241514), Color(0xFF0E0F12)]),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.cloud_off_rounded, color: Color(0xFFF08A6C), size: 22),
            const SizedBox(width: 12),
            Expanded(child: Text(message, style: const TextStyle(color: Color(0xFFF3E3DC), fontSize: 15.5, height: 1.4))),
          ]),
        ]),
      );
}

class _LegalLinks extends StatelessWidget {
  const _LegalLinks();
  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        TextButton(onPressed: () => openUrl(webPage('/terms')), child: const Text('Terms', style: TextStyle(color: Color(0xFF7D8A96)))),
        const Text('·', style: TextStyle(color: Color(0xFF7D8A96))),
        TextButton(onPressed: () => openUrl(webPage('/privacy')), child: const Text('Privacy', style: TextStyle(color: Color(0xFF7D8A96)))),
      ]);
}


// =====================================================================
// 01 Login
// =====================================================================
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _phone = TextEditingController();
  String _role = 'customer';
  DateTime? _lastSent;
  bool _tooSoon = false;

  bool get _valid => RegExp(r'^[6-9][0-9]{9}$').hasMatch(_phone.text);

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  void _send() {
    final now = DateTime.now();
    if (_lastSent != null && now.difference(_lastSent!) < const Duration(seconds: 30)) {
      setState(() => _tooSoon = true);
      return;
    }
    _lastSent = now;
    setState(() => _tooSoon = false);
    ref.read(sessionProvider.notifier).requestOtp(_role, '+91${_phone.text}');
    context.push('/otp');
  }

  Widget _roleToggle() => Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: const Color(0xFF151D25), borderRadius: BorderRadius.circular(40)),
        child: Row(children: [
          for (final (r, label) in const [('customer', 'I need water'), ('partner', 'I deliver water')])
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _role = r),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: _role == r ? Colors.white : Colors.transparent, borderRadius: BorderRadius.circular(32)),
                  child: Text(label,
                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: _role == r ? const Color(0xFF0B1620) : const Color(0xFF8C9AA6))),
                ),
              ),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final customer = _role == 'customer';
    return _AuthBackground(
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 8),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight - 34),
            child: IntrinsicHeight(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Align(alignment: Alignment.centerLeft, child: Logo(size: 34)),
                const Gap(40),
                _roleToggle(),
                const Gap(40),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text(
                    customer ? 'Water that just\nturns up.' : 'Your route,\nyour customers.',
                    key: ValueKey(customer),
                    style: sora(36, color: const Color(0xFFB9CDD6), height: 1.15, weight: FontWeight.w800).copyWith(letterSpacing: -0.8),
                  ),
                ),
                const Gap(34),
                const Text('MOBILE NUMBER', style: TextStyle(fontSize: 13, letterSpacing: 2.2, fontWeight: FontWeight.w600, color: Color(0xFF8A98A4))),
                const Gap(12),
                Container(
                  height: 70,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0C141C),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF1E6B6A), width: 2),
                  ),
                  child: Row(children: [
                    const Text('🇮🇳', style: TextStyle(fontSize: 22)),
                    const SizedBox(width: 12),
                    const Text('+91', style: TextStyle(fontSize: 19, color: Color(0xFFC9D4DC), fontWeight: FontWeight.w500)),
                    Container(width: 1.5, height: 34, color: const Color(0xFF2F3D48), margin: const EdgeInsets.symmetric(horizontal: 16)),
                    Expanded(
                      child: TextField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        autofillHints: const [AutofillHints.telephoneNumberNational],
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, letterSpacing: 1.2, color: Colors.white),
                        cursorColor: _teal,
                        onChanged: (_) => setState(() => _tooSoon = false),
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          hintText: '10-digit number',
                          hintStyle: TextStyle(color: Color(0xFF4F5D69), fontSize: 20, letterSpacing: 0),
                        ),
                      ),
                    ),
                  ]),
                ),
                if (_tooSoon) ...[
                  const Gap(22),
                  _AuthError(
                      message: 'Please wait a few seconds before asking for a new code.',
                      ),
                ],
                const Spacer(),
                const Gap(30),
                _AuthButton(label: 'Send the code', arrow: true, onTap: _valid ? _send : null),
                const Gap(6),
                const _LegalLinks(),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// 02 Verify code (4 digits, on-screen keypad)
// =====================================================================
class OtpScreen extends ConsumerStatefulWidget {
  const OtpScreen({super.key});
  @override
  ConsumerState<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends ConsumerState<OtpScreen> {
  static const _len = 4;
  /// Test build: the OTP is always 1234 (no SMS yet). A store build passes
  /// --dart-define=SHOW_TEST_CODE=false so the shortcut is not shown.
  static const _demoCode = '1234';
  static const _showTestCode = bool.fromEnvironment('SHOW_TEST_CODE', defaultValue: true);
  String _code = '';
  bool _wrong = false;
  Timer? _timer;
  int _wait = 30;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_wait == 0) return;
      setState(() => _wait--);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _key(String k) {
    HapticFeedback.selectionClick();
    setState(() {
      _wrong = false;
      if (k == '<') {
        if (_code.isNotEmpty) _code = _code.substring(0, _code.length - 1);
      } else if (_code.length < _len) {
        _code += k;
      }
    });
  }

  bool _busy = false;
  String _error = 'That code is not right. Check and try again.';

  Future<void> _verify() async {
    setState(() => _busy = true);
    final (err, next) = await ref.read(sessionProvider.notifier).verifyOtp(_code);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _wrong = err != null;
      if (err != null) _error = err;
    });
    if (err != null) return;
    context.go(next);
  }


  Widget _keyButton(String k) => Material(
        color: const Color(0xFF0E151C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: Color(0xFF1D2731))),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => _key(k),
          child: SizedBox(
            height: 64,
            child: Center(
              child: k == '<'
                  ? const Icon(Icons.backspace_outlined, color: Colors.white, size: 24)
                  : Text(k, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600, color: Color(0xFFC9D4DC))),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final phone = s.phone.startsWith('+91') ? '+91 ${s.phone.substring(3)}' : s.phone;
    return _AuthBackground(
      child: ListView(padding: const EdgeInsets.fromLTRB(22, 22, 22, 8), children: [
        Row(children: [
          Material(
            color: const Color(0xFF141C24),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () {
                if (context.canPop()) context.pop();
              },
              child: const SizedBox(width: 50, height: 50, child: Icon(Icons.arrow_back_rounded, color: Colors.white)),
            ),
          ),
          const SizedBox(width: 18),
          const Logo(size: 34),
        ]),
        const Gap(36),
        Text('Verify your number', style: sora(30, color: Colors.white, weight: FontWeight.w800).copyWith(letterSpacing: -0.6)),
        const Gap(10),
        Text('Code sent to $phone', style: const TextStyle(fontSize: 16.5, color: Color(0xFF9AA8B4))),
        const Gap(28),
        Row(children: [
          for (var i = 0; i < _len; i++) ...[
            if (i > 0) const SizedBox(width: 18),
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: 84,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFF0E151C),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: _wrong ? const Color(0xFF7A3A33) : (i == _code.length ? _teal : const Color(0xFF26313B)),
                    width: i == _code.length && !_wrong ? 2 : 1.5,
                  ),
                ),
                child: Text(i < _code.length ? _code[i] : '', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: Color(0xFFC9D4DC))),
              ),
            ),
          ],
        ]),
        const Gap(18),
        Row(children: [
          GestureDetector(
            onTap: _wait > 0
                ? null
                : () {
                    final st = ref.read(sessionProvider);
                    ref.read(sessionProvider.notifier).requestOtp(st.role, st.phone);
                    setState(() => _wait = 30);
                  },
            child: Text(_wait > 0 ? 'Resend in 0:${_wait.toString().padLeft(2, '0')}' : 'Resend code',
                style: TextStyle(fontSize: 16, color: _wait > 0 ? const Color(0xFF9AA8B4) : _teal, fontWeight: _wait > 0 ? FontWeight.w400 : FontWeight.w700)),
          ),
          const Spacer(),
          if (_showTestCode)
            GestureDetector(
              onTap: () => setState(() {
                _code = _demoCode;
                _wrong = false;
              }),
              child: const Text('Fill test code 1234', style: TextStyle(fontSize: 16, color: _teal, fontWeight: FontWeight.w700)),
            ),
        ]),
        const Gap(26),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
          ['', '0', '<'],
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 18),
                Expanded(child: row[i].isEmpty ? const SizedBox(height: 64) : _keyButton(row[i])),
              ],
            ]),
          ),
        if (_wrong) ...[
          const Gap(6),
          _AuthError(message: _error),
        ],
        const Gap(18),
        _AuthButton(label: _busy ? 'Checking…' : 'Verify and continue', onTap: _code.length == _len && !_busy ? _verify : null),
        const Gap(4),
        const _LegalLinks(),
      ]),
    );
  }
}
