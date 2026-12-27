import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gm;
import 'package:latlong2/latlong.dart' show LatLng;

import '../data/api.dart';
import 'theme.dart';
import 'i18n.dart';

// Maps are Google Maps (the same map other delivery apps show). Showing it in the Android app is
// free with no limit; the key sits in the app (android/local.properties → MAPS_API_KEY), locked to
// JalLink's package and signing certificate.

/// Kept for older servers: the map style now comes from Google, so there is nothing to load.
Future<void> loadMapTiles() async {}

gm.LatLng _g(LatLng p) => gm.LatLng(p.latitude, p.longitude);
LatLng _l(gm.LatLng p) => LatLng(p.latitude, p.longitude);

/// Moves a [PinMap] from outside (search result, "my location").
class MapController {
  gm.GoogleMapController? _c;
  (LatLng, double)? _pending;
  void move(LatLng p, double zoom) {
    final c = _c;
    if (c == null) {
      _pending = (p, zoom);
      return;
    }
    c.animateCamera(gm.CameraUpdate.newLatLngZoom(_g(p), zoom));
  }

  void _attach(gm.GoogleMapController c) {
    _c = c;
    final p = _pending;
    _pending = null;
    if (p != null) c.moveCamera(gm.CameraUpdate.newLatLngZoom(_g(p.$1), p.$2));
  }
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

/// Full map with a fixed pin in the middle: the person moves the map under the pin. [padding] keeps
/// the pin, Google's logo and the camera's centre inside the part of the map that is not covered
/// (search bar on top, a sheet below).
class PinMap extends StatefulWidget {
  const PinMap({super.key, required this.controller, this.initial, this.onMoved, this.circles = const [], this.previewRadiusM, this.showPin = true, this.locateBottom = 24, this.zoom = 17, this.showLocate = true, this.pinLabel, this.padding = EdgeInsets.zero});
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
  final EdgeInsets padding;
  @override
  State<PinMap> createState() => _PinMapState();
}

class _PinMapState extends State<PinMap> {
  late LatLng _center = widget.initial ?? suratCenter;
  bool _locating = false, _myDot = false, _moved = false;

  @override
  void initState() {
    super.initState();
    Geolocator.checkPermission().then((p) {
      if (mounted && (p == LocationPermission.always || p == LocationPermission.whileInUse)) setState(() => _myDot = true);
    }).catchError((_) {});
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final p = await currentLocation();
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (p != null) _myDot = true;
    });
    if (p != null) widget.controller.move(p, 17);
  }

  @override
  Widget build(BuildContext context) {
    final circles = <gm.Circle>{
      for (var i = 0; i < widget.circles.length; i++)
        gm.Circle(circleId: gm.CircleId('a$i'), center: _g(widget.circles[i].center), radius: widget.circles[i].radiusM, fillColor: C.teal.withValues(alpha: 0.12), strokeColor: C.teal, strokeWidth: 2),
      if (widget.previewRadiusM != null)
        gm.Circle(circleId: const gm.CircleId('preview'), center: _g(_center), radius: widget.previewRadiusM!, fillColor: C.teal.withValues(alpha: 0.16), strokeColor: C.teal, strokeWidth: 3),
    };
    final pad = widget.padding;
    return Stack(children: [
      gm.GoogleMap(
        initialCameraPosition: gm.CameraPosition(target: _g(_center), zoom: widget.initial == null ? 13 : widget.zoom),
        onMapCreated: widget.controller._attach,
        padding: pad,
        circles: circles,
        myLocationEnabled: _myDot,
        myLocationButtonEnabled: false,
        zoomControlsEnabled: false,
        mapToolbarEnabled: false,
        compassEnabled: false,
        rotateGesturesEnabled: false,
        tiltGesturesEnabled: false,
        buildingsEnabled: true,
        // Inside a scrolling page (partner area setup) the map keeps the finger.
        gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())},
        onCameraMove: (pos) {
          _moved = true;
          _center = _l(pos.target);
          if (widget.previewRadiusM != null) setState(() {});
        },
        onCameraIdle: () {
          if (_moved) widget.onMoved?.call(_center);
        },
      ),
      if (widget.showPin)
        Positioned(
          left: pad.left,
          right: pad.right,
          top: pad.top,
          bottom: pad.bottom,
          child: IgnorePointer(
            child: Center(
              // The pin's tip sits on the centre: bubble (44) + gap (6) + pin (50) above it.
              child: Padding(
                padding: EdgeInsets.only(bottom: widget.pinLabel == null ? 50 : 100),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (widget.pinLabel != null) ...[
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
                  ],
                  const _Pin(),
                ]),
              ),
            ),
          ),
        ),
      if (widget.showLocate)
        Positioned(
          right: 14,
          bottom: pad.bottom + widget.locateBottom,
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

/// Small map that can't be moved, with a pin (a delivery stop, an area). Google's light map: a
/// picture of the map, cheap on the phone.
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
          child: gm.GoogleMap(
            initialCameraPosition: gm.CameraPosition(target: _g(point), zoom: zoom),
            liteModeEnabled: true,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            myLocationButtonEnabled: false,
            scrollGesturesEnabled: false,
            zoomGesturesEnabled: false,
            rotateGesturesEnabled: false,
            tiltGesturesEnabled: false,
            circles: {
              if (radiusM != null) gm.Circle(circleId: const gm.CircleId('r'), center: _g(point), radius: radiusM!, fillColor: C.teal.withValues(alpha: 0.14), strokeColor: C.teal, strokeWidth: 2),
            },
            markers: {
              if (radiusM == null) gm.Marker(markerId: const gm.MarkerId('p'), position: _g(point)),
            },
          ),
        ),
      );
}
