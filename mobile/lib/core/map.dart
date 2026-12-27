import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../data/api.dart';
import '../data/json.dart';
import 'theme.dart';
import 'i18n.dart';

/// Map tiles. The server says which tile service to use (Admin → Settings → App map), so it can be
/// switched at launch without a new app. OpenStreetMap's free tiles are the fallback, for testing only.
String mapTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
String mapAttribution = '© OpenStreetMap contributors';
int mapMaxZoom = 19;

/// Reads the tile settings when the app starts. Quiet and quick: on any problem the fallback stays.
Future<void> loadMapTiles() async {
  try {
    final r = await api.get('/public/app').timeout(const Duration(seconds: 5));
    final t = r.m('mapTiles');
    final url = t?.sOrNull('url');
    if (url != null && url.startsWith('https://') && url.contains('{z}') && url.contains('{x}') && url.contains('{y}')) mapTileUrl = url;
    mapAttribution = t?.sOrNull('attribution') ?? mapAttribution;
    final z = t?.iOrNull('maxZoom');
    if (z != null && z >= 10 && z <= 22) mapMaxZoom = z;
  } catch (_) {}
}

/// Surat, the launch city. The map starts here until the person uses their location.
const suratCenter = LatLng(21.1702, 72.8311);

/// Asks for location only when the person taps the button (while using the app).
Future<LatLng?> currentLocation() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      toast('Turn on location in your phone settings, or move the map to your building.');
      return null;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      toast('No problem: move the map so the pin sits on your building.');
      return null;
    }
    final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)));
    return LatLng(p.latitude, p.longitude);
  } catch (_) {
    toast('Could not get your location. Move the map so the pin sits on your building.');
    return null;
  }
}

/// Location for a delivery mark: quiet, never asks twice, gives up fast.
Future<LatLng?> quietLocation() async {
  try {
    final perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
    final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 6)));
    return LatLng(p.latitude, p.longitude);
  } catch (_) {
    return null;
  }
}

/// A delivery area drawn on the map.
class AreaCircle {
  const AreaCircle(this.center, this.radiusM);
  final LatLng center;
  final double radiusM;
}

/// Full map with a fixed pin in the middle: the person moves the map under the pin.
class PinMap extends StatefulWidget {
  const PinMap({super.key, required this.controller, this.initial, this.onMoved, this.circles = const [], this.previewRadiusM, this.showPin = true, this.locateBottom = 24, this.zoom = 16, this.showLocate = true, this.pinLabel});
  final MapController controller;
  final LatLng? initial;
  final ValueChanged<LatLng>? onMoved;
  final List<AreaCircle> circles;
  final double? previewRadiusM;
  final bool showPin;
  final double locateBottom;
  final double zoom;
  /// The round "My location" button (screens with their own location button turn it off).
  final bool showLocate;
  /// A short label in a bubble above the pin ("Jars come here").
  final String? pinLabel;
  @override
  State<PinMap> createState() => _PinMapState();
}

class _PinMapState extends State<PinMap> {
  late LatLng _center = widget.initial ?? suratCenter;
  bool _locating = false;

  Future<void> _locate() async {
    setState(() => _locating = true);
    final p = await currentLocation();
    if (!mounted) return;
    setState(() => _locating = false);
    if (p != null) {
      widget.controller.move(p, 17);
      setState(() => _center = p);
      widget.onMoved?.call(p);
    }
  }

  @override
  Widget build(BuildContext context) {
    final circles = [
      for (final z in widget.circles) CircleMarker(point: z.center, radius: z.radiusM, useRadiusInMeter: true, color: C.teal.withValues(alpha: 0.12), borderColor: C.teal, borderStrokeWidth: 2),
      if (widget.previewRadiusM != null)
        CircleMarker(point: _center, radius: widget.previewRadiusM!, useRadiusInMeter: true, color: C.teal.withValues(alpha: 0.16), borderColor: C.teal, borderStrokeWidth: 2.5),
    ];
    return Stack(children: [
      FlutterMap(
        mapController: widget.controller,
        options: MapOptions(
          initialCenter: _center,
          initialZoom: widget.initial == null ? 12 : widget.zoom,
          minZoom: 4,
          maxZoom: mapMaxZoom.toDouble(),
          interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
          onPositionChanged: (camera, hasGesture) {
            final c = camera.center;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              if (widget.previewRadiusM != null) setState(() => _center = c);
              widget.onMoved?.call(c);
            });
          },
        ),
        children: [
          TileLayer(urlTemplate: mapTileUrl, userAgentPackageName: 'in.jallink.jallink', maxZoom: mapMaxZoom.toDouble()),
          if (circles.isNotEmpty) CircleLayer(circles: circles),
        ],
      ),
      if (widget.showPin && widget.pinLabel == null)
        const IgnorePointer(
          child: Center(
            child: Padding(
              padding: EdgeInsets.only(bottom: 46),
              child: _Pin(),
            ),
          ),
        ),
      // With a label: bubble (44 high) + 6 gap + pin (50) above the centre, so the pin's tip stays on it.
      if (widget.showPin && widget.pinLabel != null)
        IgnorePointer(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 96),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(blurRadius: 10, color: Color(0x4410302E))]),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                    Tr(widget.pinLabel!, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white, height: 1.1)),
                    const Tr('Move the map to adjust', style: TextStyle(fontSize: 11.5, color: C.inkSoft, height: 1.2)),
                  ]),
                ),
                const SizedBox(height: 6),
                const _Pin(),
              ]),
            ),
          ),
        ),
      if (widget.showLocate)
      Positioned(
        right: 14,
        bottom: widget.locateBottom,
        child: Material(
          color: C.surface,
          elevation: 3,
          shadowColor: C.ink.withValues(alpha: 0.3),
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: _locating ? null : _locate,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                _locating ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location_rounded, size: 18, color: C.teal),
                const SizedBox(width: 6),
                const Tr('My location', style: TextStyle(fontWeight: FontWeight.w600, color: C.teal, fontSize: 14.5)),
              ]),
            ),
          ),
        ),
      ),
      Positioned(
        left: 8,
        bottom: widget.locateBottom - 18,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          color: Colors.white70,
          child: Tr(mapAttribution, style: const TextStyle(fontSize: 10, color: Colors.black87)),
        ),
      ),
    ]);
  }
}

class _Pin extends StatelessWidget {
  const _Pin();
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 40,
        height: 50,
        child: CustomPaint(painter: _PinPainter()),
      );
}

class _PinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final p = Path()
      ..moveTo(20, 49)
      ..cubicTo(20, 49, 4, 31, 4, 18)
      ..arcToPoint(const Offset(36, 18), radius: const Radius.circular(16))
      ..cubicTo(36, 31, 20, 49, 20, 49)
      ..close();
    canvas.drawShadow(p, Colors.black, 3, false);
    canvas.drawPath(p, Paint()..color = C.ink);
    canvas.drawCircle(const Offset(20, 18), 6.5, Paint()..color = C.waterLight);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Small map that can't be moved, with a pin (a delivery stop, an area).
class StaticMap extends StatelessWidget {
  const StaticMap({super.key, required this.point, this.height = 150, this.zoom = 16, this.radiusM, this.radius = 20});
  final LatLng point;
  final double height, zoom, radius;
  final double? radiusM;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: FlutterMap(
            options: MapOptions(initialCenter: point, initialZoom: zoom, interactionOptions: const InteractionOptions(flags: InteractiveFlag.none)),
            children: [
              TileLayer(urlTemplate: mapTileUrl, userAgentPackageName: 'in.jallink.jallink', maxZoom: mapMaxZoom.toDouble()),
              if (radiusM != null) CircleLayer(circles: [CircleMarker(point: point, radius: radiusM!, useRadiusInMeter: true, color: C.teal.withValues(alpha: 0.14), borderColor: C.teal, borderStrokeWidth: 2)]),
              if (radiusM == null) MarkerLayer(markers: [Marker(point: point, width: 40, height: 50, alignment: Alignment.topCenter, child: const _Pin())]),
              // The tile service's credit line, required by its terms.
              Align(
                alignment: Alignment.bottomRight,
                child: Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), color: Colors.white70, child: Tr(mapAttribution, style: const TextStyle(fontSize: 9, color: Colors.black87))),
              ),
            ],
          ),
        ),
      );
}
