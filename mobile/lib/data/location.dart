import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../core/theme.dart';
import 'api.dart';

/// A place on the map with a readable name.
class PickedPlace {
  const PickedPlace(this.lat, this.lng, this.label, {this.fromGps = false});
  final double lat, lng;
  final String label;
  final bool fromGps;
}

/// Known areas, used when the phone can't give a GPS fix (or for testing from elsewhere).
/// Coordinates are approximate centres of each locality.
const knownAreas = <(String, double, double)>[
  ('Waghawadi Road, Bhavnagar', 21.7598, 72.1495),
  ('Kalanala, Bhavnagar', 21.7700, 72.1420),
  ('Vidyanagar, Bhavnagar', 21.7560, 72.1450),
  ('Ghogha Circle, Bhavnagar', 21.7650, 72.1530),
  ('Sardarnagar, Bhavnagar', 21.7520, 72.1380),
  ('Krishnanagar, Bhavnagar', 21.7690, 72.1480),
  ('Subhashnagar, Bhavnagar', 21.7740, 72.1350),
  ('Chitra, Bhavnagar', 21.7900, 72.1100),
  ('Akwada, Bhavnagar', 21.7400, 72.1600),
  ('Sihor', 21.7100, 71.9600),
];

/// Reads the phone's current location. Returns null and shows why if it can't.
Future<PickedPlace?> currentLocation() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      showAppMessage('Turn on Location in your phone settings, then try again.');
      return null;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      showAppMessage('Location permission is off. You can choose your area from the list instead.');
      return null;
    }
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
    );
    return PickedPlace(p.latitude, p.longitude, 'Current location', fromGps: true);
  } catch (_) {
    showAppMessage('Could not get your location. Go near a window or choose your area from the list.');
    return null;
  }
}

/// Bottom sheet listing [knownAreas].
Future<PickedPlace?> pickKnownArea(BuildContext context) => showModalBottomSheet<PickedPlace>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => Theme(
        data: AppTheme.light,
        child: SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .7),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(8, 0, 8, 16), children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text('Choose your area', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              for (final a in knownAreas)
                ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(a.$1),
                  onTap: () => Navigator.pop(ctx, PickedPlace(a.$2, a.$3, a.$1)),
                ),
            ]),
          ),
        ),
      ),
    );

String coordsText(double lat, double lng) => '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
