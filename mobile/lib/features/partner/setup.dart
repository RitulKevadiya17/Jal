import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../../core/format.dart';
import '../../core/links.dart';
import '../../core/map.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/session.dart';
import '../start/start.dart';
import '../../core/i18n.dart';

class _Steps extends StatelessWidget {
  const _Steps(this.n, this.title);
  final int n;
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            for (var i = 0; i < 2; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(child: Container(height: 5, decoration: BoxDecoration(color: i < n ? C.teal : C.line, borderRadius: BorderRadius.circular(3)))),
            ],
          ]),
          const SizedBox(height: 8),
          Tr('Step $n of 2', style: Tx.small),
          Tr(title, style: Tx.d(28)),
        ]),
      );
}

// ============================================================ step 1: business

class SetupBusiness extends StatefulWidget {
  const SetupBusiness({super.key});
  @override
  State<SetupBusiness> createState() => _SetupBusinessState();
}

class _SetupBusinessState extends State<SetupBusiness> {
  late final u = session.pme?.m('user') ?? {};
  late final name = TextEditingController(text: u.s('name'));
  final business = TextEditingController();
  final source = TextEditingController();
  late final emergency = TextEditingController(text: showPhone(u.s('phone')).replaceAll(' ', ''));
  final manager = TextEditingController();
  final referredBy = TextEditingController();
  bool agree = false;
  final errors = <String, String>{};

  Future<void> _next() async {
    errors.clear();
    if (name.text.trim().length < 2) errors['name'] = 'Enter your name';
    if (business.text.trim().length < 2) errors['businessName'] = 'Enter your business name';
    if (!validPhone(emergency.text)) errors['emergencyPhone'] = 'Enter a 10-digit mobile number';
    if (manager.text.isNotEmpty && !validPhone(manager.text)) errors['managerPhone'] = 'Enter a 10-digit number, or leave it empty';
    if (referredBy.text.isNotEmpty && !validPhone(referredBy.text)) errors['referredByPhone'] = 'Enter a 10-digit number, or leave it empty';
    setState(() {});
    if (errors.isNotEmpty) return;
    if (!agree) return toast('Tick the box to agree to the partner rules.');
    try {
      await api.post('/partner/setup', {
        'name': name.text.trim(),
        'businessName': business.text.trim(),
        'waterSource': source.text.trim(),
        'emergencyPhone': emergency.text.trim(),
        if (manager.text.isNotEmpty) 'managerPhone': manager.text.trim(),
        if (referredBy.text.isNotEmpty) 'referredByPhone': referredBy.text.trim(),
        'agree': true,
      });
      await enter();
    } on ApiException catch (e) {
      if (['name', 'businessName', 'managerPhone', 'referredByPhone'].contains(e.code)) {
        setState(() => errors[e.code] = e.message);
      } else {
        toast(e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Screen(
        head: const _Steps(1, 'Your business'),
        children: [
          Field(label: 'Your name', controller: name, required: true, caps: TextCapitalization.words, error: errors['name']),
          Field(label: 'Business name', controller: business, required: true, hint: 'e.g. Shree Water Supply', caps: TextCapitalization.words, error: errors['businessName']),
          Field(label: 'Water source', controller: source, hint: 'e.g. Own RO plant', caps: TextCapitalization.sentences),
          PhoneField(controller: emergency, label: 'Emergency contact', error: errors['emergencyPhone'], help: 'Filled with your number. Change it to anyone you want.'),
          PhoneField(controller: manager, label: 'JalLink team member who helped you', error: errors['managerPhone'], help: 'Optional.'),
          PhoneField(controller: referredBy, label: 'Referred by a JalLink partner', error: errors['referredByPhone'], help: 'Optional. Their mobile number; they get a bonus when you do well.'),
          CheckRow(
            value: agree,
            onChanged: (v) => setState(() => agree = v),
            child: Wrap(children: [
              const Tr('I agree to the ', style: Tx.body),
              GestureDetector(onTap: () => openWeb('$siteUrl/partner-rules'), child: const Tr('JalLink partner rules', style: TextStyle(fontSize: 15.5, color: C.teal, fontWeight: FontWeight.w600))),
              const Tr(': clean sealed jars, deliveries on time, no cash outside the app.', style: Tx.body),
            ]),
          ),
          const P('Bank details are asked only when you first withdraw money.'),
        ],
        bottom: Btn('Next: where you deliver', onTap: _next),
      );
}

// ============================================================ step 2: areas and times

class SetupAreas extends StatefulWidget {
  const SetupAreas({super.key});
  @override
  State<SetupAreas> createState() => _SetupAreasState();
}

class _SetupAreasState extends State<SetupAreas> {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final p = session.pme ?? {};
          final areas = p.l('areas');
          final slots = {...?p.m('partner')?.strings('slots')};
          return Screen(
            head: const _Steps(2, 'Where you deliver'),
            children: [
              const P('Add each area with its own price. Customers are matched by circle on the map first, then pincode, then area name.'),
              AreaList(areas: areas),
              Btn(areas.isEmpty ? 'Add an area' : 'Add another', kind: BtnKind.ghost, icon: Icons.add_rounded, height: 48, onTap: () async => push(context, const AreaEditor())),
              const Label('Delivery times you offer'),
              SlotPicker(selected: slots),
            ],
            bottom: Btn('Start delivering', onTap: areas.isEmpty || slots.isEmpty ? null : enter),
          );
        },
      );
}

class AreaList extends StatelessWidget {
  const AreaList({super.key, required this.areas});
  final List<Json> areas;
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final a in areas)
          InkWell(
            onTap: () => push(context, AreaEditor(area: a)),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
              child: Row(children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: C.teal.withValues(alpha: 0.10), shape: BoxShape.circle),
                  child: Icon(switch (a.s('kind')) { 'circle' => Icons.radio_button_checked_rounded, 'pincode' => Icons.pin_outlined, _ => Icons.label_outline_rounded }, size: 19, color: C.teal),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Tr(a.s('name'), style: Tx.strong),
                    Tr(
                      '${switch (a.s('kind')) { 'circle' => tr('${a.dOrNull('radiusKm')} km circle'), 'pincode' => tr('Pincode'), _ => tr('Area name') }} · ${rupee(a.i('priceNormal'))} / ${rupee(a.i('priceUpper'))} upper${a.i('customers') > 0 ? tr(' · ${a.i('customers')} customers') : ''}',
                      style: Tx.small,
                    ),
                  ]),
                ),
                const Icon(Icons.chevron_right_rounded, color: Color(0xFF9AB0AD)),
              ]),
            ),
          ),
      ]);
}

class SlotPicker extends StatelessWidget {
  const SlotPicker({super.key, required this.selected});
  final Set<String> selected;
  @override
  Widget build(BuildContext context) {
    final all = session.pme?.m('config')?.l('slots') ?? const [];
    return Pills<String>(
      options: [for (final s in all) (s.s('code'), s.s('label'))],
      selected: selected,
      onTap: (code) async {
        final next = {...selected};
        next.contains(code) ? next.remove(code) : next.add(code);
        if (next.isEmpty) return toast('Offer at least one delivery time.');
        if (await run(() => api.put('/partner/settings', {'slots': next.toList()})) != null) await session.refresh();
      },
    );
  }
}

/// Add or edit one area.
class AreaEditor extends StatefulWidget {
  const AreaEditor({super.key, this.area});
  final Json? area;
  @override
  State<AreaEditor> createState() => _AreaEditorState();
}

class _AreaEditorState extends State<AreaEditor> {
  late String kind = widget.area?.s('kind') ?? 'circle';
  final map = MapController();
  late LatLng? center = widget.area?.dOrNull('lat') != null ? LatLng(widget.area!.dOrNull('lat')!, widget.area!.dOrNull('lng')!) : null;
  late double km = widget.area?.dOrNull('radiusKm') ?? 2;
  late final name = TextEditingController(text: widget.area?.s('kind') == 'circle' ? widget.area!.s('name') : '');
  late final pincode = TextEditingController(text: widget.area?.s('pincode') ?? '');
  late final areaName = TextEditingController(text: widget.area?.s('areaName') ?? '');
  late final normal = TextEditingController(text: widget.area == null ? '' : '${widget.area!.i('priceNormal') ~/ 100}');
  late final upper = TextEditingController(text: widget.area == null ? '' : '${widget.area!.i('priceUpper') ~/ 100}');
  final errors = <String, String>{};

  Future<void> _save() async {
    errors.clear();
    final pn = int.tryParse(normal.text) ?? 0, pu = int.tryParse(upper.text) ?? 0;
    if (pn < 1) errors['priceNormal'] = 'Enter your price';
    if (pu < pn) errors['priceUpper'] = 'Same or more than the normal price';
    if (kind == 'pincode' && !RegExp(r'^\d{6}$').hasMatch(pincode.text)) errors['pincode'] = 'Enter a 6-digit pincode';
    if (kind == 'area' && areaName.text.trim().length < 2) errors['areaName'] = 'Enter the area name';
    if (kind == 'circle' && center == null) return toast('Move the map to the centre of your area.');
    setState(() {});
    if (errors.isNotEmpty) return;
    final body = {
      'kind': kind,
      'priceNormal': pn,
      'priceUpper': pu,
      if (kind == 'circle') ...{'lat': center!.latitude, 'lng': center!.longitude, 'radiusKm': km, 'name': name.text.trim()},
      if (kind == 'pincode') 'pincode': pincode.text.trim(),
      if (kind == 'area') 'areaName': areaName.text.trim(),
    };
    try {
      if (widget.area == null) {
        await api.post('/partner/areas', body);
      } else {
        await api.put('/partner/areas/${widget.area!.s('id')}', body);
      }
      await session.refresh();
      if (mounted) Navigator.pop(context);
      toast(widget.area == null ? 'Area added.' : 'Saved. New prices apply to new plans and renewals.');
    } on ApiException catch (e) {
      if (['priceNormal', 'priceUpper', 'pincode', 'areaName', 'radiusKm'].contains(e.code)) {
        setState(() => errors[e.code] = e.message);
      } else {
        toast(e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return Screen(
      title: widget.area == null ? 'Add an area' : 'Edit area',
      trailing: widget.area == null
          ? null
          : IconButton(
              tooltip: tr('Remove area'),
              icon: const Icon(Icons.delete_outline_rounded, color: C.redText),
              onPressed: () async {
                if (!await confirm(context, title: 'Remove this area?', text: 'New customers there won’t find you. Customers with a plan keep their deliveries.', ok: 'Remove', danger: true)) return;
                if (await run(() => api.delete('/partner/areas/${widget.area!.s('id')}'), done: 'Area removed.') == null) return;
                await session.refresh();
                if (context.mounted) Navigator.pop(context);
              },
            ),
      children: [
        Seg<String>(options: const [('circle', 'Circle on map'), ('pincode', 'Pincode'), ('area', 'Area name')], value: kind, onChanged: (v) => setState(() => kind = v)),
        if (kind == 'circle') ...[
          SizedBox(
            height: 260,
            child: ClipRRect(borderRadius: BorderRadius.circular(22), child: PinMap(controller: map, initial: center, onMoved: (p) => center = p, previewRadiusM: km * 1000, showPin: false, zoom: 13)),
          ),
          Row(children: [
            const Tr('Size', style: Tx.strong),
            Expanded(child: Slider(value: km, min: 0.5, max: 10, divisions: 19, label: '$km km', onChanged: (v) => setState(() => km = v))),
            SizedBox(width: 56, child: Tr('$km km', textAlign: TextAlign.right, style: Tx.strong)),
          ]),
          Field(label: 'Name for this area', controller: name, hint: 'e.g. Adajan', caps: TextCapitalization.words),
        ],
        if (kind == 'pincode') Field(label: 'Pincode', controller: pincode, keyboard: TextInputType.number, maxLength: 6, formatters: digits, error: errors['pincode']),
        if (kind == 'area') Field(label: 'Area name', controller: areaName, hint: 'As people write it, e.g. Vesu', caps: TextCapitalization.words, error: errors['areaName']),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Field(label: 'Price a bottle (₹)', controller: normal, keyboard: TextInputType.number, maxLength: 4, formatters: digits, error: errors['priceNormal'])),
          const SizedBox(width: 12),
          Expanded(child: Field(label: 'Upper floor, no lift (₹)', controller: upper, keyboard: TextInputType.number, maxLength: 4, formatters: digits, error: errors['priceUpper'])),
        ]),
        P('The upper-floor price applies from floor ${session.pme?.m('config')?.i('upperFrom', 2) ?? 2} when there is no lift. JalLink adds its own fee on top; you always get your price.'),
      ],
      bottom: Btn(widget.area == null ? 'Add area' : 'Save', onTap: _save),
    );
  }
}
