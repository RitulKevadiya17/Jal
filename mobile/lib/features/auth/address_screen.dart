import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/map.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/json.dart';
import '../../data/store.dart';

/// Home address = a pin on the map (GPS or moved by hand) + what the map can't know
/// (flat number, floor, lift, landmark). Suppliers are matched by the pin.
class AddressScreen extends ConsumerStatefulWidget {
  const AddressScreen({super.key, this.first = false});
  final bool first;
  @override
  ConsumerState<AddressScreen> createState() => _AddressScreenState();
}

class _AddressScreenState extends ConsumerState<AddressScreen> {
  final _map = PinMapController();
  late final Json _a = ref.read(meProvider).m('address') ?? const {};
  late final _name = TextEditingController(text: ref.read(meProvider).m('user')?.s('name') ?? '');
  late final _line1 = TextEditingController(text: _a.s('line1') == 'deleted' ? '' : _a.s('line1'));
  late final _society = TextEditingController(text: _a.s('society'));
  late final _area = TextEditingController(text: _a.s('area'));
  late final _city = TextEditingController(text: _a.s('city'));
  late final _pin = TextEditingController(text: _a.s('pincode'));
  late final _landmark = TextEditingController(text: _a.s('landmark'));
  late int _floor = _a.i('floor');
  late bool _lift = _a.b('hasLift');
  late bool _door = _a.b('leaveAtDoor');
  bool _moved = false;
  String? _error;

  LatLng? get _initial {
    final lat = _a.dOrNull('lat'), lng = _a.dOrNull('lng');
    return lat == null || lng == null ? null : LatLng(lat, lng);
  }

  @override
  void dispose() {
    for (final c in [_name, _line1, _society, _area, _city, _pin, _landmark]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final p = _map.center;
    double zoom = 0;
    try {
      zoom = _map.map.camera.zoom;
    } catch (_) {}
    if ((_initial == null && !_moved) || zoom < 14) {
      setState(() => _error = 'Zoom in and move the map so the red pin sits exactly on your building (or tap the location button).');
      return;
    }
    setState(() => _error = null);
    final (j, err) = await ref.read(sessionProvider.notifier).tryCall('POST', '/me/address', {
      if (_name.text.trim().isNotEmpty) 'name': _name.text.trim(),
      'lat': p.latitude, 'lng': p.longitude,
      'line1': _line1.text.trim(), 'society': _society.text.trim(), 'area': _area.text.trim(), 'city': _city.text.trim(),
      'pincode': _pin.text.trim(), 'landmark': _landmark.text.trim(), 'floor': _floor, 'hasLift': _floor > 0 && _lift, 'leaveAtDoor': _door,
    });
    if (!mounted) return;
    if (err != null) {
      setState(() => _error = err.message);
      return;
    }
    if (widget.first) {
      context.go('/c/home');
    } else {
      toast(context, 'Address saved');
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final busy = ref.watch(sessionProvider).busy;
    final hasPlan = me.m('subscription') != null;
    return AppPage(
      title: widget.first || _initial == null ? 'Set your home' : 'My address',
      subtitle: 'Suppliers who deliver to this pin will show up',
      showBack: !widget.first,
      bottom: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: busy ? null : _save,
        child: Text(busy ? 'Saving…' : 'Save address'),
      ),
      top: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: PinMap(controller: _map, initial: _initial, height: 250, onMoved: (_) => _moved = true),
      ),
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Hint('Tap the round button to use your location, then drag the map so the pin is on your building. Location is used only for this.'),
            if (hasPlan) const InfoBox('You have a running plan. You can fix details here. If you are moving to a new home, cancel the plan first.', tone: Tone.gold),
            if (widget.first || me.m('user')?.s('name').isEmpty == true) ...[
              const FieldLabel('Your name', required: true),
              TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(context, hint: 'Full name')),
            ],
            const FieldLabel('Flat / house number', required: true),
            TextField(controller: _line1, decoration: fieldDecoration(context, hint: 'e.g. B-204')),
            const FieldLabel('Building / society'),
            TextField(controller: _society, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(context, hint: 'e.g. Om Residency')),
            const FieldLabel('Area / locality', required: true),
            TextField(controller: _area, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(context, hint: 'e.g. Kaliyabid')),
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const FieldLabel('City', required: true),
                  TextField(controller: _city, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(context, hint: 'City')),
                ]),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const FieldLabel('Pincode'),
                  TextField(controller: _pin, keyboardType: TextInputType.number, maxLength: 6, decoration: fieldDecoration(context, hint: 'Optional').copyWith(counterText: '')),
                ]),
              ),
            ]),
            const FieldLabel('Landmark'),
            TextField(controller: _landmark, decoration: fieldDecoration(context, hint: 'Near…')),
            const FieldLabel('Floor'),
            Row(children: [
              Stepper2(value: _floor, min: 0, max: 60, onChanged: (v) => setState(() => _floor = v)),
              const SizedBox(width: 12),
              Expanded(child: Muted(_floor == 0 ? 'Ground floor' : 'Floor $_floor')),
            ]),
            if (_floor > 0)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _lift,
                onChanged: (v) => setState(() => _lift = v),
                title: Text('Building has a lift', style: TextStyle(color: c.text, fontWeight: FontWeight.w600)),
                subtitle: const Muted('Without a lift, upper floors pay the supplier\'s upper-floor price.'),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _door,
              onChanged: (v) => setState(() => _door = v),
              title: Text('Leave the jar at my door', style: TextStyle(color: c.text, fontWeight: FontWeight.w600)),
              subtitle: const Muted('When you are not home, the delivery person leaves it and takes a photo as proof.'),
            ),
            if (_error != null) InfoBox(_error!, tone: Tone.danger, icon: Icons.error_outline_rounded),
          ]);
        }),
      ],
    );
  }
}
