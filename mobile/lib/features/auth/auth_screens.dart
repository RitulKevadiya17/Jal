import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/app_state.dart';
import '../../data/location.dart';
import '../../data/connection.dart';
import '../../data/models.dart';
import '../common/map_picker.dart';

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
  const _AuthError({required this.message, this.onOffline});
  final String message;
  final VoidCallback? onOffline;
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
          if (onOffline != null) const SizedBox(height: 12),
          if (onOffline != null)
          Material(
            color: const Color(0xFF2A2324),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30), side: const BorderSide(color: Color(0xFF3E3536))),
            child: InkWell(
              borderRadius: BorderRadius.circular(30),
              onTap: onOffline,
              child: const SizedBox(
                height: 50,
                child: Center(child: Text('Continue offline', style: TextStyle(color: _teal, fontWeight: FontWeight.w700, fontSize: 16))),
              ),
            ),
          ),
        ]),
      );
}

class _LegalLinks extends StatelessWidget {
  const _LegalLinks();
  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        TextButton(onPressed: () => context.push('/c/legal'), child: const Text('Terms', style: TextStyle(color: Color(0xFF7D8A96)))),
        const Text('·', style: TextStyle(color: Color(0xFF7D8A96))),
        TextButton(onPressed: () => context.push('/c/legal'), child: const Text('Privacy', style: TextStyle(color: Color(0xFF7D8A96)))),
      ]);
}

void _continueOffline(BuildContext context, WidgetRef ref) {
  final s = ref.read(appProvider);
  if (s.role == AppRole.partner) {
    context.go('/p/today');
  } else {
    ref.read(appProvider.notifier).loadReturningCustomer();
    context.go('/c/home');
  }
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
  AppRole _role = AppRole.customer;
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
    ref.read(appProvider.notifier).requestOtp(_role, '+91${_phone.text}');
    context.push('/otp');
  }

  Widget _roleToggle() => Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: const Color(0xFF151D25), borderRadius: BorderRadius.circular(40)),
        child: Row(children: [
          for (final (r, label) in const [(AppRole.customer, 'I need water'), (AppRole.partner, 'I deliver water')])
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
    final customer = _role == AppRole.customer;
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
                      onOffline: isOnline
                          ? null
                          : () {
                              ref.read(appProvider.notifier).login(_role, '+91${_phone.text}');
                              _continueOffline(context, ref);
                            }),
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
  static const _demoCode = '1234';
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
    if (isOnline) {
      setState(() => _busy = true);
      final (err, isNew) = await ref.read(appProvider.notifier).verifyOtp(_code);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _wrong = err != null;
        if (err != null) _error = err;
      });
      if (err != null) return;
      final s = ref.read(appProvider);
      final partnerSetup = ref.read(appProvider.notifier).needsPartnerSetup;
      context.go(s.role == AppRole.partner ? (partnerSetup ? '/p/setup' : '/p/today') : (isNew || s.address == null ? '/setup' : '/c/home'));
      return;
    }
    // Offline demo: only the demo code is accepted.
    if (_code != _demoCode) {
      setState(() => _wrong = true);
      return;
    }
    final s = ref.read(appProvider);
    if (s.role == AppRole.partner) {
      context.go('/p/today');
      return;
    }
    // Same customer coming back (demo: their saved copy lives with the partner request).
    final conn = ref.read(connectionProvider);
    if (conn.snapshot != null && conn.customerPhone == s.phone) {
      ref.read(appProvider.notifier).restore(conn.snapshot!);
      context.go('/c/home');
      return;
    }
    context.go('/setup');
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
    final s = ref.watch(appProvider);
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
            onTap: _wait > 0 ? null : () => setState(() => _wait = 30),
            child: Text(_wait > 0 ? 'Resend in 0:${_wait.toString().padLeft(2, '0')}' : 'Resend code',
                style: TextStyle(fontSize: 16, color: _wait > 0 ? const Color(0xFF9AA8B4) : _teal, fontWeight: _wait > 0 ? FontWeight.w400 : FontWeight.w700)),
          ),
          const Spacer(),
          GestureDetector(
            onTap: () => setState(() {
              _code = _demoCode;
              _wrong = false;
            }),
            child: const Text('Use demo code', style: TextStyle(fontSize: 16, color: _teal, fontWeight: FontWeight.w700)),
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
          _AuthError(message: _error, onOffline: isOnline ? null : () => _continueOffline(context, ref)),
        ],
        const Gap(18),
        _AuthButton(label: _busy ? 'Checking…' : 'Verify and continue', onTap: _code.length == _len && !_busy ? _verify : null),
        const Gap(4),
        const _LegalLinks(),
      ]),
    );
  }
}

// =====================================================================
// 03 Delivery address (first time only)
// =====================================================================
class AddressSetupScreen extends ConsumerStatefulWidget {
  const AddressSetupScreen({super.key});
  @override
  ConsumerState<AddressSetupScreen> createState() => _AddressSetupScreenState();
}

class _AddressSetupScreenState extends ConsumerState<AddressSetupScreen> {
  final _name = TextEditingController(text: isOnline ? '' : 'Aarav Patel');
  final _flat = TextEditingController(text: isOnline ? '' : 'Flat 4, Shree Complex');
  final _landmark = TextEditingController();
  final _area = TextEditingController();
  int _floor = 1;
  bool _located = false;
  bool _outside = false; // offline demo: pretend the pin is outside every partner's area
  bool _saving = false, _locating = false;
  Place? _place; // online: the real pin

  @override
  void dispose() {
    _name.dispose();
    _flat.dispose();
    _landmark.dispose();
    _area.dispose();
    super.dispose();
  }

  /// Option 1: GPS, then the map to fine-tune the pin.
  Future<void> _useGps() async {
    final ok = await confirmSheet(context,
        title: 'Use your location?',
        body: 'JalLink uses your location only to place the pin on your building, so delivery partners near you can find you.',
        confirm: 'Continue',
        cancel: 'Not now');
    if (!ok || !mounted) return;
    setState(() => _locating = true);
    final g = await currentLocation();
    if (!mounted) return;
    setState(() => _locating = false);
    if (g == null) return;
    await _openMap(Place(lat: g.$1, lng: g.$2, fromGps: true), search: false);
  }

  /// Option 2: search the address (or pick an area where partners deliver), then the map.
  Future<void> _manual() => _openMap(_place, search: true);

  Future<void> _openMap(Place? start, {required bool search}) async {
    final areas = await servedAreas();
    if (!mounted) return;
    final p = await pickOnMap(context, title: 'Set your delivery location', start: start, searchFirst: search, suggestions: areas);
    if (p == null || !mounted) return;
    setState(() {
      _place = p;
      _located = true;
      _area.text = p.areaLine.isNotEmpty ? p.areaLine : p.label;
      if (_flat.text.trim().isEmpty && p.street.isNotEmpty) _flat.text = p.street;
    });
  }

  bool get _ready => _located && _flat.text.trim().isNotEmpty && (!isOnline || (_name.text.trim().isNotEmpty && _area.text.trim().isNotEmpty));

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final rules = ref.watch(rulesProvider);
    final premium = rules.tierForFloor(_floor) == Tier.premium;
    return AppPage(
      title: 'Where should we deliver?',
      subtitle: 'Only asked once',
      showBack: context.canPop(),
      bottom: FilledButton(
        onPressed: _ready && !_saving
            ? () async {
                setState(() => _saving = true);
                final ok = await ref.read(appProvider.notifier).saveAddress(
                    Address(
                      label: 'Home',
                      line1: _flat.text,
                      area: isOnline ? _area.text.trim() : (_outside ? 'Sihor 364240' : 'Waghawadi Road, Bhavnagar 364002'),
                      city: isOnline ? _place?.city : null,
                      pincode: isOnline ? _place?.pincode : null,
                      floor: _floor,
                      landmark: _landmark.text.trim().isEmpty ? null : _landmark.text.trim(),
                      // Online: the real pin. Offline demo: Waghawadi Road (served) or Sihor (not served).
                      lat: isOnline ? _place!.lat : (_outside ? 21.7100 : 21.7598),
                      lng: isOnline ? _place!.lng : (_outside ? 71.9600 : 72.1495),
                    ),
                    name: _name.text.trim());
                if (!context.mounted) return;
                setState(() => _saving = false);
                if (!ok) return;
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/c/home');
                }
              }
            : null,
        child: Text(_saving ? 'Saving…' : 'Save and continue'),
      ),
      children: [
        const FieldLabel('Your name'),
        TextField(controller: _name, decoration: fieldDecoration(context), textCapitalization: TextCapitalization.words, onChanged: (_) => setState(() {})),
        const FieldLabel('Address'),
        if (isOnline) ...[
          if (_place != null)
            AppCard(
              child: Row(children: [
                IconChip(Icons.location_on_rounded, tone: Tone.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_place!.label, style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
                    if (_place!.full.isNotEmpty) Muted(_place!.full, size: 12.5),
                  ]),
                ),
                TextButton(onPressed: () => _openMap(_place, search: false), child: const Text('Change')),
              ]),
            )
          else
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                RowTile(
                  icon: Icons.my_location_rounded,
                  title: _locating ? 'Getting your location…' : 'Use my current location',
                  subtitle: 'Then check the pin on the map',
                  onTap: _locating ? null : _useGps,
                ),
                RowTile(icon: Icons.edit_location_alt_outlined, title: 'Enter address manually', subtitle: 'Search your society, street or area', onTap: _manual),
              ]),
            ),
          const Gap(10),
          TextField(controller: _area, decoration: fieldDecoration(context, hint: 'Area, city, pincode'), onChanged: (_) => setState(() {})),
        ] else ...[
        AppCard(
          padding: EdgeInsets.zero,
          onTap: () async {
            // Real app: show a one-line reason, then ask for location permission, then open the map pin.
            final ok = await confirmSheet(context,
                title: 'Use your location?',
                body: 'JalLink uses your location only to place the pin on your building, so delivery partners can find you.',
                confirm: 'Allow while using the app',
                cancel: 'Type the address instead');
            if (ok) setState(() => _located = true);
          },
          child: Column(children: [
            Container(
              height: 110,
              color: c.surface2,
              alignment: Alignment.center,
              child: Icon(Icons.location_on_rounded, size: 34, color: _located ? c.primary : c.muted),
            ),
            RowTile(
              icon: Icons.my_location_rounded,
              title: _located ? 'Pin placed' : 'Use my current location',
              subtitle: _located ? (_outside ? 'Sihor 364240' : 'Waghawadi Road, Bhavnagar 364002') : 'Tap to place the pin on your building',
              chevron: false,
            ),
          ]),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => setState(() {
              _outside = !_outside;
              _located = true;
            }),
            child: Text(_outside ? 'Demo: use Bhavnagar pin (served)' : 'Demo: try a pin outside the service area'),
          ),
        ),
        ],
        const Gap(10),
        TextField(controller: _flat, decoration: fieldDecoration(context, hint: 'House / flat / building'), onChanged: (_) => setState(() {})),
        const Gap(10),
        TextField(controller: _landmark, decoration: fieldDecoration(context, hint: 'Landmark (optional)')),
        const FieldLabel('Which floor?'),
        ChoiceChips(labels: const ['Ground', '1st', '2nd', '3rd', '4th+'], selected: {_floor > 4 ? 4 : _floor}, onTap: (i) => setState(() => _floor = i)),
        const Gap(14),
        AppCard(
          color: premium ? c.goldSoft : c.primarySoft,
          child: Row(children: [
            IconChip(Icons.water_drop_rounded, tone: premium ? Tone.gold : Tone.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(premium ? 'Premium rates apply' : 'Standard rates apply', style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
                Muted(premium ? 'From the ${rules.premiumFromFloor}nd floor up, carrying jars costs a little more.' : 'Ground and 1st floor. Premium rates start from the 2nd floor.'),
              ]),
            ),
          ]),
        ),
      ],
    );
  }
}
