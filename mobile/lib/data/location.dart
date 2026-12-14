import 'package:geolocator/geolocator.dart';

import 'api.dart';

/// A point on the map with a readable address (from OpenStreetMap via our server).
class Place {
  const Place({
    required this.lat,
    required this.lng,
    this.label = '',
    this.full = '',
    this.street = '',
    this.area = '',
    this.city = '',
    this.state = '',
    this.pincode,
    this.fromGps = false,
  });
  final double lat, lng;
  final String label, full, street, area, city, state;
  final String? pincode;
  final bool fromGps;

  factory Place.fromJson(Map<String, dynamic> j, {bool fromGps = false}) => Place(
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        label: '${j['label'] ?? ''}',
        full: '${j['full'] ?? ''}',
        street: '${j['street'] ?? ''}',
        area: '${j['area'] ?? ''}',
        city: '${j['city'] ?? ''}',
        state: '${j['state'] ?? ''}',
        pincode: j['pincode'] as String?,
        fromGps: fromGps,
      );

  /// "Adajan, Surat 395009"
  String get areaLine => [
        [if (area.isNotEmpty) area, if (city.isNotEmpty && city != area) city].join(', '),
        if (pincode != null) pincode!,
      ].where((x) => x.isNotEmpty).join(' ');

  Place withAddress(Place other) => Place(
        lat: lat,
        lng: lng,
        label: other.label,
        full: other.full,
        street: other.street,
        area: other.area,
        city: other.city,
        state: other.state,
        pincode: other.pincode,
        fromGps: fromGps,
      );
}

/// An area where at least one delivery partner delivers.
class ServedArea {
  const ServedArea(this.name, this.city, this.lat, this.lng, this.radiusKm, this.partners);
  final String name, city;
  final double lat, lng, radiusKm;
  final int partners;
}

/// Reads the phone's GPS. Returns null and shows why if it can't.
Future<(double, double)?> currentLocation() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      showAppMessage('Turn on Location in your phone settings, then try again.');
      return null;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      showAppMessage('Location permission is off. You can search your address instead.');
      return null;
    }
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
    );
    return (p.latitude, p.longitude);
  } catch (_) {
    showAppMessage('Could not get your location. Go near a window, or search your address instead.');
    return null;
  }
}

/// Address for a point. Never throws: falls back to "Pinned location".
Future<Place> reverseGeocode(double lat, double lng) async {
  try {
    final j = await Api.instance.get('/geo/reverse?lat=$lat&lng=$lng', quiet: true) as Map<String, dynamic>;
    return Place.fromJson(j);
  } catch (_) {
    return Place(lat: lat, lng: lng, label: 'Pinned location');
  }
}

/// Address search (India), biased towards [near].
Future<List<Place>> searchAddress(String q, {double? nearLat, double? nearLng}) async {
  try {
    final near = nearLat == null ? '' : '&lat=$nearLat&lng=$nearLng';
    final rows = await Api.instance.get('/geo/search?q=${Uri.encodeQueryComponent(q)}$near', quiet: true) as List;
    return [for (final r in rows) Place.fromJson(r as Map<String, dynamic>)];
  } catch (_) {
    return const [];
  }
}

/// Areas that delivery partners have added (only these, nothing fixed in the app).
Future<List<ServedArea>> servedAreas() async {
  try {
    final rows = await Api.instance.get('/areas', quiet: true) as List;
    return [
      for (final r in rows)
        ServedArea('${r['name']}', '${r['city']}', (r['lat'] as num).toDouble(), (r['lng'] as num).toDouble(),
            (r['radiusKm'] as num).toDouble(), r['partners'] as int),
    ];
  } catch (_) {
    return const [];
  }
}

String kmText(double v) => v == v.roundToDouble() ? '${v.round()} km' : '${v.toStringAsFixed(1)} km';
