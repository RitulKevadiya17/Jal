import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_state.dart';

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

  /// Areas this partner delivers to (each: name, city, centre, radius).
  final List<_AreaDraft> _areas = [_AreaDraft()];
  bool _loading = true, _saving = false;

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
    }
    setState(() => _loading = false);
  }

  @override
  void dispose() {
    for (final a in _areas) {
      a.dispose();
    }
    for (final c in [_name, _business, _water, _vehicleModel, _vehicleNo, _bankHolder, _bankName, _bankLast4, _ifsc]) {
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

  bool get _valid => _name.text.trim().length >= 2 && _areas.isNotEmpty && _areas.every((a) => a.valid) && _slots.isNotEmpty;

  Future<void> _submit() async {
    setState(() => _saving = true);
    final ok = await ref.read(appProvider.notifier).registerPartner({
      'name': _name.text.trim(),
      'businessName': _business.text.trim().isEmpty ? _name.text.trim() : _business.text.trim(),
      'areas': [
        for (final a in _areas) {'name': a.name.text.trim(), 'city': a.city.text.trim(), 'pincodes': a.pincodes.text.trim()},
      ],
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

        const SectionTitle('Areas you deliver to'),
        Muted('Customers whose address has one of these pincodes will see you. Add every area you cover.'),
        const Gap(10),
        for (var i = 0; i < _areas.length; i++)
          AppCard(
            margin: const EdgeInsets.only(bottom: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('Area ${i + 1}', style: TextStyle(fontWeight: FontWeight.w700, color: c.text))),
                if (_areas.length > 1)
                  IconButton(
                    icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                    onPressed: () => setState(() => _areas.removeAt(i).dispose()),
                  ),
              ]),
              TextField(controller: _areas[i].name, decoration: fieldDecoration(context, hint: 'Area name, e.g. Adajan'), textCapitalization: TextCapitalization.words, onChanged: (_) => setState(() {})),
              const Gap(8),
              Row(children: [
                Expanded(child: TextField(controller: _areas[i].city, decoration: fieldDecoration(context, hint: 'City'), textCapitalization: TextCapitalization.words, onChanged: (_) => setState(() {}))),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _areas[i].pincodes,
                    keyboardType: TextInputType.number,
                    decoration: fieldDecoration(context, hint: 'Pincode(s)'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ]),
            ]),
          ),
        OutlinedButton.icon(
          onPressed: () => setState(() => _areas.add(_AreaDraft(city: _areas.isEmpty ? '' : _areas.last.city.text))),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add another area'),
        ),
        const Hint('Several pincodes for one area? Separate them with commas, e.g. 395009, 395005.'),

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
        TextField(controller: _water, decoration: fieldDecoration(context, hint: 'e.g. Own RO plant')),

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

class _AreaDraft {
  _AreaDraft({String city = ''}) : city = TextEditingController(text: city);
  final name = TextEditingController();
  final TextEditingController city;
  final pincodes = TextEditingController();

  bool get valid {
    final pins = pincodes.text.split(RegExp(r'[^0-9]+')).where((x) => x.isNotEmpty).toList();
    return name.text.trim().length >= 2 && city.text.trim().length >= 2 && pins.isNotEmpty && pins.every((p) => RegExp(r'^[1-9]\d{5}$').hasMatch(p));
  }

  void dispose() {
    name.dispose();
    city.dispose();
    pincodes.dispose();
  }
}
