import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/map.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/store.dart';
import 'zone_editor.dart';

/// New supplier: business details, delivery zones on the map with prices, jar deposit, times, bank.
class PartnerSetupScreen extends ConsumerStatefulWidget {
  const PartnerSetupScreen({super.key});
  @override
  ConsumerState<PartnerSetupScreen> createState() => _PartnerSetupScreenState();
}

class _PartnerSetupScreenState extends ConsumerState<PartnerSetupScreen> {
  final _name = TextEditingController();
  final _business = TextEditingController();
  final _water = TextEditingController();
  final _deposit = TextEditingController(text: '150');
  final _vehicleNo = TextEditingController();
  final _holder = TextEditingController();
  final _bank = TextEditingController();
  final _last4 = TextEditingController();
  final _ifsc = TextEditingController();
  final _zones = <ZoneDraft>[];
  final _slots = <String>{'07:00-09:00'};
  List<String> _slotOptions = const ['07:00-09:00', '09:00-11:00', '17:00-19:00'];
  int _sugN = 20, _sugP = 23, _commission = 3;
  final _preview = PinMapController();
  String? _error;

  @override
  void initState() {
    super.initState();
    Api.instance.get('/partner/setup').then((j) {
      if (!mounted || j is! Map) return;
      final m = j.cast<String, dynamic>();
      setState(() {
        if (_name.text.isEmpty) _name.text = m.s('name');
        final sg = m.m('suggested') ?? const {};
        _sugN = sg.i('priceNormal', 20);
        _sugP = sg.i('pricePremium', 23);
        _deposit.text = '${sg.i('jarDeposit', 150)}';
        _commission = m.i('commissionPct', 3);
        if (m.strings('slots').isNotEmpty) _slotOptions = m.strings('slots');
      });
    }).catchError((Object e) {
      if (e is ApiException) showAppMessage(e.message);
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _business, _water, _deposit, _vehicleNo, _holder, _bank, _last4, _ifsc]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _addZone([int? index]) async {
    final z = await editZone(context,
        zone: index == null ? null : _zones[index], others: [for (var i = 0; i < _zones.length; i++) if (i != index) _zones[i]], suggestNormal: _sugN, suggestPremium: _sugP);
    if (z == null) return;
    setState(() {
      if (index == null) {
        _zones.add(z);
      } else {
        _zones[index] = z;
      }
    });
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (_name.text.trim().length < 2) return setState(() => _error = 'Enter your name');
    if (_zones.isEmpty) return setState(() => _error = 'Add at least one delivery zone on the map');
    final err = await ref.read(sessionProvider.notifier).registerPartner({
      'name': _name.text.trim(),
      'businessName': _business.text.trim(),
      'waterSource': _water.text.trim(),
      'jarDeposit': int.tryParse(_deposit.text.trim()) ?? 0,
      'areas': [for (final z in _zones) z.toJson()],
      'slots': _slots.toList()..sort(),
      if (_vehicleNo.text.trim().isNotEmpty) 'vehicleNo': _vehicleNo.text.trim(),
      if (_last4.text.trim().length == 4)
        'bank': {'holder': _holder.text.trim().isEmpty ? _name.text.trim() : _holder.text.trim(), 'name': _bank.text.trim(), 'accountLast4': _last4.text.trim(), 'ifsc': _ifsc.text.trim()},
    });
    if (!mounted) return;
    if (err != null) return setState(() => _error = err);
    context.go('/p/today');
  }

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(sessionProvider).busy;
    return AppPage(
      title: 'Set up your water business',
      showBack: false,
      trailing: TextButton(
        onPressed: () async {
          await ref.read(sessionProvider.notifier).logout();
          if (context.mounted) context.go('/login');
        },
        child: const Text('Log out', style: TextStyle(color: Colors.white)),
      ),
      bottom: FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)), onPressed: busy ? null : _submit, child: Text(busy ? 'Saving…' : 'Start delivering')),
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const FieldLabel('Your name', required: true),
            TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(context)),
            const FieldLabel('Business name'),
            TextField(controller: _business, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(context, hint: 'e.g. Shree Water Supply')),
            const FieldLabel('Water source'),
            TextField(controller: _water, decoration: fieldDecoration(context, hint: 'e.g. Own RO plant, BIS licence no.')),

            const SectionTitle('Where you deliver'),
            const Muted('Draw circles on the map and set your price per 20 L jar for each. You can add zones and change prices later.'),
            const Gap(8),
            if (_zones.isNotEmpty)
              PinMap(
                key: ValueKey(_zones.length),
                controller: _preview,
                initial: LatLng(_zones.first.lat, _zones.first.lng),
                zones: [for (final z in _zones) ZoneCircle(LatLng(z.lat, z.lng), z.radiusKm * 1000, label: z.name)],
                showPin: false,
                height: 200,
              ),
            for (var i = 0; i < _zones.length; i++)
              AppCard(
                margin: const EdgeInsets.only(top: 8),
                onTap: () => _addZone(i),
                child: Row(children: [
                  const IconChip(Icons.radio_button_checked_rounded, tone: Tone.sky),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_zones[i].name, style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
                      Muted('${_zones[i].radiusKm.toStringAsFixed(1)} km · ₹${_zones[i].priceNormal} normal · ₹${_zones[i].pricePremium} upper floor', size: 12.5),
                    ]),
                  ),
                  IconButton(tooltip: 'Remove', onPressed: () => setState(() => _zones.removeAt(i)), icon: Icon(Icons.close_rounded, color: c.muted)),
                ]),
              ),
            const Gap(8),
            OutlinedButton.icon(onPressed: () => _addZone(), icon: const Icon(Icons.add_location_alt_rounded), label: Text(_zones.isEmpty ? 'Add your first zone' : 'Add another zone')),

            const SectionTitle('Jars and times'),
            const FieldLabel('Refundable deposit per jar (₹)'),
            TextField(controller: _deposit, keyboardType: TextInputType.number, decoration: fieldDecoration(context, hint: '0 for no deposit')),
            const FieldLabel('Delivery times'),
            Wrap(spacing: 8, children: [
              for (final s in _slotOptions)
                FilterChip(
                  label: Text(s.replaceAll('-', ' – ')),
                  selected: _slots.contains(s),
                  onSelected: (v) => setState(() => v ? _slots.add(s) : (_slots.length > 1 ? _slots.remove(s) : null)),
                ),
            ]),
            const FieldLabel('Vehicle number (optional)'),
            TextField(controller: _vehicleNo, textCapitalization: TextCapitalization.characters, decoration: fieldDecoration(context, hint: 'GJ04 AB 1234')),

            const SectionTitle('Bank for payouts'),
            const Muted('Test app: only the last 4 digits are saved. Real bank checks come with the payment partner.', size: 12.5),
            const FieldLabel('Account holder'),
            TextField(controller: _holder, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(context)),
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const FieldLabel('Bank'),
                  TextField(controller: _bank, decoration: fieldDecoration(context, hint: 'e.g. SBI')),
                ]),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const FieldLabel('A/c last 4 digits'),
                  TextField(controller: _last4, keyboardType: TextInputType.number, maxLength: 4, decoration: fieldDecoration(context).copyWith(counterText: '')),
                ]),
              ),
            ]),
            const FieldLabel('IFSC'),
            TextField(controller: _ifsc, textCapitalization: TextCapitalization.characters, decoration: fieldDecoration(context)),
            Hint('JalLink keeps $_commission% of each plan; you get the rest after each delivery is confirmed.'),
            if (_error != null) InfoBox(_error!, tone: Tone.danger, icon: Icons.error_outline_rounded),
          ]);
        }),
      ],
    );
  }
}
