import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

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
  int _req = 0;

  LatLng? get _saved {
    final a = session.me?.m('address');
    final lat = a?.dOrNull('lat'), lng = a?.dOrNull('lng');
    return lat != null && lng != null ? LatLng(lat, lng) : null;
  }

  @override
  void initState() {
    super.initState();
    final s = _saved;
    if (s != null) _moved(s);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _moved(LatLng p) {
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

  @override
  Widget build(BuildContext context) {
    final place = _place;
    final title = place == null ? 'Move the map to your building' : (place.sOrNull('society') ?? place.sOrNull('road') ?? place.sOrNull('area') ?? 'This place');
    final sub = place == null ? 'The pin shows where the jars come.' : [place.sOrNull('area'), place.sOrNull('city'), place.sOrNull('pincode')].whereType<String>().join(', ');
    final partners = place?.i('partners') ?? 0;
    return Scaffold(
      body: Stack(children: [
        Positioned.fill(child: PinMap(controller: map, initial: _saved, onMoved: _moved, locateBottom: 270)),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 16, 0),
            child: Row(children: [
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
                      child: Row(children: [SizedBox(width: 18), Icon(Icons.search_rounded, color: C.muted), SizedBox(width: 10), Tr('Search area, street or society', style: TextStyle(color: C.muted, fontSize: 15.5))]),
                    ),
                  ),
                ),
              ),
            ]),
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
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  const Tr('Your jars come to', style: Tx.small),
                  const SizedBox(height: 2),
                  Tr(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Tx.d(24)),
                  if (sub.isNotEmpty) Tr(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Tx.bodyMuted),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 28,
                    child: _looking
                        ? const Align(alignment: Alignment.centerLeft, child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                        : place == null
                            ? const SizedBox()
                            : partners > 0
                                ? Align(alignment: Alignment.centerLeft, child: Tag(partners == 1 ? '1 partner delivers here' : '$partners partners deliver here', tone: Tone.leaf, icon: Icons.check_rounded))
                                : const Align(alignment: Alignment.centerLeft, child: Tag('No partner here yet. You can still save it.', tone: Tone.marigold)),
                  ),
                  const SizedBox(height: 12),
                  Btn('Confirm this place', onTap: _at == null || _looking ? null : () async => push(context, AddressDetails(at: _at!, place: place ?? {}, editing: widget.editing))),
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
  _PlaceSearch(this.near) : super(searchFieldLabel: 'Area, street or society');
  final LatLng? near;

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
    final q = Uri.encodeQueryComponent(query.trim());
    final at = near ?? suratCenter;
    return FutureBuilder<Json>(
      future: api.get('/geo/search?q=$q&lat=${at.latitude}&lng=${at.longitude}'),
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
              subtitle: Tr(r.s('subtitle'), maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () => close(context, r),
            ),
        ]);
      },
    );
  }
}

/// Step 2: flat, floor, lift, name. Also used to edit the details later.
class AddressDetails extends StatefulWidget {
  const AddressDetails({super.key, this.at, this.place = const {}, this.editing = false});
  final LatLng? at;
  final Json place;
  final bool editing;
  @override
  State<AddressDetails> createState() => _AddressDetailsState();
}

class _AddressDetailsState extends State<AddressDetails> {
  late final Json me = session.me ?? {};
  late final Json? addr = me.m('address');
  late final name = TextEditingController(text: me.m('user')?.s('name') ?? '');
  late final flat = TextEditingController(text: addr?.s('flat') ?? '');
  late final society = TextEditingController(text: widget.at != null ? (widget.place.sOrNull('society') ?? widget.place.s('road')) : (addr?.s('society') ?? ''));
  late final landmark = TextEditingController(text: addr?.s('landmark') ?? '');
  final manager = TextEditingController();
  late int floor = addr?.i('floor') ?? 0;
  late bool lift = addr?.b('hasLift') ?? false;
  final errors = <String, String>{};

  int get upperFrom => me.m('config')?.i('upperFrom', 2) ?? 2;

  Future<void> _save() async {
    errors.clear();
    if (name.text.trim().length < 2) errors['name'] = 'Enter your name';
    if (flat.text.trim().isEmpty) errors['flat'] = 'Enter your flat or house number';
    if (manager.text.trim().isNotEmpty && !validPhone(manager.text)) errors['manager'] = 'Enter a 10-digit mobile number, or leave it empty';
    setState(() {});
    if (errors.isNotEmpty) return;
    final at = widget.at;
    final body = <String, dynamic>{
      'name': name.text.trim(),
      'flat': flat.text.trim(),
      'landmark': landmark.text.trim(),
      'floor': floor,
      'hasLift': lift,
      if (at != null) ...{
        'lat': at.latitude,
        'lng': at.longitude,
        'society': society.text.trim(),
        'area': widget.place.sOrNull('area'),
        'city': widget.place.sOrNull('city'),
        'pincode': widget.place.sOrNull('pincode'),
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
      final field = switch (e.code) { 'name' => 'name', 'flat' => 'flat', 'not_manager' => 'manager', _ => '' };
      if (field.isNotEmpty) {
        setState(() => errors[field] = e.message);
      } else {
        toast(e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final placeLine = widget.at != null
        ? [widget.place.sOrNull('area'), widget.place.sOrNull('city'), widget.place.sOrNull('pincode')].whereType<String>().join(', ')
        : [addr?.sOrNull('area'), addr?.sOrNull('pincode')].whereType<String>().join(', ');
    final hasManager = me.m('manager') != null;
    return Screen(
      title: widget.editing ? 'Address details' : 'A few details',
      sub: placeLine,
      children: [
        if (!widget.editing || me.m('user')?.sOrNull('name') == null) Field(label: 'Your name', controller: name, required: true, hint: 'Full name', caps: TextCapitalization.words, error: errors['name']),
        Field(label: 'Flat or house number', controller: flat, required: true, hint: 'e.g. B-204', error: errors['flat']),
        if (widget.at != null) Field(label: 'Society or building', controller: society, hint: 'e.g. Om Residency', caps: TextCapitalization.words),
        Field(label: 'Landmark', controller: landmark, hint: 'Near…, opposite…', caps: TextCapitalization.sentences),
        Row(children: [
          const Expanded(child: Tr('Floor', style: Tx.strong)),
          Counter(value: floor, min: 0, max: 40, onChanged: (v) => setState(() => floor = v)),
        ]),
        if (floor == 0) const P('Ground floor'),
        SwitchRow(title: 'Building has a lift', sub: 'From floor $upperFrom without a lift, the upper-floor price applies.', value: lift, onChanged: (v) => setState(() => lift = v)),
        if (!hasManager) ...[
          PhoneField(controller: manager, label: 'JalLink team member who helped you', error: errors['manager'], help: 'Optional. Their mobile number, so they can help you later.'),
        ],
        if (widget.editing && session.me?.m('plan') != null) const Note('Floor and lift changes apply to the price from your next plan.'),
      ],
      bottom: Btn(widget.editing ? 'Save' : 'Save and continue', onTap: _save),
    );
  }
}
