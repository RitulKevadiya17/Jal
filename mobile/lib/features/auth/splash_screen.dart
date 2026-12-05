import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../data/api.dart';
import '../../data/app_state.dart';

/// Animated intro shown right after the native launch screen.
///
/// Frame 0 is pixel-identical to the Android launch screen (navy + drop in the
/// centre), so the hand-off is invisible. Then: the drop falls, splashes into
/// ripples, water rises with a wave and bubbles, and "JalLink" writes itself in.
/// Tap anywhere to skip.
///
/// Later, [ready] can wait for real start-up work (restoring the session from the
/// server); the water keeps moving until it completes.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key, this.next = '/login', this.ready});
  final String next;
  final Future<void>? ready;

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> with TickerProviderStateMixin {
  // Online: restore the saved login while the animation plays.
  late final Future<String?> _resume;
  static const _storyMs = 2100.0;
  // Never advance more than this per frame. If the phone is busy starting up
  // (slow frames), the story plays a bit slower instead of skipping to the end.
  static const _maxStepMs = 34.0;

  // Story progress 0..1, driven frame by frame (not by wall clock).
  late final AnimationController _story = AnimationController(vsync: this);
  // Ambient loop: wave and bubbles keep moving.
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();
  late final Ticker _ticker = createTicker(_onTick);
  Duration _last = Duration.zero;
  int _warmFrames = 0;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    _resume = ref.read(appProvider.notifier).resumeSession();
    final reduceMotion = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    if (reduceMotion) {
      _story.value = 1;
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
    } else {
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1000.0;
    _last = elapsed;
    // Let the first few frames (engine warm-up) pass while showing frame 0.
    if (_warmFrames < 3) {
      _warmFrames++;
      return;
    }
    final next = (_story.value + dt.clamp(0.0, _maxStepMs) / _storyMs).clamp(0.0, 1.0);
    _story.value = next;
    if (next >= 1) {
      _ticker.stop();
      _finish();
    }
  }

  Future<void> _finish() async {
    if (widget.ready != null) await widget.ready;
    if (mounted) setState(() => _waiting = true);
    final dest = await _resume;
    _leave(dest);
  }

  bool _waiting = false;

  void _leave([String? dest]) {
    if (_left || !mounted) return;
    _left = true;
    context.go(dest ?? widget.next);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _story.dispose();
    _loop.dispose();
    super.dispose();
  }

  // Interval helper.
  double _i(double from, double to, [Curve curve = Curves.linear]) =>
      curve.transform(((_story.value - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (!isOnline && widget.ready == null) _leave();
      },
      child: Scaffold(
        backgroundColor: JalColors.navy,
        body: AnimatedBuilder(
          animation: Listenable.merge([_story, _loop]),
          builder: (context, _) {
            final size = MediaQuery.sizeOf(context);
            final logoBox = 120.0; // same as the native launch_logo (120 dp)

            // 1) drop: lift (0–0.08), fall with squash (0.08–0.26), vanish into the splash (0.26–0.32)
            final lift = _i(0.0, 0.08, Curves.easeOut);
            final fall = _i(0.08, 0.26, Curves.easeIn);
            final dropY = -18 * lift + (size.height * 0.20) * fall;
            final squash = fall >= 1 ? 1 - _i(0.26, 0.32, Curves.easeOut) : 1.0;
            final dropScale = 1 - 0.35 * fall;
            // 2) splash point + ripples
            final splashT = _i(0.26, 0.70, Curves.easeOut);
            // 3) water rises from below
            final water = _i(0.30, 0.75, Curves.easeOutCubic);
            // 4) wordmark and tagline
            final word = _i(0.52, 0.86, Curves.easeOutCubic);
            final tag = _i(0.74, 0.95, Curves.easeOut);
            // 5) whole scene fades a little before leaving
            final out = isOnline ? 0.0 : _i(0.94, 1.0);

            return Opacity(
              opacity: 1 - out * 0.6,
              child: Stack(children: [
                // Water + bubbles
                Positioned.fill(
                  child: CustomPaint(
                    painter: _WaterPainter(level: water * 0.36, phase: _loop.value, bubbles: water),
                  ),
                ),
                // Ripples where the drop lands
                Positioned.fill(
                  child: CustomPaint(
                    painter: _RipplePainter(t: splashT, center: Offset(size.width / 2, size.height / 2 + size.height * 0.20)),
                  ),
                ),
                // The drop (identical to the launch logo at frame 0)
                if (squash > 0)
                  Center(
                    child: Transform.translate(
                      offset: Offset(0, dropY),
                      child: Transform.scale(
                        scaleX: dropScale * (fall > 0.85 ? 1.25 : 1) ,
                        scaleY: dropScale * (fall > 0.85 ? 0.7 : 1) * squash,
                        child: SizedBox.square(dimension: logoBox, child: const CustomPaint(painter: DropPainter(glow: true))),
                      ),
                    ),
                  ),
                // Wordmark
                Align(
                  alignment: const Alignment(0, -0.12),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Opacity(
                      opacity: word,
                      child: Transform.scale(
                        scale: 0.8 + 0.2 * word,
                        child: SizedBox.square(
                          dimension: 74,
                          child: CustomPaint(painter: DropPainter(glow: true, shimmer: _loop.value)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _Wordmark(t: word),
                    const SizedBox(height: 8),
                    Opacity(
                      opacity: tag,
                      child: Transform.translate(
                        offset: Offset(0, 8 * (1 - tag)),
                        child: const Text('Pure Water. Pure Life.',
                            style: TextStyle(fontFamily: 'Inter', color: Color(0xFFB7C8DA), fontSize: 15, letterSpacing: 0.6)),
                      ),
                    ),
                  ]),
                ),
                // Loading hint only when waiting on real work
                if (_waiting && _story.value >= 1)
                  const Align(
                    alignment: Alignment(0, 0.92),
                    child: Text('Getting things ready…', style: TextStyle(fontFamily: 'Inter', color: Color(0xFF8FB8E8), fontSize: 13)),
                  ),
              ]),
            );
          },
        ),
      ),
    );
  }
}

/// "JalLink" — letters rise in one after another; "Link" in cyan.
class _Wordmark extends StatelessWidget {
  const _Wordmark({required this.t});
  final double t;
  @override
  Widget build(BuildContext context) {
    const text = 'JalLink';
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < text.length; i++)
        Builder(builder: (_) {
          final start = i / (text.length + 2);
          final v = ((t - start) / 0.35).clamp(0.0, 1.0);
          final e = Curves.easeOutBack.transform(v);
          return Opacity(
            opacity: v,
            child: Transform.translate(
              offset: Offset(0, 18 * (1 - e)),
              child: Text(text[i],
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: i < 3 ? Colors.white : JalColors.cyan,
                  )),
            ),
          );
        }),
    ]);
  }
}

/// The JalLink drop, same geometry as the generated launch_logo.png.
class DropPainter extends CustomPainter {
  const DropPainter({this.glow = false, this.shimmer});
  final bool glow;
  final double? shimmer;

  Path _path(Size s) {
    final pad = s.width * 0.02;
    final inner = s.width - 2 * pad;
    final cx = s.width / 2;
    final r = inner * 0.30;
    final cy = pad + inner * 0.64;
    final tipY = pad + inner * 0.06;
    final d = cy - tipY;
    final a = math.asin(r / d);
    final tx = r * math.cos(a), ty = r * math.sin(a);
    return Path()
      ..moveTo(cx, tipY)
      ..lineTo(cx + tx, cy - ty)
      ..arcToPoint(Offset(cx - tx, cy - ty), radius: Radius.circular(r), largeArc: true)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size s) {
    final p = _path(s);
    if (glow) {
      canvas.drawPath(p, Paint()
        ..color = const Color(0xFF22C7F0).withValues(alpha: 0.45)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s.width * 0.06));
    }
    canvas.drawPath(
      p,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF6FE7FF), Color(0xFF1A8FE8), Color(0xFF0B5FC9)],
          stops: [0, 0.5, 1],
        ).createShader(Offset.zero & s),
    );
    // highlight
    final r = s.width * 0.96 * 0.30, cx = s.width / 2, cy = s.width * 0.02 + s.width * 0.96 * 0.64;
    canvas.drawOval(Rect.fromLTRB(cx - r * 0.62, cy - r * 0.55, cx - r * 0.32, cy + r * 0.15), Paint()..color = Colors.white.withValues(alpha: 0.43));
    // moving shine
    if (shimmer != null) {
      canvas.save();
      canvas.clipPath(p);
      final x = -s.width + 3 * s.width * shimmer!;
      canvas.drawRect(
        Rect.fromLTWH(x, 0, s.width * 0.35, s.height),
        Paint()
          ..shader = LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.35), Colors.white.withValues(alpha: 0)])
              .createShader(Rect.fromLTWH(x, 0, s.width * 0.35, s.height)),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant DropPainter old) => old.shimmer != shimmer || old.glow != glow;
}

class _RipplePainter extends CustomPainter {
  _RipplePainter({required this.t, required this.center});
  final double t;
  final Offset center;
  @override
  void paint(Canvas canvas, Size s) {
    if (t <= 0 || t >= 1) return;
    for (var k = 0; k < 3; k++) {
      final local = ((t - k * 0.16) / 0.68).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final rx = 20 + local * s.width * 0.55;
      canvas.drawOval(
        Rect.fromCenter(center: center, width: rx * 2, height: rx * 0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5 * (1 - local) + 0.5
          ..color = const Color(0xFF6FE7FF).withValues(alpha: 0.7 * (1 - local)),
      );
    }
    // splash droplets
    final up = math.sin(t * math.pi);
    for (var k = 0; k < 6; k++) {
      final ang = -math.pi / 2 + (k - 2.5) * 0.45;
      final dist = 20 + 60 * t;
      final p = center + Offset(math.cos(ang) * dist, math.sin(ang) * dist * up);
      canvas.drawCircle(p, 4 * (1 - t), Paint()..color = const Color(0xFF8FE3FF).withValues(alpha: 1 - t));
    }
  }

  @override
  bool shouldRepaint(covariant _RipplePainter old) => old.t != t;
}

class _WaterPainter extends CustomPainter {
  _WaterPainter({required this.level, required this.phase, required this.bubbles});
  final double level; // 0..1 of screen height
  final double phase; // 0..1 loop
  final double bubbles; // 0..1 visibility
  @override
  void paint(Canvas canvas, Size s) {
    if (level <= 0) return;
    final top = s.height * (1 - level);
    void wave(double amp, double len, double shift, Color a, Color b) {
      final path = Path()..moveTo(0, s.height);
      for (double x = 0; x <= s.width; x += 4) {
        path.lineTo(x, top + math.sin((x / s.width) * 2 * math.pi * len + (phase + shift) * 2 * math.pi) * amp);
      }
      path
        ..lineTo(s.width, s.height)
        ..close();
      canvas.drawPath(path, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [a, b]).createShader(Rect.fromLTWH(0, top - amp, s.width, s.height - top + amp)));
    }

    wave(10, 1.2, 0.35, const Color(0xFF1A8FE8).withValues(alpha: 0.35), const Color(0xFF0B2A4F).withValues(alpha: 0.6));
    wave(7, 1.6, 0.0, const Color(0xFF22C7F0).withValues(alpha: 0.45), const Color(0xFF0A2341).withValues(alpha: 0.9));

    // rising bubbles
    final rnd = math.Random(7);
    for (var i = 0; i < 14; i++) {
      final x = rnd.nextDouble() * s.width;
      final speed = 0.5 + rnd.nextDouble();
      final r = 2 + rnd.nextDouble() * 4;
      final p = (phase * speed + rnd.nextDouble()) % 1.0;
      final y = s.height - p * (s.height - top + 10);
      if (y < top + 6) continue;
      canvas.drawCircle(Offset(x + math.sin(p * 6 + i) * 6, y), r,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.25 * bubbles)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2);
    }
  }

  @override
  bool shouldRepaint(covariant _WaterPainter old) => old.level != level || old.phase != phase;
}
