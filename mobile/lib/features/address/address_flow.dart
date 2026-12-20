import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../../core/map.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/store.dart';

/// Address flow, like food-delivery apps:
/// 1. full-screen map with a fixed pin  →  2. (optional) search a place  →  3. complete address  →  4. saved addresses.

/// What the map step hands to the details step.
class AddressDraft {
  const AddressDraft({required this.point, this.geo = const {}, this.editing, this.first = false});
  final LatLng point;
  final Json geo; // from /geo/reverse
  final Json? editing; // an existing saved address being changed
  final bool first; // first address after sign-up
}

/// Saved addresses (GET /me/addresses).
final addressesProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final rows = await Api.instance.get('/me/addresses') as List;
  return [for (final r in rows) (r as Map).cast<String, dynamic>()];
});

const _blue = Color(0xFF1F63E6);
const _ink = Color(0xFF0F172A);
const _grey = Color(0xFF64748B);

String _placeTitle(Json g) {
  for (final k in ['area', 'society', 'road', 'city']) {
    if (g.s(k).isNotEmpty) return g.s(k);
  }
  return 'Pinned location';
}

// =====================================================================
// 1. Map with a fixed pin
// =====================================================================
class AddressMapScreen extends ConsumerStatefulWidget {
  const AddressMapScreen({super.key, this.first = false, this.editing});
  final bool first;
  final Json? editing;
  @override
  ConsumerState<AddressMapScreen> createState() => _AddressMapScreenState();
}

class _AddressMapScreenState extends ConsumerState<AddressMapScreen> {
  final _map = MapController();
  late LatLng _center;
  late double _startZoom;
  double _zoom = 5;
  Json _geo = const {};
  bool _looking = false;
  bool _locating = false;
  Timer? _debounce;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    final from = widget.editing ?? ref.read(meProvider).m('address');
    final lat = from?.dOrNull('lat'), lng = from?.dOrNull('lng');
    _center = lat != null && lng != null ? LatLng(lat, lng) : indiaCenter;
    _startZoom = lat != null ? 17 : 5;
    _zoom = _startZoom;
    if (lat != null) WidgetsBinding.instance.addPostFrameCallback((_) => _lookup(_center));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _moved(MapCamera cam) {
    _center = cam.center;
    _zoom = cam.zoom;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 900), () => _lookup(cam.center));
  }

  Future<void> _lookup(LatLng p) async {
    if (_zoom < 14) {
      if (mounted) setState(() => _geo = const {});
      return;
    }
    final seq = ++_seq;
    setState(() => _looking = true);
    try {
      final j = await Api.instance.get('/geo/reverse?lat=${p.latitude.toStringAsFixed(6)}&lng=${p.longitude.toStringAsFixed(6)}', quiet: true) as Map;
      if (mounted && seq == _seq) setState(() => _geo = j.cast<String, dynamic>());
    } catch (_) {
      if (mounted && seq == _seq) setState(() => _geo = const {});
    } finally {
      if (mounted && seq == _seq) setState(() => _looking = false);
    }
  }

  void _goTo(LatLng p) {
    _map.move(p, 17.5);
    _center = p;
    _zoom = 17.5;
    _lookup(p);
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final p = await currentLocation();
    if (!mounted) return;
    setState(() => _locating = false);
    if (p != null) _goTo(p);
  }

  Future<void> _search() async {
    final p = await context.push<LatLng>('/address/search', extra: _zoom >= 10 ? _center : null);
    if (p != null && mounted) _goTo(p);
  }

  void _confirm() {
    context.push('/address/details', extra: AddressDraft(point: _center, geo: _geo, editing: widget.editing, first: widget.first));
  }

  @override
  Widget build(BuildContext context) {
    final zoomedIn = _zoom >= 15;
    final suppliers = _geo.iOrNull('suppliers');
    return Theme(
      data: AppTheme.light,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Column(children: [
          Expanded(
            child: Stack(children: [
              FlutterMap(
                mapController: _map,
                options: MapOptions(
                  initialCenter: _center,
                  initialZoom: _startZoom,
                  minZoom: 4,
                  maxZoom: 19,
                  interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                  onPositionChanged: (cam, hasGesture) => _moved(cam),
                ),
                children: [TileLayer(urlTemplate: mapTileUrl, userAgentPackageName: 'in.jallink.jallink', maxZoom: 19)],
              ),
              // pin + hint, fixed in the middle
              IgnorePointer(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 108),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                        width: 232,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(10)),
                        child: Column(children: [
                          Text(zoomedIn ? 'Your jar will be delivered here' : 'Zoom in to your building',
                              textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                          const SizedBox(height: 2),
                          Text(zoomedIn ? 'Move the pin to your exact building' : 'Search your area or use your location',
                              textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11.5)),
                        ]),
                      ),
                      CustomPaint(size: const Size(14, 7), painter: _Arrow()),
                      const Icon(Icons.location_on_rounded, size: 46, color: Color(0xFFE11D48), shadows: [Shadow(blurRadius: 6, color: Colors.black38)]),
                    ]),
                  ),
                ),
              ),
              // back + search
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  child: Row(children: [
                    if (!widget.first) ...[
                      _RoundButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: () => context.pop()),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Material(
                        color: Colors.white,
                        elevation: 3,
                        shadowColor: Colors.black26,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: _search,
                          child: const SizedBox(
                            height: 46,
                            child: Row(children: [
                              SizedBox(width: 14),
                              Icon(Icons.search_rounded, color: _grey),
                              SizedBox(width: 10),
                              Text('Search area, street or society', style: TextStyle(color: _grey, fontSize: 14)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
              Positioned(
                right: 8,
                top: MediaQuery.of(context).padding.top + 64,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  color: Colors.white70,
                  child: const Text(mapAttribution, style: TextStyle(fontSize: 9.5, color: Colors.black87)),
                ),
              ),
              // use current location
              Positioned(
                left: 0,
                right: 0,
                bottom: 16,
                child: Center(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: _blue,
                      side: const BorderSide(color: _blue),
                      shape: const StadiumBorder(),
                      minimumSize: const Size(0, 42),
                    ),
                    onPressed: _locating ? null : _locate,
                    icon: _locating ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location_rounded, size: 18),
                    label: const Text('Use current location', style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            ]),
          ),
          // bottom sheet: what is at the pin
          Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              boxShadow: [BoxShadow(color: Color(0x1A0F172A), blurRadius: 20, offset: Offset(0, -6))],
            ),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
            child: SafeArea(
              top: false,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('DELIVERING YOUR JARS TO', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.7, color: _grey)),
                const SizedBox(height: 8),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.location_on_outlined, color: Color(0xFFE11D48), size: 20)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: !zoomedIn
                        ? const Text('Move the map to your building', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _ink))
                        : _looking && _geo.isEmpty
                            ? const Text('Finding the address…', style: TextStyle(fontSize: 15, color: _grey))
                            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(_placeTitle(_geo), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _ink)),
                                if (_geo.s('label').isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(_geo.s('label'), style: const TextStyle(fontSize: 13.5, height: 1.4, color: Color(0xFF475569))),
                                ],
                              ]),
                  ),
                  TextButton(onPressed: _search, child: const Text('Change', style: TextStyle(fontWeight: FontWeight.w700))),
                ]),
                if (zoomedIn && suppliers != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(color: suppliers > 0 ? const Color(0xFFECFDF3) : const Color(0xFFFFF7E6), borderRadius: BorderRadius.circular(10)),
                    child: Row(children: [
                      Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: suppliers > 0 ? const Color(0xFF16A34A) : const Color(0xFFD97706))),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          suppliers == 0
                              ? 'No supplier here yet. Save it and join the waiting list.'
                              : suppliers == 1
                                  ? '1 water supplier delivers here'
                                  : '$suppliers water suppliers deliver here',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: suppliers > 0 ? const Color(0xFF166534) : const Color(0xFFB45309)),
                        ),
                      ),
                    ]),
                  ),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: _blue, minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  onPressed: zoomedIn ? _confirm : null,
                  child: const Text('Confirm location', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Arrow extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(p, Paint()..color = _ink);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: const CircleBorder(),
        elevation: 3,
        shadowColor: Colors.black26,
        child: IconButton(tooltip: label, onPressed: onTap, icon: Icon(icon, color: _ink)),
      );
}

// =====================================================================
// 2. Search a place (searched on "Search", not on every key)
// =====================================================================
class PlaceSearchScreen extends StatefulWidget {
  const PlaceSearchScreen({super.key, this.near});
  final LatLng? near;
  @override
  State<PlaceSearchScreen> createState() => _PlaceSearchScreenState();
}

class _PlaceSearchScreenState extends State<PlaceSearchScreen> {
  final _q = TextEditingController();
  List<Json> _results = const [];
  bool _busy = false;
  bool _searched = false;
  String? _error;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final q = _q.text.trim();
    if (q.length < 3) {
      setState(() => _error = 'Type at least 3 letters');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final near = widget.near == null ? '' : '&lat=${widget.near!.latitude.toStringAsFixed(4)}&lng=${widget.near!.longitude.toStringAsFixed(4)}';
      final j = (await Api.instance.get('/geo/search?q=${Uri.encodeQueryComponent(q)}$near', quiet: true) as Map).cast<String, dynamic>();
      setState(() {
        _results = j.l('results');
        _error = j.sOrNull('error');
        _searched = true;
      });
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _here() async {
    final p = await currentLocation();
    if (p != null && mounted) context.pop(p);
  }

  @override
  Widget build(BuildContext context) => Theme(
        data: AppTheme.light,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 8, 14, 8),
                child: Row(children: [
                  IconButton(tooltip: 'Back to map', onPressed: () => context.pop(), icon: const Icon(Icons.arrow_back_rounded, color: _ink)),
                  Expanded(
                    child: TextField(
                      controller: _q,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _run(),
                      decoration: InputDecoration(
                        hintText: 'Search area, street or society',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                        prefixIcon: const Icon(Icons.search_rounded, color: _blue),
                        suffixIcon: _busy
                            ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                            : IconButton(tooltip: 'Search', onPressed: _run, icon: const Icon(Icons.arrow_forward_rounded, color: _blue)),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _blue, width: 1.5)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _blue, width: 1.5)),
                      ),
                    ),
                  ),
                ]),
              ),
              const Divider(height: 1, color: Color(0xFFEEF2F6)),
              ListTile(
                minTileHeight: 56,
                leading: const Icon(Icons.my_location_rounded, color: _blue),
                title: const Text('Use my current location', style: TextStyle(color: _blue, fontWeight: FontWeight.w700)),
                onTap: _here,
              ),
              if (_error != null) Padding(padding: const EdgeInsets.fromLTRB(18, 4, 18, 8), child: Text(_error!, style: const TextStyle(color: Color(0xFFB45309)))),
              if (_results.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(18, 8, 18, 4),
                  child: Text('SEARCH RESULTS', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.7, color: _grey)),
                ),
              Expanded(
                child: ListView(children: [
                  for (final r in _results)
                    InkWell(
                      onTap: () => context.pop(LatLng(r.d('lat'), r.d('lng'))),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF2F6)))),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.location_on_outlined, color: _grey, size: 20)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(r.s('title'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
                              if (r.s('subtitle').isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(r.s('subtitle'), style: const TextStyle(fontSize: 13, color: _grey)),
                              ],
                            ]),
                          ),
                        ]),
                      ),
                    ),
                  if (_searched && _results.isEmpty && _error == null)
                    const Padding(padding: EdgeInsets.fromLTRB(18, 12, 18, 0), child: Text('No places found.', style: TextStyle(color: _grey))),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(18, 16, 18, 24),
                    child: Text('Can\'t find your society? Pick the closest place and move the pin on the map to your building.',
                        style: TextStyle(fontSize: 12.5, height: 1.5, color: _grey)),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      );
}

// =====================================================================
// 3. Complete address
// =====================================================================
class AddressDetailsScreen extends ConsumerStatefulWidget {
  const AddressDetailsScreen({super.key, required this.draft});
  final AddressDraft draft;
  @override
  ConsumerState<AddressDetailsScreen> createState() => _AddressDetailsScreenState();
}

class _AddressDetailsScreenState extends ConsumerState<AddressDetailsScreen> {
  late final Json _e = widget.draft.editing ?? const {};
  late final Json _g = widget.draft.geo;
  late final _line1 = TextEditingController(text: _e.s('line1'));
  late final _society = TextEditingController(text: _pick('society', _g.s('society')));
  late final _area = TextEditingController(text: _pick('area', _g.s('area').isNotEmpty ? _g.s('area') : _g.s('road')));
  late final _city = TextEditingController(text: _pick('city', _g.s('city')));
  late final _pin = TextEditingController(text: _pick('pincode', _g.s('pincode')));
  late final _landmark = TextEditingController(text: _e.s('landmark'));
  late final _name = TextEditingController(text: ref.read(meProvider).m('user')?.s('name') ?? '');
  late final _otherLabel = TextEditingController(text: ['Home', 'Work', ''].contains(_e.s('label')) ? '' : _e.s('label'));
  late int _floor = _e.i('floor');
  late bool _lift = _e.b('hasLift');
  late bool _door = _e.b('leaveAtDoor');
  late String _label = _e.isEmpty ? 'Home' : (['Home', 'Work'].contains(_e.s('label')) ? _e.s('label') : 'Other');
  final _fromMap = <TextEditingController>{};
  String? _error;

  /// Editing keeps what was saved; a new address takes the map's value.
  String _pick(String key, String fromMap) => _e.isNotEmpty && _e.s(key).isNotEmpty ? _e.s(key) : fromMap;

  @override
  void initState() {
    super.initState();
    for (final (c, v) in [
      (_society, _g.s('society')),
      (_area, _g.s('area').isNotEmpty ? _g.s('area') : _g.s('road')),
      (_city, _g.s('city')),
      (_pin, _g.s('pincode')),
    ]) {
      if (v.isNotEmpty && c.text == v) _fromMap.add(c);
      c.addListener(() {
        if (c.text != v && _fromMap.remove(c)) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    for (final c in [_line1, _society, _area, _city, _pin, _landmark, _name, _otherLabel]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final label = _label == 'Other' ? (_otherLabel.text.trim().isEmpty ? 'Other' : _otherLabel.text.trim()) : _label;
    final p = widget.draft.point;
    final (j, err) = await ref.read(sessionProvider.notifier).tryCall('POST', '/me/address', {
      if (_e.isNotEmpty) 'id': _e.s('id') else 'newAddress': true,
      'label': label,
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
    ref.invalidate(addressesProvider);
    if (j?.sOrNull('notice') != null) showAppMessage(j!.s('notice'));
    if (widget.draft.first) {
      context.go('/c/home');
    } else {
      toast(context, 'Address saved');
      context.go('/addresses');
    }
  }

  Widget _field(String label, TextEditingController c, {bool req = false, String hint = '', TextInputType? type, int? max}) => Builder(builder: (context) {
        final auto = _fromMap.contains(c);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 6),
            child: Row(children: [
              Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
              if (req) const Text(' *', style: TextStyle(color: Color(0xFFE11D48))),
              if (auto) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: const Color(0xFFE8F0FD), borderRadius: BorderRadius.circular(6)),
                  child: const Text('from map', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _blue)),
                ),
              ],
            ]),
          ),
          TextField(
            controller: c,
            keyboardType: type,
            maxLength: max,
            textCapitalization: type == null ? TextCapitalization.words : TextCapitalization.none,
            decoration: fieldDecoration(context, hint: hint).copyWith(
              counterText: '',
              filled: true,
              fillColor: auto ? const Color(0xFFF3F7FE) : Colors.white,
            ),
          ),
        ]);
      });

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(sessionProvider).busy;
    final hasName = (ref.watch(meProvider).m('user')?.s('name') ?? '').isNotEmpty;
    final p = widget.draft.point;
    return AppPage(
      title: _e.isEmpty ? 'Add address details' : 'Edit ${_e.s('label', 'address')}',
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _blue, minimumSize: const Size.fromHeight(52)),
          onPressed: busy ? null : _save,
          child: Text(busy ? 'Saving…' : 'Save address', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
        if (_fromMap.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Muted('Blue fields were filled from the map. Check them and fix if needed.', size: 12, align: TextAlign.center)),
      ]),
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                ClipRRect(borderRadius: const BorderRadius.vertical(top: Radius.circular(16)), child: StaticMap(point: p, height: 110, zoom: 17)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 6, 10),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.location_on_outlined, color: Color(0xFFE11D48), size: 20)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_placeTitle(_g), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.text)),
                        if (_g.s('label').isNotEmpty) Muted(_g.s('label'), size: 12.5),
                      ]),
                    ),
                    TextButton(onPressed: () => context.pop(), child: const Text('Change', style: TextStyle(fontWeight: FontWeight.w700))),
                  ]),
                ),
              ]),
            ),
            const Gap(14),
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _field('Flat / house number', _line1, req: true, hint: 'e.g. B-204'),
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Floor', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
                        const SizedBox(height: 6),
                        Stepper2(value: _floor, min: 0, max: 60, onChanged: (v) => setState(() => _floor = v)),
                      ]),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Lift in building', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
                        const SizedBox(height: 6),
                        Row(children: [
                          Switch(value: _floor > 0 && _lift, onChanged: _floor == 0 ? null : (v) => setState(() => _lift = v)),
                          const SizedBox(width: 6),
                          Text(_floor == 0 ? 'Ground floor' : (_lift ? 'Lift' : 'No lift'), style: TextStyle(color: c.text)),
                        ]),
                      ]),
                    ),
                  ]),
                ),
                if (_floor >= 2 && !_lift)
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(color: const Color(0xFFFFF7E6), borderRadius: BorderRadius.circular(8)),
                    child: Text('Floor $_floor without a lift: suppliers charge their upper-floor price.',
                        style: const TextStyle(fontSize: 12, height: 1.4, color: Color(0xFFB45309))),
                  ),
                _field('Building / society', _society, hint: 'e.g. Om Residency'),
                _field('Area / locality', _area, req: true, hint: 'e.g. Kaliyabid'),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: _field('City', _city, req: true)),
                  const SizedBox(width: 10),
                  Expanded(child: _field('Pincode', _pin, type: TextInputType.number, max: 6)),
                ]),
                _field('Nearby landmark (optional)', _landmark, hint: 'e.g. near Gaurishankar Garden'),
              ]),
            ),
            const Gap(14),
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _door,
                  onChanged: (v) => setState(() => _door = v),
                  title: Text('Leave jar at my door', style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
                  subtitle: const Muted('If you are not home, the jar is left at the door.', size: 12.5),
                ),
                const SizedBox(height: 6),
                const Text('Save address as', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  for (final (l, i) in const [('Home', Icons.home_outlined), ('Work', Icons.work_outline_rounded), ('Other', Icons.location_on_outlined)])
                    ChoiceChip(
                      avatar: Icon(i, size: 16, color: _label == l ? _blue : const Color(0xFF334155)),
                      label: Text(l),
                      selected: _label == l,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _label = l),
                    ),
                ]),
                if (_label == 'Other') ...[
                  const SizedBox(height: 10),
                  TextField(controller: _otherLabel, maxLength: 20, decoration: fieldDecoration(context, hint: 'e.g. Parents, Shop').copyWith(counterText: '')),
                ],
                if (!hasName) _field('Your name', _name, req: true),
              ]),
            ),
            if (_error != null) InfoBox(_error!, tone: Tone.danger, icon: Icons.error_outline_rounded),
          ]);
        }),
      ],
    );
  }
}

// =====================================================================
// 4. Saved addresses
// =====================================================================
class AddressesScreen extends ConsumerWidget {
  const AddressesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(addressesProvider);
    final ctl = ref.read(sessionProvider.notifier);
    return AppPage(
      title: 'Delivery address',
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), side: const BorderSide(color: _blue), foregroundColor: _blue),
              onPressed: () => context.push('/address'),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add new address', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SectionTitle('Saved addresses'),
            if (!async.hasValue)
              Padding(padding: const EdgeInsets.only(top: 30), child: async.hasError ? Muted('${async.error}') : const Center(child: CircularProgressIndicator()))
            else if (async.requireValue.isEmpty)
              const Muted('No saved address yet.')
            else
              for (final a in async.requireValue)
                AppCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  borderColor: a.b('isDefault') ? _blue : null,
                  onTap: a.b('isDefault')
                      ? null
                      : () async {
                          if (await ctl.act('POST', '/me/addresses/${a.s('id')}/select') != null) {
                            ref.invalidate(addressesProvider);
                            if (context.mounted) toast(context, 'Delivering to ${a.s('label')}');
                          }
                        },
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(10)),
                      child: Icon(
                          switch (a.s('label')) {
                            'Home' => Icons.home_outlined,
                            'Work' => Icons.work_outline_rounded,
                            _ => Icons.location_on_outlined,
                          },
                          size: 18,
                          color: c.text),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Flexible(child: Text(a.s('label'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text))),
                          if (a.b('isDefault')) ...[const SizedBox(width: 8), const Pill('Delivering here', tone: Tone.sky)],
                        ]),
                        const SizedBox(height: 3),
                        Muted('${a.s('text')}${a.i('floor') > 0 ? ' · floor ${a.i('floor')}${a.b('hasLift') ? ', lift' : ', no lift'}' : ''}', size: 13),
                        const SizedBox(height: 6),
                        if (a.b('needsPin'))
                          const Pill('Put this address on the map', tone: Tone.gold)
                        else if (a.i('suppliers') > 0)
                          Pill(a.i('suppliers') == 1 ? '1 supplier delivers here' : '${a.i('suppliers')} suppliers deliver here', tone: Tone.ok)
                        else
                          const Pill('No supplier yet: join waiting list', tone: Tone.gold),
                      ]),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'More',
                      onSelected: (v) async {
                        if (v == 'edit') {
                          context.push('/address/edit', extra: a);
                        } else if (v == 'remove') {
                          if (!await confirmSheet(context, title: 'Remove ${a.s('label')}?', body: a.s('text'), confirm: 'Remove', danger: true)) return;
                          try {
                            await Api.instance.post('/me/addresses/${a.s('id')}/remove');
                            ref.invalidate(addressesProvider);
                          } on ApiException catch (e) {
                            showAppMessage(e.message);
                          }
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'edit', child: Text('Edit')),
                        if (!a.b('isDefault')) const PopupMenuItem(value: 'remove', child: Text('Remove')),
                      ],
                    ),
                  ]),
                ),
            const Hint('Tap an address to deliver there. While a plan is running, deliveries stay at its address.'),
          ]);
        }),
      ],
    );
  }
}
