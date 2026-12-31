import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api.dart';
import '../data/json.dart';
import 'theme.dart';
import 'i18n.dart';

// ============================================================ the jar

/// The 20 litre jar. [fill] is 0..1. The water moves gently unless the phone
/// asks for less motion.
class Jar extends StatefulWidget {
  const Jar({super.key, required this.fill, this.width = 150, this.label});
  final double fill;
  final double width;
  final String? label;
  @override
  State<Jar> createState() => _JarState();
}

class _JarState extends State<Jar> with SingleTickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(vsync: this, duration: const Duration(seconds: 4));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.of(context).disableAnimations;
    if (still) {
      _wave.stop();
    } else if (!_wave.isAnimating) {
      _wave.repeat();
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.width * 215 / 150;
    return Semantics(
      label: widget.label == null ? null : tr(widget.label!),
      image: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: widget.fill.clamp(0, 1)),
        duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (_, f, __) => AnimatedBuilder(
          animation: _wave,
          builder: (_, __) => CustomPaint(size: Size(widget.width, h), painter: _JarPainter(f, _wave.value)),
        ),
      ),
    );
  }
}

class _JarPainter extends CustomPainter {
  _JarPainter(this.fill, this.phase);
  final double fill, phase;

  Path _body(double s) {
    final p = Path()
      ..moveTo(30 * s, 60 * s)
      ..quadraticBezierTo(30 * s, 44 * s, 50 * s, 40 * s)
      ..lineTo(58 * s, 38 * s)
      ..lineTo(58 * s, 22 * s)
      ..lineTo(92 * s, 22 * s)
      ..lineTo(92 * s, 38 * s)
      ..lineTo(100 * s, 40 * s)
      ..quadraticBezierTo(120 * s, 44 * s, 120 * s, 60 * s)
      ..lineTo(120 * s, 190 * s)
      ..quadraticBezierTo(120 * s, 206 * s, 104 * s, 206 * s)
      ..lineTo(46 * s, 206 * s)
      ..quadraticBezierTo(30 * s, 206 * s, 30 * s, 190 * s)
      ..close();
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 150;
    final body = _body(s);
    canvas.drawPath(body, Paint()..color = const Color(0xFFF7FBFC));
    canvas.save();
    canvas.clipPath(body);
    final top = (206 - (206 - 46) * fill) * s;
    if (fill > 0.001) {
      for (final layer in [(0.45, 5.0, 3.0, 1.0), (1.0, 4.0, 0.0, 0.0)]) {
        final (alpha, amp, dy, shift) = layer;
        final path = Path()..moveTo(0, size.height);
        for (double x = 0; x <= size.width; x += 2) {
          final y = top + dy * s + math.sin((x / (60 * s) + phase + shift * 0.5) * 2 * math.pi) * amp * s * 0.6;
          path.lineTo(x, y);
        }
        path
          ..lineTo(size.width, size.height)
          ..close();
        final paint = Paint();
        if (alpha < 1) {
          paint.color = C.waterLight.withValues(alpha: alpha);
        } else {
          paint.shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [C.waterLight, C.water])
              .createShader(Rect.fromLTWH(0, top, size.width, size.height - top));
        }
        canvas.drawPath(path, paint);
      }
    }
    final rib = Paint()
      ..color = C.ink.withValues(alpha: 0.18)
      ..strokeWidth = 1.2 * s;
    canvas.drawLine(Offset(30 * s, 96 * s), Offset(120 * s, 96 * s), rib);
    canvas.drawLine(Offset(30 * s, 150 * s), Offset(120 * s, 150 * s), rib);
    canvas.restore();
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(54 * s, 12 * s, 42 * s, 12 * s), Radius.circular(3 * s)), Paint()..color = C.teal);
    canvas.drawPath(
        body,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 * s
          ..color = C.ink);
  }

  @override
  bool shouldRepaint(_JarPainter old) => old.fill != fill || old.phase != phase;
}

/// Small jar mark used next to the name.
class MiniJar extends StatelessWidget {
  const MiniJar({super.key, this.size = 28});
  final double size;
  @override
  Widget build(BuildContext context) => Jar(fill: 0.6, width: size * 0.7);
}

// ============================================================ buttons

enum BtnKind { primary, ghost, danger, marigold, light }

/// A rounded button. If [onTap] returns a Future, the button shows a spinner
/// and ignores taps until it finishes.
class Btn extends StatefulWidget {
  const Btn(this.text, {super.key, this.onTap, this.kind = BtnKind.primary, this.icon, this.height = 54, this.expand = true});
  final String text;
  final Future<void> Function()? onTap;
  final BtnKind kind;
  final IconData? icon;
  final double height;
  final bool expand;
  @override
  State<Btn> createState() => _BtnState();
}

class _BtnState extends State<Btn> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (widget.kind) {
      BtnKind.primary => (C.green, Colors.white, null),
      BtnKind.ghost => (C.surface, C.ink, const BorderSide(color: C.ink, width: 1.5)),
      BtnKind.danger => (C.surface, C.redText, const BorderSide(color: C.red, width: 1.5)),
      BtnKind.marigold => (C.marigold, const Color(0xFF2B1A00), null),
      BtnKind.light => (Colors.white, C.ink, null),
    };
    final disabled = widget.onTap == null;
    final child = _busy
        ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: fg))
        : Row(mainAxisSize: MainAxisSize.min, children: [
            if (widget.icon != null) ...[Icon(widget.icon, size: 20, color: fg), const SizedBox(width: 8)],
            Flexible(child: Tr(widget.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: widget.height < 48 ? 15 : 16.5, fontWeight: FontWeight.w600, color: fg))),
          ]);
    final btn = Material(
      color: disabled ? bg.withValues(alpha: 0.45) : bg,
      shape: StadiumBorder(side: border ?? BorderSide.none),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: disabled || _busy
            ? null
            : () async {
                HapticFeedback.selectionClick();
                setState(() => _busy = true);
                try {
                  await widget.onTap!();
                } finally {
                  if (mounted) setState(() => _busy = false);
                }
              },
        child: SizedBox(height: widget.height, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Center(child: child))),
      ),
    );
    return widget.expand ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}

/// Text-only button (links inside screens).
class LinkBtn extends StatelessWidget {
  const LinkBtn(this.text, {super.key, required this.onTap, this.color = C.teal, this.icon});
  final String text;
  final VoidCallback? onTap;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(foregroundColor: color, minimumSize: const Size(48, 44), textStyle: const TextStyle(fontFamily: fontBody, fontFamilyFallback: fallBody, fontSize: 15.5, fontWeight: FontWeight.w600)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 6)], Flexible(child: Tr(text, textAlign: TextAlign.center))]),
      );
}

/// Round icon button (call, WhatsApp, +/-).
class RoundBtn extends StatelessWidget {
  const RoundBtn(this.icon, {super.key, required this.label, required this.onTap, this.filled = false, this.size = 46});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool filled;
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: tr(label),
        child: Material(
          color: filled ? C.teal : C.surface,
          shape: CircleBorder(side: filled ? BorderSide.none : const BorderSide(color: C.ink, width: 1.5)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: size, height: size, child: Icon(icon, size: size * 0.42, color: filled ? Colors.white : C.ink)),
          ),
        ),
      );
}

// ============================================================ text and layout

/// Screen title block with optional back button.
class Head extends StatelessWidget {
  const Head(this.title, {super.key, this.sub, this.back = true, this.trailing, this.onBack});
  final String title;
  final String? sub;
  final bool back;
  final Widget? trailing;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, back ? 4 : 18, 20, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (back)
            Transform.translate(
              offset: const Offset(-12, 0),
              child: IconButton(tooltip: tr('Back'), icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: C.ink), onPressed: onBack ?? () => Navigator.of(context).maybePop()),
            ),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Tr(title, style: Tx.d(28))),
                if (sub != null && sub!.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Tr(sub!, style: Tx.bodyMuted)),
              ]),
            ),
            if (trailing != null) trailing!,
          ]),
        ]),
      );
}

/// A full screen: title on top, scrolling body, optional pinned bottom area.
class Screen extends StatelessWidget {
  const Screen({super.key, this.title, this.sub, this.back = true, this.children = const [], this.bottom, this.trailing, this.onRefresh, this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 24), this.gap = 12, this.head});
  final String? title;
  final String? sub;
  final bool back;
  final List<Widget> children;
  final Widget? bottom;
  final Widget? trailing;
  final Future<void> Function()? onRefresh;
  final EdgeInsets padding;
  final double gap;
  final Widget? head;
  @override
  Widget build(BuildContext context) {
    Widget list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      children: [for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: gap), children[i]]],
    );
    if (onRefresh != null) list = RefreshIndicator(onRefresh: onRefresh!, child: list);
    return Scaffold(
      body: SafeArea(
        bottom: bottom == null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (head != null) head!,
          if (title != null) Head(title!, sub: sub, back: back, trailing: trailing),
          Expanded(child: list),
          if (bottom != null) SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(20, 10, 20, 14), child: bottom)),
        ]),
      ),
    );
  }
}

class Box extends StatelessWidget {
  const Box({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color = C.surface, this.radius = 24, this.border = true, this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final double radius;
  final bool border;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: border ? const BorderSide(color: C.line) : BorderSide.none);
    return Material(
      color: color,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? Padding(padding: padding, child: child) : InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
  }
}

class Label extends StatelessWidget {
  const Label(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 6), child: Tr(text, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: C.muted)));
}

class P extends StatelessWidget {
  const P(this.text, {super.key, this.color = C.muted, this.size = 14.5, this.center = false, this.weight});
  final String text;
  final Color color;
  final double size;
  final bool center;
  final FontWeight? weight;
  @override
  Widget build(BuildContext context) => Tr(text, textAlign: center ? TextAlign.center : TextAlign.start, style: TextStyle(fontSize: size, color: color, height: 1.45, fontWeight: weight));
}

enum Tone { marigold, teal, red, leaf }

class Note extends StatelessWidget {
  const Note(this.text, {super.key, this.tone = Tone.teal, this.action});
  final String text;
  final Tone tone;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final (bg, fg, ic, icon) = switch (tone) {
      Tone.marigold => (C.marigoldTint, const Color(0xFF4A2C00), C.marigoldDeep, Icons.error_outline_rounded),
      Tone.teal => (C.tealTint, C.tealDeep, C.teal, Icons.info_outline_rounded),
      Tone.red => (C.redTint, const Color(0xFF7A1F1A), C.red, Icons.error_outline_rounded),
      Tone.leaf => (C.leafTint, const Color(0xFF1C5A36), C.leaf, Icons.check_circle_outline_rounded),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 19, color: ic),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Tr(text, style: TextStyle(fontSize: 14, color: fg, height: 1.45)),
            if (action != null) Padding(padding: const EdgeInsets.only(top: 4), child: action!),
          ]),
        ),
      ]),
    );
  }
}

class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.tone = Tone.teal, this.icon});
  final String text;
  final Tone tone;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      Tone.teal => (C.teal.withValues(alpha: 0.10), C.tealDeep),
      Tone.leaf => (C.leaf.withValues(alpha: 0.12), C.leafText),
      Tone.marigold => (C.marigoldTint, C.marigoldDeep),
      Tone.red => (C.red.withValues(alpha: 0.10), C.redText),
    };
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 11),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 15, color: fg), const SizedBox(width: 5)],
        Tr(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg)),
      ]),
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar(this.text, {super.key, this.size = 44, this.bg = C.tealTint, this.fg = C.tealDeep});
  final String text;
  final double size;
  final Color bg, fg;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Tr(text, style: TextStyle(fontWeight: FontWeight.w700, fontSize: size * 0.34, color: fg)),
      );
}

/// A tappable row with a round icon on the left.
class RowTile extends StatelessWidget {
  const RowTile({super.key, required this.icon, required this.title, this.sub, this.trailing, this.onTap, this.tone = C.teal, this.danger = false, this.divider = true});
  final IconData icon;
  final String title;
  final String? sub;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color tone;
  final bool danger, divider;
  @override
  Widget build(BuildContext context) {
    final c = danger ? C.red : tone;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(border: divider ? const Border(bottom: BorderSide(color: C.line)) : null),
        child: Row(children: [
          Container(width: 40, height: 40, decoration: BoxDecoration(color: c.withValues(alpha: 0.10), shape: BoxShape.circle), child: Icon(icon, size: 20, color: c)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Tr(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: danger ? C.redText : C.ink)),
              if (sub != null && sub!.isNotEmpty) Tr(sub!, style: Tx.small),
            ]),
          ),
          trailing ?? (onTap != null ? const Icon(Icons.chevron_right_rounded, color: Color(0xFF9AB0AD)) : const SizedBox()),
        ]),
      ),
    );
  }
}

class KV extends StatelessWidget {
  const KV(this.k, this.v, {super.key, this.big = false, this.color = C.ink});
  final String k, v;
  final bool big;
  final Color color;
  @override
  Widget build(BuildContext context) {
    if (big) {
      return Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.only(top: 10),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.line))),
        child: Row(children: [Expanded(child: Tr(k, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))), Tr(v, style: Tx.d(22))]),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Tr(k, style: const TextStyle(fontSize: 15, color: C.muted))),
        const SizedBox(width: 12),
        Flexible(child: Tr(v, textAlign: TextAlign.right, style: Tx.nums.copyWith(fontSize: 15, fontWeight: FontWeight.w600, color: color))),
      ]),
    );
  }
}

// ============================================================ inputs

class Field extends StatelessWidget {
  const Field({super.key, required this.label, required this.controller, this.hint, this.help, this.required = false, this.keyboard, this.maxLength, this.caps = TextCapitalization.none, this.error, this.formatters, this.onChanged, this.autofocus = false, this.lines = 1});
  final String label;
  final TextEditingController controller;
  final String? hint, help, error;
  final bool required;
  final TextInputType? keyboard;
  final int? maxLength;
  final TextCapitalization caps;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final int lines;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Tr(required ? '${tr(label)} *' : label, style: Tx.label),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          keyboardType: keyboard,
          maxLength: maxLength,
          textCapitalization: caps,
          inputFormatters: formatters,
          onChanged: onChanged,
          autofocus: autofocus,
          minLines: lines,
          maxLines: lines,
          style: const TextStyle(fontSize: 16.5, color: C.ink),
          decoration: InputDecoration(hintText: hint == null ? null : tr(hint!), errorText: error == null ? null : tr(error!), counterText: '', helperText: help == null ? null : tr(help!), helperMaxLines: 3, helperStyle: Tx.small),
        ),
      ]);
}

/// Indian mobile number with +91 in front.
class PhoneField extends StatelessWidget {
  const PhoneField({super.key, required this.controller, this.label = 'Mobile number', this.error, this.autofocus = false, this.help, this.onChanged});
  final TextEditingController controller;
  final String label;
  final String? error, help;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Tr(label, style: Tx.label),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          autofocus: autofocus,
          keyboardType: TextInputType.phone,
          maxLength: 10,
          onChanged: onChanged,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: Tx.nums.copyWith(fontSize: 18, color: C.ink, letterSpacing: 0.5),
          decoration: InputDecoration(
            counterText: '',
            errorText: error == null ? null : tr(error!),
            helperText: help == null ? null : tr(help!),
            helperMaxLines: 3,
            helperStyle: Tx.small,
            hintText: '98765 43210',
            prefixIcon: const Padding(padding: EdgeInsets.only(left: 16, right: 8), child: Tr('+91', style: TextStyle(fontSize: 18, color: C.muted))),
            prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
          ),
        ),
      ]);
}

bool validPhone(String s) => RegExp(r'^[6-9]\d{9}$').hasMatch(s.trim());

/// Segmented choice (one of a few).
class Seg<V> extends StatelessWidget {
  const Seg({super.key, required this.options, required this.value, required this.onChanged});
  final List<(V, String)> options;
  final V value;
  final ValueChanged<V> onChanged;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: C.segBack, borderRadius: BorderRadius.circular(26)),
        child: Row(children: [
          for (final (v, t) in options)
            Expanded(
              child: Semantics(
                selected: v == value,
                button: true,
                child: GestureDetector(
                  onTap: () => onChanged(v),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: v == value ? C.surface : Colors.transparent, borderRadius: BorderRadius.circular(21)),
                    child: Tr(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: v == value ? FontWeight.w600 : FontWeight.w500, color: v == value ? C.ink : C.muted)),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// Pills for choosing one or several.
class Pills<V> extends StatelessWidget {
  const Pills({super.key, required this.options, required this.selected, required this.onTap});
  final List<(V, String)> options;
  final Set<V> selected;
  final ValueChanged<V> onTap;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (v, t) in options)
          Semantics(
            selected: selected.contains(v),
            button: true,
            child: Material(
              color: selected.contains(v) ? C.ink : C.surface,
              shape: StadiumBorder(side: BorderSide(color: selected.contains(v) ? C.ink : C.line, width: 1.5)),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => onTap(v),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  child: Tr(t, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: selected.contains(v) ? Colors.white : C.ink)),
                ),
              ),
            ),
          ),
      ]);
}

/// − number + control.
class Counter extends StatelessWidget {
  const Counter({super.key, required this.value, required this.onChanged, this.min = 0, this.max = 10, this.unit, this.big = false});
  final int value, min, max;
  final ValueChanged<int> onChanged;
  final String? unit;
  final bool big;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        RoundBtn(Icons.remove_rounded, label: 'Less', size: big ? 56 : 44, onTap: value > min ? () => onChanged(value - 1) : null),
        SizedBox(
          width: big ? 110 : 64,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Tr('$value', textAlign: TextAlign.center, style: Tx.d(big ? 52 : 26)),
            if (unit != null) Tr(unit!, style: Tx.small),
          ]),
        ),
        RoundBtn(Icons.add_rounded, label: 'More', filled: true, size: big ? 56 : 44, onTap: value < max ? () => onChanged(value + 1) : null),
      ]);
}

class SwitchRow extends StatelessWidget {
  const SwitchRow({super.key, required this.title, this.sub, required this.value, required this.onChanged});
  final String title;
  final String? sub;
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: InkWell(
          onTap: onChanged == null ? null : () => onChanged!(!value),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Tr(title, style: Tx.strong),
                  if (sub != null) Padding(padding: const EdgeInsets.only(top: 2), child: Tr(sub!, style: Tx.small)),
                ]),
              ),
              const SizedBox(width: 12),
              Switch(value: value, onChanged: onChanged),
            ]),
          ),
        ),
      );
}

class CheckRow extends StatelessWidget {
  const CheckRow({super.key, required this.value, required this.onChanged, required this.child});
  final bool value;
  final ValueChanged<bool> onChanged;
  final Widget child;
  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: InkWell(
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 28, height: 28, child: Checkbox(value: value, onChanged: (v) => onChanged(v ?? false))),
              const SizedBox(width: 10),
              Expanded(child: Padding(padding: const EdgeInsets.only(top: 3), child: child)),
            ]),
          ),
        ),
      );
}

// ============================================================ loading data

/// Loads data from the server and shows it, with retry on errors and pull-to-refresh.
class Loader extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder, this.title});
  final Future<Json> Function() load;
  final Widget Function(BuildContext context, Json data, Future<void> Function() reload) builder;
  final String? title;
  @override
  State<Loader> createState() => LoaderState();
}

class LoaderState extends State<Loader> {
  Json? _data;
  ApiException? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    if (_data == null) setState(() => _loading = true);
    try {
      final d = await widget.load();
      if (!mounted) return;
      setState(() {
        _data = d;
        _error = null;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
      if (_data != null) toast(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_data != null) return widget.builder(context, _data!, reload);
    if (_loading) {
      return Scaffold(body: SafeArea(child: Column(children: [if (widget.title != null) Head(widget.title!), const Expanded(child: Center(child: CircularProgressIndicator()))])));
    }
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          if (widget.title != null) Head(widget.title!),
          Expanded(child: ErrorView(message: _error?.message ?? 'Could not load.', onRetry: reload)),
        ]),
      ),
    );
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, required this.onRetry});
  final String message;
  final Future<void> Function() onRetry;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_rounded, size: 44, color: C.muted),
            const SizedBox(height: 12),
            P(message, center: true, color: C.ink, size: 16),
            const SizedBox(height: 16),
            Btn('Try again', onTap: onRetry, expand: false, kind: BtnKind.ghost, height: 48),
          ]),
        ),
      );
}

class Empty extends StatelessWidget {
  const Empty({super.key, required this.text, this.icon = Icons.water_drop_outlined, this.action});
  final String text;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
        child: Column(children: [
          Icon(icon, size: 36, color: C.inkSoft),
          const SizedBox(height: 10),
          P(text, center: true),
          if (action != null) Padding(padding: const EdgeInsets.only(top: 12), child: action!),
        ]),
      );
}

// ============================================================ sheets and dialogs

Future<T?> sheet<T>(BuildContext context, Widget Function(BuildContext) build) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 22), child: build(ctx)),
      ),
    );

Future<bool> confirm(BuildContext context, {required String title, required String text, String ok = 'Yes', String cancel = 'Cancel', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: C.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Tr(title, style: Tx.d(22)),
      content: Tr(text, style: Tx.body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Tr(cancel, style: const TextStyle(color: C.ink, fontWeight: FontWeight.w600))),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Tr(ok, style: TextStyle(color: danger ? C.redText : C.teal, fontWeight: FontWeight.w700))),
      ],
    ),
  );
  return r ?? false;
}

Future<T?> push<T>(BuildContext context, Widget page) => Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));

/// Replaces everything with [page] (after login, logout, setup).
void goRoot(Widget page) => navigatorKey.currentState?.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => page), (_) => false);

// ============================================================ tabs

class TabItem {
  const TabItem(this.icon, this.label, this.page, {this.badge = 0, this.center = false});
  final IconData icon;
  final String label;
  final Widget page;
  final int badge;
  /// The larger orange tab in the middle (customer Business).
  final bool center;
}

/// Bottom tabs used by both apps.
class TabsShell extends StatefulWidget {
  const TabsShell({super.key, required this.tabs, this.dark = false, this.initial = 0});
  final List<TabItem> tabs;
  final bool dark;
  final int initial;
  @override
  State<TabsShell> createState() => TabsShellState();
}

class TabsShellState extends State<TabsShell> {
  late int index = widget.initial;
  void go(int i) => setState(() => index = i);
  @override
  Widget build(BuildContext context) {
    final bg = widget.dark ? C.navy : C.surface;
    final on = widget.dark ? C.marigold : C.teal;
    final off = widget.dark ? C.inkSoft : C.muted;
    return Scaffold(
      body: IndexedStack(index: index, children: [for (final t in widget.tabs) t.page]),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(color: bg, border: widget.dark ? null : const Border(top: BorderSide(color: C.line))),
        child: SafeArea(
          top: false,
          child: Row(children: [
            for (var i = 0; i < widget.tabs.length; i++)
              Expanded(
                child: Semantics(
                  selected: i == index,
                  button: true,
                  label: tr(widget.tabs[i].label),
                  child: InkWell(
                    onTap: () => setState(() => index = i),
                    child: Padding(
                      padding: EdgeInsets.only(top: widget.tabs[i].center ? 4 : 9, bottom: 10),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Badge(
                          isLabelVisible: widget.tabs[i].badge > 0,
                          backgroundColor: C.marigold,
                          textColor: const Color(0xFF2B1A00),
                          label: Tr('${widget.tabs[i].badge}'),
                          child: widget.tabs[i].center
                              ? Container(
                                  width: 50,
                                  height: 50,
                                  margin: const EdgeInsets.only(top: 0),
                                  decoration: BoxDecoration(color: C.orange, shape: BoxShape.circle, border: Border.all(color: i == index ? C.navy : Colors.white, width: 3)),
                                  child: Icon(widget.tabs[i].icon, size: 26, color: Colors.white),
                                )
                              : AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: 52,
                                  height: 30,
                                  decoration: BoxDecoration(color: i == index ? on.withValues(alpha: 0.14) : Colors.transparent, borderRadius: BorderRadius.circular(15)),
                                  child: Icon(widget.tabs[i].icon, size: 22, color: i == index ? on : off),
                                ),
                        ),
                        const SizedBox(height: 3),
                        ExcludeSemantics(child: Tr(widget.tabs[i].label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: i == index ? FontWeight.w600 : FontWeight.w500, color: widget.tabs[i].center ? C.orange : (i == index ? on : off)))),
                      ]),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Set by the app to save the language on the server too.
void Function(String)? onLangChanged;

/// Language choice sheet, from Account. The screens change at once.
Future<void> chooseLanguage(BuildContext context) => sheet<void>(
      context,
      (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Tr('Choose the app language', style: Tx.d(24)),
        const SizedBox(height: 6),
        const Tr('You can change it any time in Account.', style: Tx.small),
        const SizedBox(height: 14),
        for (final (code, label) in const [('gu', 'ગુજરાતી'), ('hi', 'हिन्दी'), ('en', 'English')])
          ListTile(
            contentPadding: EdgeInsets.zero,
            selected: lang.value == code,
            leading: Icon(lang.value == code ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: lang.value == code ? C.teal : C.muted),
            title: Text(label, style: Tx.strong),
            subtitle: code == 'hi' ? const Text('Hindi screens are coming soon; English is shown until then.', style: Tx.small) : null,
            onTap: () async {
              await setLang(code);
              onLangChanged?.call(code);
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
      ]),
    );
