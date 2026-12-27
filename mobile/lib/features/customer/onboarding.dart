import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show Distance, LatLng, LengthUnit;
import 'package:geolocator/geolocator.dart';

import '../../core/map.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/session.dart';
import '../start/start.dart';
import '../../core/i18n.dart';

/// Step 1: put the pin on the building. Also used to move home (when no plan runs).
class SetHome extends StatefulWidget {
  const SetHome({super.key, this.editing = false});
  final bool editing;
  @override
  State<SetHome> createState() => _SetHomeState();
}

class _SetHomeState extends State<SetHome> {
  final map = MapController();
  Timer? _debounce;
  LatLng? _at;
  Json? _place;
  bool _looking = false;
  bool _locating = false;
  int _req = 0;
  // A building picked from "Not your building?": its name wins over the map's answer until the map
  // is moved away from it.
  ({String name, LatLng at})? _picked;
  bool _joining = false, _joined = false;

  LatLng? get _saved {
    final a = session.me?.m('address');
    final lat = a?.dOrNull('lat'), lng = a?.dOrNull('lng');
    return lat != null && lng != null ? LatLng(lat, lng) : null;
  }

  @override
  void initState() {
    super.initState();
    // Close a keyboard left open by the login screen.
    FocusManager.instance.primaryFocus?.unfocus();
    final s = _saved;
    if (s != null) {
      _moved(s);
    } else {
      _locateIfAllowed();
    }
  }

  /// First time here: start at the person's location if they already allowed it (no prompt here;
  /// the button asks).
  Future<void> _locateIfAllowed() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) return;
      if (!await Geolocator.isLocationServiceEnabled()) return;
      if (mounted) await _useLocation();
    } catch (_) {}
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _moved(LatLng p) {
    final pk = _picked;
    if (pk != null && const Distance().as(LengthUnit.Meter, pk.at, p) > 20) _picked = null;
    _at = p;
    _debounce?.cancel();
    setState(() => _looking = true);
    _debounce = Timer(const Duration(milliseconds: 700), () => _lookup(p));
  }

  Future<void> _lookup(LatLng p) async {
    final my = ++_req;
    try {
      final r = await api.get('/geo/reverse?lat=${p.latitude}&lng=${p.longitude}');
      if (!mounted || my != _req) return;
      setState(() {
        _place = r;
        _looking = false;
      });
    } on ApiException {
      if (!mounted || my != _req) return;
      setState(() {
        _place = {};
        _looking = false;
      });
    }
  }

  Future<void> _search() async {
    final r = await showSearch<Json?>(context: context, delegate: _PlaceSearch(_at));
    if (r == null) return;
    final p = LatLng(r.dOrNull('lat') ?? 0, r.dOrNull('lng') ?? 0);
    map.move(p, 17);
    _moved(p);
  }

  void _pickBuilding(Json b) {
    final p = LatLng(b.dOrNull('lat') ?? 0, b.dOrNull('lng') ?? 0);
    setState(() => _picked = (name: b.s('name'), at: p));
    map.move(p, 18);
    _moved(p);
  }

  /// Outside the cities JalLink runs in: keep the pin and ask to be told when JalLink comes.
  Future<void> _joinWaitlist() async {
    final at = _at, place = _place;
    if (at == null || place == null) return;
    setState(() => _joining = true);
    try {
      await api.post('/waitlist', {
        'lat': at.latitude,
        'lng': at.longitude,
        'city': place.sOrNull('city'),
        'area': place.sOrNull('area'),
        'pincode': place.sOrNull('pincode'),
      });
      if (mounted) setState(() => _joined = true);
    } on ApiException catch (e) {
      toast(e.message);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  Future<void> _useLocation() async {
    setState(() => _locating = true);
    final p = await currentLocation();
    if (!mounted) return;
    setState(() => _locating = false);
    if (p == null) return;
    map.move(p, 17);
    _moved(p);
  }

  Widget _fact(String label, String? value) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: C.paper, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Tr(label, style: const TextStyle(fontSize: 12.5, color: C.muted)),
            Tr(value ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: value == null ? C.muted : C.ink)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final raw = _place;
    final picked = _picked;
    // The building picked by hand replaces the map's building name.
    final place = raw == null || picked == null ? raw : {...raw, 'society': picked.name, 'wing': ''};
    final title = place == null
        ? 'Move the map to your building'
        : (place.sOrNull('society') ?? place.sOrNull('locality') ?? place.sOrNull('road') ?? place.sOrNull('area') ?? 'This place');
    final line = place == null
        ? 'The pin shows where the jars come.'
        : [place.sOrNull('wing'), place.sOrNull('road'), place.sOrNull('area'), place.sOrNull('city')].whereType<String>().where((x) => x != title && !title.contains(x)).join(', ');
    final partners = place?.i('partners') ?? 0;
    final near = place?.strings('landmarks') ?? const <String>[];
    // Buildings around the pin other than the one shown, nearest first.
    final others = _looking || place == null ? const <Json>[] : place.l('buildings').where((b) => b.s('name').toLowerCase() != title.toLowerCase()).take(6).toList();
    final outside = !_looking && place != null && place['served'] == false;
    final cityName = place?.sOrNull('city') ?? tr('this city');
    final cities = place?.strings('cities') ?? const <String>[];
    final sheetHeight = outside ? 330.0 : (others.isEmpty ? 370.0 : 420.0);
    return Scaffold(
      // Full-screen map: the keyboard must never resize it (search opens its own page).
      resizeToAvoidBottomInset: false,
      body: Stack(children: [
        // The search bar and the sheet cover the top and bottom of the map: the pin sits in the middle
        // of what is left, and Google's logo stays visible.
        Positioned.fill(
          child: PinMap(
            controller: map,
            initial: _saved,
            onMoved: _moved,
            showLocate: false,
            pinLabel: 'Jars come here',
            padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 125, bottom: sheetHeight),
          ),
        ),
        // Positioned, so the Stack takes the whole screen (a plain child would size it to this bar).
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 16, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  if (Navigator.of(context).canPop())
                    Material(color: C.surface, shape: const CircleBorder(), elevation: 3, child: IconButton(tooltip: tr('Back'), onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back_rounded, color: C.ink))),
                  if (Navigator.of(context).canPop()) const SizedBox(width: 8),
                  Expanded(
                    child: Material(
                      color: C.surface,
                      elevation: 3,
                      shadowColor: C.ink.withValues(alpha: 0.3),
                      shape: const StadiumBorder(),
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: _search,
                        child: const SizedBox(
                          height: 52,
                          child: Row(children: [SizedBox(width: 18), Icon(Icons.search_rounded, color: C.muted), SizedBox(width: 10), Expanded(child: Tr('Search society, street or area', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: C.muted, fontSize: 15.5)))]),
                        ),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                Material(
                  color: C.teal,
                  elevation: 3,
                  shadowColor: C.ink.withValues(alpha: 0.3),
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: _locating ? null : _useLocation,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        _locating
                            ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.my_location_rounded, size: 18, color: Colors.white),
                        const SizedBox(width: 8),
                        const Tr('Use my current location', style: TextStyle(fontWeight: FontWeight.w600, color: Colors.white, fontSize: 14.5)),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            decoration: const BoxDecoration(color: C.surface, borderRadius: BorderRadius.vertical(top: Radius.circular(28)), boxShadow: [BoxShadow(blurRadius: 16, color: Color(0x2210302E))]),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: outside
                    ? [
                        // Outside the cities JalLink runs in: no address form, an honest answer and the waitlist.
                        Container(width: 44, height: 44, decoration: const BoxDecoration(color: C.marigoldTint, shape: BoxShape.circle), child: const Icon(Icons.schedule_rounded, color: C.marigoldDeep)),
                        const SizedBox(height: 10),
                        Tr('JalLink isn’t in {} yet'.replaceFirst('{}', cityName), style: Tx.d(23)),
                        const SizedBox(height: 4),
                        Tr(cities.isEmpty ? 'We deliver in a few cities right now.' : 'We deliver in {} right now. Tell us and we’ll message you when we start near you.'.replaceFirst('{}', cities.join(', ')), style: Tx.bodyMuted),
                        const SizedBox(height: 16),
                        if (_joined)
                          const Tag('Done. We’ll message you when JalLink starts here.', tone: Tone.leaf, icon: Icons.check_rounded)
                        else
                          Btn('Tell me when JalLink comes here', onTap: _joining ? null : _joinWaitlist),
                        const SizedBox(height: 8),
                        Center(
                          child: TextButton(
                            onPressed: _search,
                            child: Tr(cities.isEmpty ? 'Search another address' : 'Setting up for someone in {}? Search their address'.replaceFirst('{}', cities.first), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600, color: C.tealDeep)),
                          ),
                        ),
                      ]
                    : [
                  const Tr('Your jars come to', style: Tx.small),
                  const SizedBox(height: 2),
                  Tr(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Tx.d(24)),
                  if (line.isNotEmpty) Tr(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: Tx.bodyMuted),
                  if (others.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Tr('Not your building? Pick it', style: Tx.small),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 38,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: others.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          final b = others[i];
                          return ActionChip(
                            onPressed: () => _pickBuilding(b),
                            avatar: const Icon(Icons.apartment_rounded, size: 17, color: C.tealDeep),
                            label: Text('${b.s('name')} · ${b.i('distanceM')} m', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink)),
                            backgroundColor: C.paper,
                            side: const BorderSide(color: C.line),
                            shape: const StadiumBorder(),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(children: [
                    _fact('Area', place?.sOrNull('area')),
                    const SizedBox(width: 8),
                    _fact('Pincode', place?.sOrNull('pincode')),
                    const SizedBox(width: 8),
                    _fact('Near', near.isEmpty ? null : near.first.replaceFirst(RegExp(r'^(Beside|Near|Inside|Opposite|Behind|Down the road from|Around the corner from) '), '')),
                  ]),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 30,
                    child: _looking
                        ? const Align(alignment: Alignment.centerLeft, child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                        : place == null
                            ? const SizedBox()
                            : partners > 0
                                ? Align(alignment: Alignment.centerLeft, child: Tag(partners == 1 ? '1 partner delivers here' : '$partners partners deliver here', tone: Tone.leaf, icon: Icons.check_rounded))
                                : const Align(alignment: Alignment.centerLeft, child: Tag('No partner here yet. You can still save it.', tone: Tone.marigold)),
                  ),
                  const SizedBox(height: 12),
                  Btn('Confirm and add flat number', onTap: _at == null || _looking ? null : () async => push(context, AddressDetails(at: picked?.at ?? _at!, place: place ?? {}, editing: widget.editing))),
                  const SizedBox(height: 8),
                  const Center(child: Tr('Area or pincode not right? You can fix it on the next step.', textAlign: TextAlign.center, style: Tx.small)),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _PlaceSearch extends SearchDelegate<Json?> {
  _PlaceSearch(this.near) : super(searchFieldLabel: tr('Society, building, street or area'));
  final LatLng? near;
  // One search session: the typed letters and the final pick count as one search for the map service.
  final String session = '${DateTime.now().microsecondsSinceEpoch}';
  final _cache = <String, Future<Json>>{};
  bool _opening = false;

  Future<Json> _find(String q) => _cache.putIfAbsent(q, () async {
        // Wait a moment so a fast typist doesn't search every letter.
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (query.trim() != q) {
          _cache.remove(q);
          return const {'results': []};
        }
        final at = near ?? suratCenter;
        return api.get('/geo/search?q=${Uri.encodeQueryComponent(q)}&lat=${at.latitude}&lng=${at.longitude}&session=$session');
      });

  Future<void> _pick(BuildContext context, Json r) async {
    if (r.dOrNull('lat') != null) return close(context, r);
    if (_opening) return;
    _opening = true;
    try {
      final at = await api.get('/geo/place?id=${Uri.encodeQueryComponent(r.s('placeId'))}&session=$session');
      if (context.mounted) close(context, {...r, ...at});
    } on ApiException catch (e) {
      toast(e.message);
    } finally {
      _opening = false;
    }
  }

  @override
  List<Widget>? buildActions(BuildContext context) => [if (query.isNotEmpty) IconButton(tooltip: tr('Clear'), icon: const Icon(Icons.close_rounded), onPressed: () => query = '')];

  @override
  Widget? buildLeading(BuildContext context) => IconButton(tooltip: tr('Back'), icon: const Icon(Icons.arrow_back_rounded), onPressed: () => close(context, null));

  @override
  Widget buildSuggestions(BuildContext context) => query.trim().length < 3
      ? const Padding(padding: EdgeInsets.all(24), child: P('Type at least 3 letters, like “Adajan” or your society name.'))
      : buildResults(context);

  @override
  Widget buildResults(BuildContext context) {
    final q = query.trim();
    if (q.length < 3) return buildSuggestions(context);
    return FutureBuilder<Json>(
      future: _find(q),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
        if (snap.hasError) return Padding(padding: const EdgeInsets.all(24), child: P('${snap.error}'));
        final list = snap.data!.l('results');
        if (list.isEmpty) return Padding(padding: const EdgeInsets.all(24), child: P(snap.data!.s('error', 'Nothing found. Try a nearby landmark, or move the map instead.')));
        return ListView(children: [
          for (final r in list)
            ListTile(
              leading: const Icon(Icons.place_outlined, color: C.teal),
              title: Tr(r.s('title'), style: Tx.strong),
              subtitle: r.sOrNull('subtitle') == null ? null : Tr(r.s('subtitle'), maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () => _pick(context, r),
            ),
        ]);
      },
    );
  }
}

/// Step 2: the full address, filled from the map where it can be, over a strip of the map.
/// Also used to edit the details later.
class AddressDetails extends StatefulWidget {
  const AddressDetails({super.key, this.at, this.place = const {}, this.editing = false});
  final LatLng? at;
  final Json place;
  final bool editing;
  @override
  State<AddressDetails> createState() => _AddressDetailsState();
}

final _pincodeRe = RegExp(r'^[1-9]\d{5}$');

class _AddressDetailsState extends State<AddressDetails> {
  late final Json me = session.me ?? {};
  late final Json? addr = me.m('address');
  late final bool fresh = widget.at != null; // a new pin from the map
  // With a plan running the locality can't change here (moving goes through support).
  late final bool locked = !fresh && (me.m('plan') != null || me.m('request') != null);
  Json get place => widget.place;
  String? _from(String key) => fresh ? (place.sOrNull(key) ?? addr?.sOrNull(key)) : addr?.sOrNull(key);

  late final LatLng? point = widget.at ?? (addr?.dOrNull('lat') != null ? LatLng(addr!.dOrNull('lat')!, addr!.dOrNull('lng')!) : null);
  late final name = TextEditingController(text: me.m('user')?.s('name') ?? '');
  // A block or wing from the map ("Block-B") starts the flat number; the person adds the rest.
  late final flat = (() {
    final saved = addr?.s('flat') ?? '';
    final wing = fresh ? place.sOrNull('wing') : null;
    final text = saved.isEmpty && wing != null ? '$wing, ' : saved;
    return TextEditingController.fromValue(TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)));
  })();
  late final society = TextEditingController(text: _from('society') ?? '');
  late final road = TextEditingController(text: _from('road') ?? '');
  late String area = _from('area') ?? '';
  late final pincode = TextEditingController(text: _from('pincode') ?? '');
  late final List<String> nearby = place.strings('landmarks');
  late final landmark = TextEditingController(text: addr?.sOrNull('landmark') ?? (fresh && nearby.isNotEmpty ? nearby.first : ''));
  late final note = TextEditingController(text: addr?.s('deliveryNote') ?? '');
  late final String city = _from('city') ?? 'Surat';
  late final String? mapPincode = fresh ? place.sOrNull('pincode') : null;
  final manager = TextEditingController();
  late int floor = addr?.i('floor') ?? 0;
  late bool lift = addr?.b('hasLift') ?? false;
  final errors = <String, String>{};

  int get upperFrom => me.m('config')?.i('upperFrom', 2) ?? 2;
  bool get askName => !widget.editing || me.m('user')?.sOrNull('name') == null;

  @override
  void initState() {
    super.initState();
    for (final c in [flat, society, road, pincode]) {
      c.addListener(_refresh);
    }
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    for (final c in [name, flat, society, road, pincode, landmark, note, manager]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickArea() async {
    final p = point;
    if (p == null || locked) return;
    final r = await pickArea(context, at: p, current: area, fromPin: fresh ? place.sOrNull('area') : null, pincode: pincode.text.trim());
    if (r != null && mounted) {
      setState(() {
        area = r;
        errors.remove('area');
      });
    }
  }

  Future<void> _save() async {
    errors.clear();
    if (askName && name.text.trim().length < 2) errors['name'] = 'Enter your name';
    if (flat.text.trim().isEmpty) errors['flat'] = 'Enter your flat or house number';
    if (!locked) {
      if (area.trim().length < 2) errors['area'] = 'Choose your area';
      if (!_pincodeRe.hasMatch(pincode.text.trim())) errors['pincode'] = 'Enter a 6-digit pincode';
    }
    if (manager.text.trim().isNotEmpty && !validPhone(manager.text)) errors['manager'] = 'Enter a 10-digit mobile number, or leave it empty';
    setState(() {});
    if (errors.isNotEmpty) {
      toast(errors.values.first);
      return;
    }
    final at = widget.at;
    final body = <String, dynamic>{
      if (askName) 'name': name.text.trim(),
      'flat': flat.text.trim(),
      'landmark': landmark.text.trim(),
      'deliveryNote': note.text.trim(),
      'floor': floor,
      'hasLift': lift,
      if (at != null) ...{'lat': at.latitude, 'lng': at.longitude},
      if (!locked) ...{
        'society': society.text.trim(),
        'road': road.text.trim(),
        'area': area.trim(),
        'pincode': pincode.text.trim(),
        'city': city,
      },
      if (manager.text.trim().isNotEmpty) 'managerPhone': manager.text.trim(),
    };
    try {
      await api.put('/me/address', body);
      if (widget.editing) {
        await session.refresh();
        if (!mounted) return;
        toast('Address saved.');
        Navigator.of(context).popUntil((r) => r.isFirst);
      } else {
        await enter();
      }
    } on ApiException catch (e) {
      final field = switch (e.code) { 'name' => 'name', 'flat' => 'flat', 'area' => 'area', 'pincode' => 'pincode', 'not_manager' => 'manager', _ => '' };
      if (field.isNotEmpty) setState(() => errors[field] = e.message);
      toast(e.message);
    }
  }

  void _change() {
    if (fresh) {
      Navigator.pop(context);
    } else if (!locked) {
      push(context, const SetHome(editing: true));
    }
  }

  Widget _section(String title, {String? aside}) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: Tr(title, style: Tx.title)),
          if (aside != null) Tr(aside, style: Tx.small),
        ]),
      );

  Widget _box({required Widget child}) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.line, width: 1.5)),
        child: child,
      );

  Widget _fieldBox({required String label, required String value, bool required = false, String? error, VoidCallback? onTap, IconData? icon}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Tr(required ? '${tr(label)} *' : label, style: Tx.label),
        const SizedBox(height: 6),
        Material(
          color: onTap == null ? C.paper : C.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: error != null ? C.red : C.line, width: 1.5)),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox(
              height: 56,
              child: Row(children: [
                const SizedBox(width: 16),
                Expanded(child: Tr(value.isEmpty ? tr('Choose') : value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16.5, color: value.isEmpty ? C.muted : C.ink))),
                if (icon != null) Icon(icon, color: C.muted, size: 20),
                const SizedBox(width: 12),
              ]),
            ),
          ),
        ),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 6, left: 4), child: Tr(error, style: const TextStyle(color: C.redText, fontSize: 13.5))),
      ]);

  String get _preview {
    final f = flat.text.trim();
    final parts = [
      f.isEmpty ? tr('[Flat no.]') : f,
      society.text.trim(),
      road.text.trim(),
      area.trim(),
      [city, pincode.text.trim()].where((x) => x.isNotEmpty).join(' '),
    ].where((x) => x.isNotEmpty).toList();
    final fl = floor == 0 ? tr('Ground floor') : tr('Floor $floor');
    return '${parts.join(', ')} · $fl${lift ? ', ${tr('lift')}' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final p = point;
    final partners = fresh ? place.iOrNull('partners') : null;
    final top = MediaQuery.of(context).padding.top;
    final headTitle = society.text.trim().isNotEmpty ? society.text.trim() : (road.text.trim().isNotEmpty ? road.text.trim() : (area.isNotEmpty ? area : tr('Your map pin')));
    final headSub = [area, [city, pincode.text.trim()].where((x) => x.isNotEmpty).join(' ')].where((x) => x.isNotEmpty && x != headTitle).join(', ');
    final pinMismatch = mapPincode != null && _pincodeRe.hasMatch(pincode.text.trim()) && pincode.text.trim() != mapPincode;
    final hasManager = me.m('manager') != null;

    final form = <Widget>[
      // Where the pin is, with a way back to the map.
      Box(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        radius: 18,
        child: Row(children: [
          Container(width: 40, height: 40, decoration: const BoxDecoration(color: C.tealTint, shape: BoxShape.circle), child: const Icon(Icons.place_outlined, color: C.tealDeep, size: 21)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Tr(headTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: Tx.strong),
              if (headSub.isNotEmpty) Tr(headSub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Tx.small),
            ]),
          ),
          if (fresh || !locked)
            OutlinedButton(
              onPressed: _change,
              style: OutlinedButton.styleFrom(foregroundColor: C.ink, side: const BorderSide(color: C.ink, width: 1.5), shape: const StadiumBorder(), minimumSize: const Size(0, 42)),
              child: Tr(fresh ? 'Change' : 'Move pin', style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      Tr(widget.editing ? 'Address details' : 'Complete your address', style: Tx.d(26)),
      Tr(fresh ? 'We filled what the map knows. Add your flat number and check the rest.' : 'Partners use this to reach your door.', style: Tx.bodyMuted),

      _section('Your home'),
      Field(label: 'Flat or house number', controller: flat, required: true, hint: 'e.g. B-204', error: errors['flat'], autofocus: fresh && flat.text.isEmpty),
      if (locked)
        _fieldBox(label: 'Society or building', value: society.text)
      else
        Field(label: 'Society or building', controller: society, hint: 'e.g. Om Residency', caps: TextCapitalization.words),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: _box(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Tr('Floor', style: Tx.small),
              const SizedBox(height: 6),
              Row(children: [
                RoundBtn(Icons.remove_rounded, label: 'One floor down', size: 38, onTap: floor > 0 ? () => setState(() => floor--) : null),
                Expanded(child: Tr(floor == 0 ? 'Ground' : '$floor', textAlign: TextAlign.center, style: Tx.d(floor == 0 ? 17 : 22))),
                RoundBtn(Icons.add_rounded, label: 'One floor up', filled: true, size: 38, onTap: floor < 40 ? () => setState(() => floor++) : null),
              ]),
            ]),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _box(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Tr('Lift in building', style: Tx.small),
              const SizedBox(height: 6),
              Seg<bool>(options: const [(true, 'Yes'), (false, 'No')], value: lift, onChanged: (v) => setState(() => lift = v)),
            ]),
          ),
        ),
      ]),
      if (floor >= upperFrom && !lift) const P('No lift from this floor, so the upper-floor price applies.', size: 13.5),

      _section('Locality', aside: locked ? null : (fresh ? 'Filled from the map, edit if wrong' : null)),
      if (locked) ...[
        _fieldBox(label: 'Street or road', value: road.text),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _fieldBox(label: 'Area', value: area)),
          const SizedBox(width: 10),
          Expanded(child: _fieldBox(label: 'Pincode', value: pincode.text)),
        ]),
        const Note('You have a plan running, so the locality can’t change here. Moving home? Account › My address › Tell JalLink I’m moving.'),
      ] else ...[
        Field(label: 'Street or road', controller: road, hint: 'e.g. Palanpur Patiya Road', caps: TextCapitalization.words),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _fieldBox(label: 'Area', value: area, required: true, error: errors['area'], onTap: p == null ? null : _pickArea, icon: Icons.expand_more_rounded)),
          const SizedBox(width: 10),
          Expanded(
            child: Field(
              label: 'Pincode',
              controller: pincode,
              required: true,
              hint: '395009',
              keyboard: TextInputType.number,
              maxLength: 6,
              formatters: [FilteringTextInputFormatter.digitsOnly],
              error: errors['pincode'],
              onChanged: (_) => errors.remove('pincode'),
            ),
          ),
        ]),
        if (pinMismatch) Note('The map shows $mapPincode for this pin. Check the pincode before saving.', tone: Tone.marigold),
      ],
      Field(label: 'Landmark', controller: landmark, hint: 'Near…, opposite…', caps: TextCapitalization.sentences),
      if (nearby.isNotEmpty) ...[
        const Tr('Nearby, tap to use', style: Tx.small),
        Pills<String>(
          options: [for (final n in nearby) (n, n)],
          selected: {for (final n in nearby) if (landmark.text.trim() == n) n},
          onTap: (n) => setState(() => landmark.text = n),
        ),
      ],
      _box(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Tr('City', style: Tx.small),
              Tr(city, style: Tx.strong),
            ]),
          ),
          const Icon(Icons.lock_outline_rounded, size: 18, color: C.muted),
        ]),
      ),

      _section('About you'),
      if (askName) Field(label: 'Your name', controller: name, required: true, hint: 'Full name', caps: TextCapitalization.words, error: errors['name']),
      Field(label: 'Note for the delivery partner', controller: note, hint: 'e.g. Call at the gate', caps: TextCapitalization.sentences, maxLength: 120),
      if (!hasManager && !widget.editing)
        PhoneField(controller: manager, label: 'JalLink team member who helped you', error: errors['manager'], help: 'Optional. Their mobile number, so they can help you later.'),
      if (widget.editing && me.m('plan') != null) const Note('Floor and lift changes apply to the price from your next plan.'),
    ];

    return Scaffold(
      backgroundColor: C.paper,
      body: Stack(children: [
        if (p != null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 250 + top,
            child: IgnorePointer(child: StaticMap(point: p, height: 250 + top, zoom: 17, radius: 0)),
          ),
        Positioned.fill(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(top: (p != null ? 200 : 60) + top),
            child: Container(
              constraints: BoxConstraints(minHeight: MediaQuery.of(context).size.height - 200 - top),
              decoration: const BoxDecoration(color: C.paper, borderRadius: BorderRadius.vertical(top: Radius.circular(28)), boxShadow: [BoxShadow(blurRadius: 16, color: Color(0x2210302E))]),
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(child: Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(2)))),
                for (var i = 0; i < form.length; i++) ...[if (i > 0) const SizedBox(height: 12), form[i]],
              ]),
            ),
          ),
        ),
        Positioned(
          top: top + 10,
          left: 12,
          right: 12,
          child: Row(children: [
            Material(color: C.surface, shape: const CircleBorder(), elevation: 3, child: IconButton(tooltip: tr('Back'), onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back_rounded, color: C.ink))),
            const Spacer(),
            if (partners != null)
              Material(
                color: C.surface,
                elevation: 3,
                shape: const StadiumBorder(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(partners > 0 ? Icons.check_rounded : Icons.schedule_rounded, size: 16, color: partners > 0 ? C.leafText : C.marigoldDeep),
                    const SizedBox(width: 5),
                    Tr(partners == 0 ? 'No partner here yet' : (partners == 1 ? '1 partner delivers here' : '$partners partners deliver here'),
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: partners > 0 ? C.leafText : C.marigoldDeep)),
                  ]),
                ),
              ),
          ]),
        ),
      ]),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(color: C.surface, border: Border(top: BorderSide(color: C.line))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.place_outlined, size: 18, color: C.teal)),
                const SizedBox(width: 8),
                Expanded(child: Tr(_preview, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: C.ink, height: 1.35))),
              ]),
              const SizedBox(height: 10),
              Btn(widget.editing ? 'Save' : 'Save address', onTap: _save),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet to choose the area: the map's answer, named places nearby and areas partners serve,
/// each with how many partners deliver there. The person can also type an area that isn't listed.
Future<String?> pickArea(BuildContext context, {required LatLng at, required String current, String? fromPin, String pincode = ''}) {
  final q = Uri(queryParameters: {'lat': '${at.latitude}', 'lng': '${at.longitude}', if (fromPin != null) 'area': fromPin, if (pincode.isNotEmpty) 'pincode': pincode}).query;
  final future = api.get('/geo/areas?$q');
  final typed = TextEditingController();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.78,
        child: StatefulBuilder(
          builder: (ctx, setSheet) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Tr('Choose your area', style: Tx.d(22)),
              const SizedBox(height: 12),
              TextField(
                controller: typed,
                autofocus: false,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setSheet(() {}),
                style: const TextStyle(fontSize: 16.5, color: C.ink),
                decoration: InputDecoration(hintText: tr('Type your area'), prefixIcon: const Icon(Icons.search_rounded, color: C.muted)),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: FutureBuilder<Json>(
                  future: future,
                  builder: (ctx, snap) {
                    final t = typed.text.trim();
                    final all = snap.data?.l('areas') ?? const <Json>[];
                    final list = t.isEmpty ? all : all.where((a) => a.s('name').toLowerCase().contains(t.toLowerCase())).toList();
                    final exact = all.any((a) => a.s('name').toLowerCase() == t.toLowerCase());
                    return ListView(children: [
                      if (snap.connectionState != ConnectionState.done) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
                      for (final a in list) _areaRow(ctx, a, current),
                      if (t.length >= 2 && !exact)
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                          leading: const Icon(Icons.add_location_alt_outlined, color: C.teal),
                          title: Tr('Use “$t”', style: Tx.strong),
                          subtitle: const Tr('Saved as you typed it. A team member checks new areas.', style: Tx.small),
                          onTap: () => Navigator.pop(ctx, t),
                        ),
                      if (snap.connectionState == ConnectionState.done && all.isEmpty && t.length < 2)
                        const Padding(padding: EdgeInsets.all(16), child: P('No areas found near this pin. Type your area above.')),
                    ]);
                  },
                ),
              ),
            ]),
          ),
        ),
      ),
    ),
  );
}

Widget _areaRow(BuildContext ctx, Json a, String current) {
  final name = a.s('name');
  final n = a.i('partners');
  final picked = name.toLowerCase() == current.trim().toLowerCase();
  final sub = switch (a.s('source')) { 'pin' => 'From your map pin', 'learned' => 'Chosen by people nearby', 'near' => 'Your pin is in this area', _ => 'Partners deliver in this area' };
  return Material(
    color: C.surface,
    child: InkWell(
      onTap: () => Navigator.pop(ctx, name),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
        child: Row(children: [
          Icon(picked ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: picked ? C.ink : C.line, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Tr(name, style: TextStyle(fontSize: 16, fontWeight: picked ? FontWeight.w700 : FontWeight.w600, color: C.ink)),
              Tr(sub, style: Tx.small),
            ]),
          ),
          Tag(n == 0 ? 'No partner yet' : (n == 1 ? '1 partner' : '$n partners'), tone: n == 0 ? Tone.marigold : Tone.leaf),
        ]),
      ),
    ),
  );
}
