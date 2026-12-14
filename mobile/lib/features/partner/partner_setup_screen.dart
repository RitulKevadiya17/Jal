import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_state.dart';
import '../../data/location.dart';

/// First login of a new delivery-partner number: set up the business.
/// Creates the fleet owner, the delivery area (circle around a point), prices, time slots and Route 1.
class PartnerSetupScreen extends ConsumerStatefulWidget {
  const PartnerSetupScreen({super.key});
  @override
  ConsumerState<PartnerSetupScreen> createState() => _PartnerSetupScreenState();
}

class _PartnerSetupScreenState extends ConsumerState<PartnerSetupScreen> {
  final _name = TextEditingController();
  final _business = TextEditingController();
  final _areaName = TextEditingController();
  final _water = TextEditingController();
  final _vehicleModel = TextEditingController();
  final _vehicleNo = TextEditingController();
  final _bankHolder = TextEditingController();
  final _bankName = TextEditingController();
  final _bankLast4 = TextEditingController();
  final _ifsc = TextEditingController();

  /// Price fields per tier and bottle count (rupees).
  final Map<String, Map<int, TextEditingController>> _prices = {'standard': {}, 'premium': {}};
  List<(int, int)> _plans = []; // (bottles, validity days)
  List<String> _slotOptions = ['07:00-09:00', '09:00-11:00', '17:00-19:00'];
  final Set<int> _slots = {0};
  List<double> _radiusOptions = [2, 3, 5, 8];
  int _radius = 1;

  PickedPlace? _place;
  bool _loading = true, _locating = false, _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final f = await ref.read(appProvider.notifier).partnerSetupForm();
    if (!mounted) return;
    if (f != null) {
      _name.text = '${f['name'] ?? ''}';
      _plans = [for (final p in (f['plans'] as List)) (p['jars'] as int, p['validityDays'] as int)];
      for (final p in (f['plans'] as List)) {
        final sug = p['suggested'] as Map<String, dynamic>;
        for (final t in ['standard', 'premium']) {
          _prices[t]![p['jars'] as int] = TextEditingController(text: '${sug[t]}');
        }
      }
      _slotOptions = [for (final s in (f['slots'] as List)) '$s'];
      _radiusOptions = [for (final r in (f['radiusKm'] as List)) (r as num).toDouble()];
    }
    setState(() => _loading = false);
  }

  @override
  void dispose() {
    for (final c in [_name, _business, _areaName, _water, _vehicleModel, _vehicleNo, _bankHolder, _bankName, _bankLast4, _ifsc]) {
      c.dispose();
    }
    for (final m in _prices.values) {
      for (final c in m.values) {
        c.dispose();
      }
    }
    super.dispose();
  }

  String _slotLabel(String s) {
    String h(String t) {
      final hh = int.parse(t.split(':')[0]);
      return '${hh % 12 == 0 ? 12 : hh % 12}${hh < 12 ? ' AM' : ' PM'}';
    }

    final p = s.split('-');
    return '${h(p[0])} – ${h(p[1])}';
  }

  Future<void> _useGps() async {
    setState(() => _locating = true);
    final p = await currentLocation();
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (p != null) _place = p;
    });
  }

  Future<void> _chooseArea() async {
    final p = await pickKnownArea(context);
    if (p == null || !mounted) return;
    setState(() {
      _place = p;
      if (_areaName.text.trim().isEmpty) _areaName.text = p.label.split(',').first;
    });
  }

  bool get _valid => _name.text.trim().length >= 2 && _place != null && _slots.isNotEmpty;

  Future<void> _submit() async {
    setState(() => _saving = true);
    final p = _place!;
    final ok = await ref.read(appProvider.notifier).registerPartner({
      'name': _name.text.trim(),
      'businessName': _business.text.trim().isEmpty ? _name.text.trim() : _business.text.trim(),
      'areaName': _areaName.text.trim().isEmpty ? 'My area' : _areaName.text.trim(),
      'lat': p.lat,
      'lng': p.lng,
      'radiusKm': _radiusOptions[_radius],
      'slots': [for (final i in _slots.toList()..sort()) _slotOptions[i]],
      'prices': {
        for (final t in _prices.keys) t: {for (final e in _prices[t]!.entries) '${e.key}': num.tryParse(e.value.text.trim()) ?? 0},
      },
      if (_water.text.trim().isNotEmpty) 'waterSource': _water.text.trim(),
      if (_vehicleNo.text.trim().isNotEmpty) 'vehicleNo': _vehicleNo.text.trim(),
      if (_vehicleModel.text.trim().isNotEmpty) 'vehicleModel': _vehicleModel.text.trim(),
      if (_bankLast4.text.trim().length == 4)
        'bank': {
          'holder': _bankHolder.text.trim().isEmpty ? _name.text.trim() : _bankHolder.text.trim(),
          'name': _bankName.text.trim().isEmpty ? 'Bank' : _bankName.text.trim(),
          'accountLast4': _bankLast4.text.trim(),
          'ifsc': _ifsc.text.trim(),
        },
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      toast(context, 'Your delivery business is live. Customers in your area can now find you.');
      context.go('/p/today');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (_loading) {
      return const AppPage(title: 'Set up your delivery business', showBack: false, children: [Gap(80), Center(child: CircularProgressIndicator())]);
    }
    Widget priceRow(int jars, int days) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            Expanded(flex: 4, child: Text('$jars bottles · $days days', style: TextStyle(color: c.text, fontWeight: FontWeight.w600))),
            for (final t in ['standard', 'premium']) ...[
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _prices[t]![jars],
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: fieldDecoration(context, prefix: const Padding(padding: EdgeInsets.only(left: 12, right: 4), child: Text('₹'))),
                ),
              ),
            ],
          ]),
        );

    return AppPage(
      title: 'Set up your delivery business',
      subtitle: 'About 2 minutes. You can change these later.',
      showBack: false,
      bottom: FilledButton(
        onPressed: _valid && !_saving ? _submit : null,
        child: Text(_saving ? 'Setting up…' : 'Start receiving customers'),
      ),
      children: [
        const FieldLabel('Your name', required: true),
        TextField(controller: _name, decoration: fieldDecoration(context, hint: 'e.g. Mahesh Bhatt'), textCapitalization: TextCapitalization.words, onChanged: (_) => setState(() {})),
        const FieldLabel('Business name'),
        TextField(controller: _business, decoration: fieldDecoration(context, hint: 'e.g. Mahesh Water Supply (optional)'), textCapitalization: TextCapitalization.words),

        const SectionTitle('Where do you deliver?'),
        Muted('Customers whose building is inside this circle will see you. Stand at your depot or the centre of your area and use your location.'),
        const Gap(10),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            RowTile(
              icon: Icons.my_location_rounded,
              title: _locating ? 'Getting your location…' : (_place?.fromGps == true ? 'Location set' : 'Use my current location'),
              subtitle: _place == null ? 'Most accurate' : '${_place!.label} · ${coordsText(_place!.lat, _place!.lng)}',
              onTap: _locating ? null : _useGps,
              chevron: false,
              trailing: _place?.fromGps == true ? Icon(Icons.check_circle_rounded, color: c.ok) : null,
            ),
            RowTile(icon: Icons.list_alt_rounded, title: 'Choose area from list', subtitle: 'If GPS is not available', onTap: _chooseArea),
          ]),
        ),
        const FieldLabel('Area name'),
        TextField(controller: _areaName, decoration: fieldDecoration(context, hint: 'e.g. Waghawadi Road'), textCapitalization: TextCapitalization.words),
        const FieldLabel('Delivery radius'),
        ChoiceChips(labels: [for (final r in _radiusOptions) '${r == r.roundToDouble() ? r.round() : r} km'], selected: {_radius}, onTap: (i) => setState(() => _radius = i)),

        const SectionTitle('Your prices'),
        Muted('Price for the whole plan, in rupees. Premium is for customers on the 2nd floor and above.'),
        const Gap(10),
        Row(children: [
          const Expanded(flex: 4, child: SizedBox()),
          const SizedBox(width: 8),
          Expanded(flex: 3, child: Text('Standard', textAlign: TextAlign.center, style: TextStyle(color: c.muted, fontSize: 12.5))),
          const SizedBox(width: 8),
          Expanded(flex: 3, child: Text('Premium', textAlign: TextAlign.center, style: TextStyle(color: c.muted, fontSize: 12.5))),
        ]),
        const Gap(6),
        for (final p in _plans) priceRow(p.$1, p.$2),

        const SectionTitle('Delivery times'),
        Muted('Pick every slot you can deliver in. Customers choose one.'),
        const Gap(8),
        ChoiceChips(
          labels: [for (final s in _slotOptions) _slotLabel(s)],
          selected: _slots,
          onTap: (i) => setState(() => _slots.contains(i) ? (_slots.length > 1 ? _slots.remove(i) : null) : _slots.add(i)),
        ),

        const SectionTitle('Vehicle (optional)'),
        Row(children: [
          Expanded(child: TextField(controller: _vehicleModel, decoration: fieldDecoration(context, hint: 'e.g. Tata Ace'))),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: _vehicleNo, decoration: fieldDecoration(context, hint: 'GJ04 AB 1234'), textCapitalization: TextCapitalization.characters)),
        ]),
        const FieldLabel('Water source (optional)'),
        TextField(controller: _water, decoration: fieldDecoration(context, hint: 'e.g. Own RO plant, Kalanala')),

        const SectionTitle('Bank for payouts (optional)'),
        const Hint('Test version: bank details are not checked. Enter only the last 4 digits of the account.'),
        const Gap(8),
        TextField(controller: _bankHolder, decoration: fieldDecoration(context, hint: 'Account holder name')),
        const Gap(8),
        Row(children: [
          Expanded(child: TextField(controller: _bankName, decoration: fieldDecoration(context, hint: 'Bank name'))),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _bankLast4,
              keyboardType: TextInputType.number,
              maxLength: 4,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: fieldDecoration(context, hint: 'Last 4 digits').copyWith(counterText: ''),
            ),
          ),
        ]),
        const Gap(8),
        TextField(controller: _ifsc, decoration: fieldDecoration(context, hint: 'IFSC (optional)'), textCapitalization: TextCapitalization.characters),
        const Gap(20),
      ],
    );
  }
}
