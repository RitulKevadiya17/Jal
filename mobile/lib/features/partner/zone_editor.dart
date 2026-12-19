import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/map.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/json.dart';

/// A delivery zone: a circle on the map with a normal and an upper-floor price per jar.
/// Prices are in rupees here (the server stores paise).
class ZoneDraft {
  ZoneDraft({this.id, required this.name, required this.lat, required this.lng, required this.radiusKm, required this.priceNormal, required this.pricePremium});
  final String? id;
  String name;
  double lat, lng, radiusKm;
  int priceNormal, pricePremium;

  Json toJson() => {'name': name, 'lat': lat, 'lng': lng, 'radiusKm': radiusKm, 'priceNormal': priceNormal, 'pricePremium': pricePremium};

  factory ZoneDraft.fromServer(Json a) => ZoneDraft(
        id: a.s('id'),
        name: a.s('name'),
        lat: a.d('lat'),
        lng: a.d('lng'),
        radiusKm: a.d('radiusKm', 2),
        priceNormal: a.i('priceNormal') ~/ 100,
        pricePremium: a.i('pricePremium') ~/ 100,
      );
}

/// Opens the editor; returns the edited zone or null.
Future<ZoneDraft?> editZone(BuildContext context, {ZoneDraft? zone, List<ZoneDraft> others = const [], int suggestNormal = 20, int suggestPremium = 23}) =>
    context.push<ZoneDraft>('/p/zone', extra: ZoneEditorScreen(zone: zone, others: others, suggestNormal: suggestNormal, suggestPremium: suggestPremium));

class ZoneEditorScreen extends StatefulWidget {
  const ZoneEditorScreen({super.key, this.zone, this.others = const [], this.suggestNormal = 20, this.suggestPremium = 23});
  final ZoneDraft? zone;
  final List<ZoneDraft> others;
  final int suggestNormal, suggestPremium;
  @override
  State<ZoneEditorScreen> createState() => _ZoneEditorScreenState();
}

class _ZoneEditorScreenState extends State<ZoneEditorScreen> {
  final _map = PinMapController();
  late final _name = TextEditingController(text: widget.zone?.name ?? '');
  late double _radius = widget.zone?.radiusKm ?? 2;
  late final _normal = TextEditingController(text: '${widget.zone?.priceNormal ?? widget.suggestNormal}');
  late final _premium = TextEditingController(text: '${widget.zone?.pricePremium ?? widget.suggestPremium}');
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _normal.dispose();
    _premium.dispose();
    super.dispose();
  }

  void _save() {
    final n = int.tryParse(_normal.text.trim()) ?? 0, p = int.tryParse(_premium.text.trim()) ?? 0;
    double zoom = 0;
    try {
      zoom = _map.map.camera.zoom;
    } catch (_) {}
    String? err;
    if (_name.text.trim().length < 2) err = 'Give the zone a name, e.g. "Kaliyabid"';
    if (widget.zone == null && zoom < 11) err = 'Zoom in and move the map so the pin is at the centre of the area you deliver to';
    if (n < 5 || n > 500) err = 'Normal price must be ₹5–₹500';
    if (p < n) err = 'Upper-floor price must be at least the normal price';
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final c = _map.center;
    context.pop(ZoneDraft(id: widget.zone?.id, name: _name.text.trim(), lat: c.latitude, lng: c.longitude, radiusKm: _radius, priceNormal: n, pricePremium: p));
  }

  @override
  Widget build(BuildContext context) {
    final z = widget.zone;
    return AppPage(
      title: z == null ? 'New delivery zone' : 'Edit ${z.name}',
      subtitle: 'Customers inside the circle can order from you',
      bottom: FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)), onPressed: _save, child: const Text('Save zone')),
      top: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: PinMap(
          controller: _map,
          initial: z == null ? (widget.others.isEmpty ? null : LatLng(widget.others.last.lat, widget.others.last.lng)) : LatLng(z.lat, z.lng),
          previewRadiusM: _radius * 1000,
          zones: [for (final o in widget.others) ZoneCircle(LatLng(o.lat, o.lng), o.radiusKm * 1000, color: const Color(0xFF94A3B8), label: o.name)],
          height: 260,
        ),
      ),
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Muted('Move the map so the pin is at the centre of the area. Grey circles are your other zones.', size: 12.5),
            const FieldLabel('Zone name', required: true),
            TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(context, hint: 'e.g. Kaliyabid')),
            FieldLabel('Size: ${_radius.toStringAsFixed(1)} km around the pin'),
            Slider(value: _radius, min: 0.5, max: 10, divisions: 19, label: '${_radius.toStringAsFixed(1)} km', onChanged: (v) => setState(() => _radius = v)),
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const FieldLabel('Normal price / jar', required: true),
                  TextField(controller: _normal, keyboardType: TextInputType.number, decoration: fieldDecoration(context, prefix: const Padding(padding: EdgeInsets.all(14), child: Text('₹')))),
                ]),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const FieldLabel('Upper floor, no lift', required: true),
                  TextField(controller: _premium, keyboardType: TextInputType.number, decoration: fieldDecoration(context, prefix: const Padding(padding: EdgeInsets.all(14), child: Text('₹')))),
                ]),
              ),
            ]),
            const Hint('Upper-floor price applies from floor 2 when the building has no lift. Customers with a lift pay the normal price.'),
            if (z != null) const Hint('A new price applies to new plans and renewals. Running plans keep the price they paid.'),
            if (_error != null) InfoBox(_error!, tone: Tone.danger, icon: Icons.error_outline_rounded),
            Gap(c.isDark ? 0 : 4),
          ]);
        }),
      ],
    );
  }
}
