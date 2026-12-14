import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/theme.dart';
import '../../data/location.dart';

/// Full-screen map with a fixed pin in the middle. Move the map to put the pin on the building.
/// Shows the readable address under the pin and lets the user search for an address.
/// Returns the chosen [Place], or null if closed.
Future<Place?> pickOnMap(
  BuildContext context, {
  required String title,
  Place? start,
  bool searchFirst = false,
  double? radiusKm,
  List<ServedArea> suggestions = const [],
  String confirmLabel = 'Confirm this location',
}) =>
    Navigator.of(context).push<Place>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _MapPicker(title: title, start: start, searchFirst: searchFirst, radiusKm: radiusKm, suggestions: suggestions, confirmLabel: confirmLabel),
    ));

class _MapPicker extends StatefulWidget {
  const _MapPicker({required this.title, this.start, required this.searchFirst, this.radiusKm, required this.suggestions, required this.confirmLabel});
  final String title, confirmLabel;
  final Place? start;
  final bool searchFirst;
  final double? radiusKm;
  final List<ServedArea> suggestions;
  @override
  State<_MapPicker> createState() => _MapPickerState();
}

class _MapPickerState extends State<_MapPicker> {
  final _map = MapController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  Timer? _debounce, _searchDebounce;
  late LatLng _center;
  Place? _place; // address for _center
  bool _looking = false, _locating = false, _searching = false, _mapReady = false;
  List<Place> _results = const [];
  int _lookupSeq = 0;

  @override
  void initState() {
    super.initState();
    final s = widget.start;
    // No start point: centre of India until GPS or a search moves the map.
    _center = s != null ? LatLng(s.lat, s.lng) : const LatLng(22.5, 78.9);
    if (s != null) {
      if (s.label.isNotEmpty && s.label != 'Pinned location') {
        _place = s;
      } else {
        _lookup();
      }
    }
    if (widget.searchFirst) WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocus.requestFocus());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchDebounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final seq = ++_lookupSeq;
    setState(() => _looking = true);
    final p = await reverseGeocode(_center.latitude, _center.longitude);
    if (!mounted || seq != _lookupSeq) return;
    setState(() {
      _looking = false;
      _place = Place(lat: _center.latitude, lng: _center.longitude, fromGps: false).withAddress(p);
    });
  }

  void _moved(MapCamera cam, bool hasGesture) {
    _center = cam.center;
    if (!hasGesture) return;
    _debounce?.cancel();
    setState(() => _place = null);
    _debounce = Timer(const Duration(milliseconds: 700), _lookup);
  }

  void _goTo(LatLng p, {double zoom = 17}) {
    _center = p;
    if (_mapReady) _map.move(p, zoom);
    _lookup();
  }

  Future<void> _myLocation() async {
    setState(() => _locating = true);
    final g = await currentLocation();
    if (!mounted) return;
    setState(() => _locating = false);
    if (g != null) _goTo(LatLng(g.$1, g.$2));
  }

  void _onSearch(String q) {
    _searchDebounce?.cancel();
    if (q.trim().length < 3) {
      setState(() => _results = const []);
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 600), () async {
      setState(() => _searching = true);
      final r = await searchAddress(q.trim(), nearLat: widget.start?.lat, nearLng: widget.start?.lng);
      if (!mounted) return;
      setState(() {
        _searching = false;
        _results = r;
      });
    });
  }

  void _pickResult(Place p) {
    _searchFocus.unfocus();
    setState(() {
      _results = const [];
      _search.clear();
    });
    _goTo(LatLng(p.lat, p.lng));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final showList = _searchFocus.hasFocus && (_results.isNotEmpty || _search.text.trim().length < 3 && widget.suggestions.isNotEmpty);
    return Theme(
      data: AppTheme.light,
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Stack(children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _center,
              initialZoom: widget.start != null ? 16.5 : 4.5,
              onPositionChanged: _moved,
              onMapReady: () => _mapReady = true,
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            ),
            children: [
              TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'in.jallink.jallink'),
              if (widget.radiusKm != null)
                CircleLayer(circles: [
                  CircleMarker(
                    point: _center,
                    radius: widget.radiusKm! * 1000,
                    useRadiusInMeter: true,
                    color: const Color(0x2216A34A),
                    borderColor: const Color(0xFF16A34A),
                    borderStrokeWidth: 2,
                  ),
                ]),
            ],
          ),
          // Fixed pin in the middle of the map.
          IgnorePointer(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 44),
                child: Icon(Icons.location_on_rounded, size: 48, color: c.primary, shadows: const [Shadow(blurRadius: 6, color: Colors.black38)]),
              ),
            ),
          ),
          // Search box + results.
          Positioned(
            left: 12,
            right: 12,
            top: 12,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(14),
              color: Colors.white,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                  controller: _search,
                  focusNode: _searchFocus,
                  onChanged: (v) {
                    setState(() {});
                    _onSearch(v);
                  },
                  onTap: () => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search society, street or area',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _searching
                        ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                        : (_search.text.isEmpty
                            ? null
                            : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() {
                                  _search.clear();
                                  _results = const [];
                                }))),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
                if (showList)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 300),
                    child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
                      if (_results.isEmpty && widget.suggestions.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                          child: Text('AREAS WHERE JALLINK DELIVERS', style: TextStyle(fontSize: 11.5, letterSpacing: .5, color: c.muted, fontWeight: FontWeight.w700)),
                        ),
                        for (final a in widget.suggestions)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.local_shipping_outlined),
                            title: Text([a.name, if (a.city.isNotEmpty && a.city != a.name) a.city].join(', ')),
                            subtitle: Text('${a.partners} delivery partner${a.partners == 1 ? '' : 's'}'),
                            onTap: () {
                              _searchFocus.unfocus();
                              _goTo(LatLng(a.lat, a.lng), zoom: 15);
                            },
                          ),
                      ],
                      for (final r in _results)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.place_outlined),
                          title: Text(r.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(r.full, maxLines: 2, overflow: TextOverflow.ellipsis),
                          onTap: () => _pickResult(r),
                        ),
                    ]),
                  ),
              ]),
            ),
          ),
          // My location button.
          Positioned(
            right: 16,
            bottom: 196,
            child: FloatingActionButton.small(
              heroTag: 'gps',
              backgroundColor: Colors.white,
              onPressed: _locating ? null : _myLocation,
              child: _locating ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(Icons.my_location_rounded, color: c.primary),
            ),
          ),
          // Address card + confirm.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(22)), boxShadow: [BoxShadow(blurRadius: 12, color: Colors.black26)]),
              child: SafeArea(
                top: false,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Icon(Icons.location_on_rounded, color: c.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _looking || _place == null ? (widget.start == null && _place == null && !_looking ? 'Move the map or search to place the pin' : 'Finding address…') : _place!.label,
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.text),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                    _place?.full.isNotEmpty == true ? _place!.full : 'Drag the map so the pin sits on the right building.',
                    style: TextStyle(color: c.muted, fontSize: 13.5, height: 1.35),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text('Map © OpenStreetMap contributors', style: TextStyle(color: c.muted, fontSize: 10.5)),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: _place == null || _looking ? null : () => Navigator.pop(context, _place),
                    child: Text(widget.confirmLabel),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
