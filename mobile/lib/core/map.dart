import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../data/api.dart';

/// Map tiles. Testing: OpenStreetMap's free tiles (fine for a small closed test,
/// not for a public launch). Before launch switch this one line to Google Maps or a
/// paid tile service.
const mapTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const mapAttribution = '© OpenStreetMap contributors';

/// Whole of India, used until the person taps "Use my location" or moves the map.
const indiaCenter = LatLng(22.5, 79.0);

/// Asks for location only when the person taps the button (foreground, while using the app).
Future<LatLng?> currentLocation() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      showAppMessage('Turn on location in your phone settings, or move the map to your building.');
      return null;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      showAppMessage('No problem: move the map so the pin sits on your building.');
      return null;
    }
    final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)));
    return LatLng(p.latitude, p.longitude);
  } catch (_) {
    showAppMessage('Could not get your location. Move the map so the pin sits on your building.');
    return null;
  }
}

/// A delivery zone drawn on the map.
class ZoneCircle {
  const ZoneCircle(this.center, this.radiusM, {this.color = const Color(0xFF1F63E6), this.label});
  final LatLng center;
  final double radiusM;
  final Color color;
  final String? label;
}

/// Map with a fixed pin in the middle: the person moves the map under the pin.
/// Read the chosen point with [PinMapController.center].
class PinMapController {
  final map = MapController();
  LatLng? _last;
  LatLng get center {
    try {
      return map.camera.center;
    } catch (_) {
      return _last ?? indiaCenter;
    }
  }
}

class PinMap extends StatefulWidget {
  const PinMap({
    super.key,
    required this.controller,
    this.initial,
    this.zones = const [],
    this.previewRadiusM,
    this.dots = const [],
    this.height = 300,
    this.onMoved,
    this.showPin = true,
  });
  final PinMapController controller;
  final LatLng? initial;
  final List<ZoneCircle> zones;
  /// Draws a circle of this radius around the pin (zone editor).
  final double? previewRadiusM;
  /// Small dots, e.g. customers waiting outside the supplier's zones.
  final List<(LatLng, int)> dots;
  final double height;
  final ValueChanged<LatLng>? onMoved;
  final bool showPin;

  @override
  State<PinMap> createState() => _PinMapState();
}

class _PinMapState extends State<PinMap> {
  late LatLng _center = widget.initial ?? indiaCenter;
  bool _locating = false;

  Future<void> _locate() async {
    setState(() => _locating = true);
    final p = await currentLocation();
    if (!mounted) return;
    setState(() => _locating = false);
    if (p != null) {
      widget.controller.map.move(p, 17);
      setState(() => _center = p);
      widget.onMoved?.call(p);
    }
  }

  @override
  Widget build(BuildContext context) {
    final circles = [
      for (final z in widget.zones)
        CircleMarker(point: z.center, radius: z.radiusM, useRadiusInMeter: true, color: z.color.withValues(alpha: 0.12), borderColor: z.color, borderStrokeWidth: 2),
      if (widget.previewRadiusM != null)
        CircleMarker(point: _center, radius: widget.previewRadiusM!, useRadiusInMeter: true, color: const Color(0x3322C7F0), borderColor: const Color(0xFF0EA5E9), borderStrokeWidth: 2.5),
    ];
    return SizedBox(
      height: widget.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(children: [
          FlutterMap(
            mapController: widget.controller.map,
            options: MapOptions(
              initialCenter: _center,
              initialZoom: widget.initial == null ? 5 : 16,
              minZoom: 4,
              maxZoom: 19,
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
              onPositionChanged: (camera, hasGesture) {
                widget.controller._last = camera.center;
                if (widget.previewRadiusM != null || widget.onMoved != null) {
                  final c = camera.center;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    setState(() => _center = c);
                    widget.onMoved?.call(c);
                  });
                }
              },
            ),
            children: [
              TileLayer(urlTemplate: mapTileUrl, userAgentPackageName: 'in.jallink.jallink', maxZoom: 19),
              if (circles.isNotEmpty) CircleLayer(circles: circles),
              if (widget.dots.isNotEmpty)
                MarkerLayer(markers: [
                  for (final (p, n) in widget.dots)
                    Marker(
                      point: p,
                      width: 26,
                      height: 26,
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: const Color(0xFFF97316), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                        child: Text('$n', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                      ),
                    ),
                ]),
              for (final z in widget.zones.where((z) => z.label != null))
                MarkerLayer(markers: [
                  Marker(
                    point: z.center,
                    width: 140,
                    height: 26,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: z.color, borderRadius: BorderRadius.circular(99)),
                        child: Text(z.label!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                ]),
            ],
          ),
          if (widget.showPin)
            const IgnorePointer(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.only(bottom: 40),
                  child: Icon(Icons.location_on_rounded, size: 46, color: Color(0xFFE11D48), shadows: [Shadow(blurRadius: 6, color: Colors.black38)]),
                ),
              ),
            ),
          Positioned(
            right: 10,
            bottom: 28,
            child: FloatingActionButton.small(
              heroTag: null,
              tooltip: 'Use my location',
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF1F63E6),
              onPressed: _locating ? null : _locate,
              child: _locating ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location_rounded),
            ),
          ),
          Positioned(
            left: 8,
            bottom: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              color: Colors.white70,
              child: const Text(mapAttribution, style: TextStyle(fontSize: 10, color: Colors.black87)),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Small read-only map, e.g. a delivery stop.
class StaticMap extends StatelessWidget {
  const StaticMap({super.key, required this.point, this.height = 160, this.zoom = 16});
  final LatLng point;
  final double height, zoom;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(children: [
            FlutterMap(
              options: MapOptions(initialCenter: point, initialZoom: zoom, interactionOptions: const InteractionOptions(flags: InteractiveFlag.none)),
              children: [
                TileLayer(urlTemplate: mapTileUrl, userAgentPackageName: 'in.jallink.jallink'),
                MarkerLayer(markers: [Marker(point: point, width: 40, height: 40, alignment: Alignment.topCenter, child: const Icon(Icons.location_on_rounded, size: 40, color: Color(0xFFE11D48)))]),
              ],
            ),
            Positioned(
              left: 6,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                color: Colors.white70,
                child: const Text(mapAttribution, style: TextStyle(fontSize: 10, color: Colors.black87)),
              ),
            ),
          ]),
        ),
      );
}
