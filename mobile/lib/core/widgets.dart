import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'theme.dart';

// =====================================================================
// Brand
// =====================================================================

/// Gradient water drop (logo mark).
class DropMark extends StatelessWidget {
  const DropMark({super.key, this.size = 40});
  final double size;
  @override
  Widget build(BuildContext context) => ShaderMask(
        shaderCallback: (r) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF6FE7FF), Color(0xFF1A8FE8), Color(0xFF0B5FC9)],
        ).createShader(r),
        child: Icon(Icons.water_drop_rounded, size: size, color: Colors.white),
      );
}

/// "JalLink / Pure Water. Pure Life." logo used at the top of the main tabs.
class JalLogo extends StatelessWidget {
  const JalLogo({super.key, this.size = 26, this.tagline = true, this.color = Colors.white});
  final double size;
  final bool tagline;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        DropMark(size: size * 1.55),
        const SizedBox(width: 4),
        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('JalLink', style: sora(size, weight: FontWeight.w800, color: color, height: 1.05)),
          if (tagline) Text('Pure Water. Pure Life.', style: TextStyle(fontSize: size * 0.42, color: color.withValues(alpha: 0.9), height: 1.2)),
        ]),
      ]);
}

/// Bell with red count badge.
class NotifBell extends StatelessWidget {
  const NotifBell({super.key, this.count = 0, this.onTap, this.color = Colors.white});
  final int count;
  final VoidCallback? onTap;
  final Color color;
  @override
  Widget build(BuildContext context) => InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Stack(alignment: Alignment.center, children: [
            Icon(Icons.notifications_none_rounded, size: 28, color: color),
            if (count >= 0)
              Positioned(
                top: 4,
                right: 4,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(color: const Color(0xFFF04438), borderRadius: BorderRadius.circular(8), border: Border.all(color: JalColors.navy, width: 1.5)),
                  alignment: Alignment.center,
                  child: count > 0
                      ? Text('$count', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700))
                      : const SizedBox(width: 4, height: 4),
                ),
              ),
          ]),
        ),
      );
}

// =====================================================================
// Layout
// =====================================================================

/// Detail page: dark navy top bar ("←  Title") and a light white body, like the
/// Business, Profile, Wallet and Account pages in the reference. Pass [dark] for the
/// few detail pages that stay dark in the reference (Give a Level, Refer a partner).
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    this.title,
    this.subtitle,
    required this.children,
    this.bottom,
    this.showBack = true,
    this.padding,
    this.dark = false,
    this.trailing,
    this.top,
  });
  final String? title, subtitle;
  final List<Widget> children;
  final Widget? bottom;
  /// Fixed (non-scrolling) block above the list, e.g. a map that needs its own drag gestures.
  final Widget? top;
  final bool showBack, dark;
  final EdgeInsets? padding;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final body = Builder(builder: (context) {
      final c = context.c;
      return Container(
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: dark ? null : const BorderRadius.vertical(top: Radius.circular(18)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          if (top != null) top!,
          Expanded(
            child: ListView(
              padding: padding ?? const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: children,
            ),
          ),
          if (bottom != null)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: BoxDecoration(color: c.bg, border: Border(top: BorderSide(color: c.line))),
              child: SafeArea(top: false, child: bottom!),
            ),
        ]),
      );
    });
    return Scaffold(
      backgroundColor: JalColors.navy,
      body: Column(children: [
        Container(
          color: JalColors.navy,
          child: SafeArea(
            bottom: false,
            child: title == null ? const SizedBox(height: 4) : TopBar(title: title!, subtitle: subtitle, showBack: showBack, trailing: trailing),
          ),
        ),
        Expanded(child: Theme(data: dark ? AppTheme.dark : AppTheme.light, child: body)),
      ]),
    );
  }
}

/// "←  Title" bar in white on navy.
class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.title, this.subtitle, this.showBack = true, this.trailing});
  final String title;
  final String? subtitle;
  final bool showBack;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 12, 12),
      child: Row(children: [
        if (showBack)
          IconButton(
            tooltip: 'Back',
            onPressed: () {
              if (context.canPop()) context.pop();
            },
            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 26),
          )
        else
          const SizedBox(width: 12),
        const SizedBox(width: 4),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: sora(20, color: Colors.white), maxLines: 1, overflow: TextOverflow.ellipsis),
            if (subtitle != null) Text(subtitle!, style: const TextStyle(fontSize: 13, color: Color(0xFFB7C8DA))),
          ]),
        ),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

/// Kept for screens that still use it inside a body.
class BackHeader extends StatelessWidget {
  const BackHeader({super.key, required this.title, this.subtitle, this.showBack = true, this.trailing});
  final String title;
  final String? subtitle;
  final bool showBack;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => TopBar(title: title, subtitle: subtitle, showBack: showBack, trailing: trailing);
}

/// Main-tab page on navy: scrolling content under an optional header.
class TabPage extends StatelessWidget {
  const TabPage({super.key, required this.children, this.padding, this.onRefresh});
  final List<Widget> children;
  final EdgeInsets? padding;
  /// Pull down to reload from the server.
  final Future<void> Function()? onRefresh;
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: JalColors.navy,
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF0A2341), JalColors.navy, JalColors.navy]),
          ),
          child: SafeArea(
            bottom: false,
            child: Theme(
              data: AppTheme.dark,
              child: onRefresh == null
                  ? ListView(padding: padding ?? const EdgeInsets.fromLTRB(14, 6, 14, 24), children: children)
                  : RefreshIndicator(
                      color: JalColors.cyan,
                      backgroundColor: JalColors.navy2,
                      onRefresh: onRefresh!,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: padding ?? const EdgeInsets.fromLTRB(14, 6, 14, 24),
                        children: children,
                      ),
                    ),
            ),
          ),
        ),
      );
}

/// Forces the light (white card) look for a block placed on a navy screen,
/// like the white cards on the customer Home.
class LightZone extends StatelessWidget {
  const LightZone({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Theme(data: AppTheme.light, child: child);
}

class SquareIconButton extends StatelessWidget {
  const SquareIconButton({super.key, required this.icon, this.onTap, this.tooltip, this.color, this.badge = false, this.size = 44, this.label});
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color? color;
  final bool badge;
  final double size;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Tooltip(
      message: tooltip ?? '',
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: c.line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            width: label == null ? size : size + 8,
            height: label == null ? size : size + 8,
            child: Stack(alignment: Alignment.center, children: [
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 21, color: color ?? c.text),
                if (label != null) Text(label!, style: TextStyle(fontSize: 10.5, color: c.text, fontWeight: FontWeight.w500)),
              ]),
              if (badge)
                Positioned(
                  top: 9,
                  right: 10,
                  child: Container(width: 8, height: 8, decoration: BoxDecoration(color: c.danger, shape: BoxShape.circle)),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class Gap extends StatelessWidget {
  const Gap(this.size, {super.key});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(height: size, width: size);
}

// =====================================================================
// Surfaces
// =====================================================================

class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.onTap, this.color, this.padding = const EdgeInsets.all(14), this.borderColor, this.margin, this.gradient, this.radius = 16});
  final Widget child;
  final VoidCallback? onTap;
  final Color? color, borderColor;
  final EdgeInsets padding;
  final EdgeInsets? margin;
  final Gradient? gradient;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final light = !c.isDark;
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: gradient == null ? (color ?? c.surface) : null,
          gradient: gradient,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: borderColor ?? (color == null && gradient == null ? c.line : Colors.transparent), width: borderColor != null ? 1.5 : 1),
          boxShadow: light && color == null && gradient == null
              ? [BoxShadow(color: const Color(0xFF0D2440).withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 3))]
              : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// Hero card with the brand gradient (white text).
class HeroCard extends StatelessWidget {
  const HeroCard({super.key, required this.child, this.gradient});
  final Widget child;
  final Gradient? gradient;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: gradient ?? LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.heroA, c.heroB]),
      ),
      child: DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: child),
    );
  }
}

enum Tone { primary, sky, gold, danger, ok, muted, purple }

extension ToneColors on Tone {
  (Color, Color) colors(JalColors c) => switch (this) {
        Tone.primary => (c.primarySoft, c.primary),
        Tone.sky => (c.skySoft, c.sky),
        Tone.gold => (c.goldSoft, c.gold),
        Tone.danger => (c.dangerSoft, c.danger),
        Tone.ok => (c.okSoft, c.ok),
        Tone.muted => (c.surface2, c.muted),
        Tone.purple => (c.purpleSoft, c.purple),
      };
}

/// Soft tinted icon tile.
class IconChip extends StatelessWidget {
  const IconChip(this.icon, {super.key, this.tone = Tone.primary, this.size = 40});
  final IconData icon;
  final Tone tone;
  final double size;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = tone.colors(context.c);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(size * 0.28)),
      child: Icon(icon, color: fg, size: size * 0.52),
    );
  }
}

/// Solid coloured icon square with a white icon (the reference's section icons).
class IconSquare extends StatelessWidget {
  const IconSquare(this.icon, {super.key, required this.color, this.size = 44, this.circle = false, this.iconColor = Colors.white});
  final IconData icon;
  final Color color, iconColor;
  final double size;
  final bool circle;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(color, Colors.white, 0.18)!, color]),
          borderRadius: circle ? null : BorderRadius.circular(size * 0.26),
          shape: circle ? BoxShape.circle : BoxShape.rectangle,
        ),
        child: Icon(icon, color: iconColor, size: size * 0.54),
      );
}

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.tone = Tone.ok, this.icon, this.solid = false, this.outline = false});
  final String label;
  final Tone tone;
  final IconData? icon;
  final bool solid, outline;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = tone.colors(context.c);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: solid ? fg : (outline ? fg.withValues(alpha: 0.14) : bg),
        borderRadius: BorderRadius.circular(99),
        border: outline ? Border.all(color: fg, width: 1.2) : null,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 13, color: solid ? Colors.white : fg), const SizedBox(width: 4)],
        Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: solid ? (tone == Tone.ok ? const Color(0xFF06331A) : Colors.white) : fg)),
      ]),
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar(this.initials, {super.key, this.size = 42, this.tone = Tone.sky, this.color});
  final String initials;
  final double size;
  final Tone tone;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = tone.colors(context.c);
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: color ?? bg,
      child: Text(initials, style: TextStyle(color: color == null ? fg : Colors.white, fontWeight: FontWeight.w700, fontSize: size * 0.36)),
    );
  }
}

/// Person avatar (photo slot): circle with a person glyph, used where the reference shows a photo.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({super.key, this.size = 52, this.color = const Color(0xFF2F7BEF)});
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color.lerp(color, Colors.white, 0.25)!, color])),
        child: Icon(Icons.person_rounded, color: Colors.white, size: size * 0.62),
      );
}

// =====================================================================
// Text helpers
// =====================================================================

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 10),
      child: Row(children: [
        Expanded(child: Text(text, style: sora(17, color: context.c.text))),
        if (action != null)
          GestureDetector(
            onTap: onAction,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(action!, style: TextStyle(color: context.c.isDark ? context.c.text : context.c.primary, fontWeight: FontWeight.w600, fontSize: 14)),
              Icon(Icons.chevron_right_rounded, size: 18, color: context.c.isDark ? context.c.text : context.c.primary),
            ]),
          ),
      ]),
    );
  }
}

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key, this.required = false});
  final String text;
  final bool required;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 7),
        child: Text.rich(TextSpan(children: [
          TextSpan(text: text, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: context.c.text)),
          if (required) TextSpan(text: ' *', style: TextStyle(color: context.c.danger, fontWeight: FontWeight.w700)),
        ])),
      );
}

class Hint extends StatelessWidget {
  const Hint(this.text, {super.key, this.icon = Icons.info_outline_rounded});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 16, color: context.c.muted),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, height: 1.45, color: context.c.muted))),
        ]),
      );
}

/// Blue "i" info box (reference: light-blue panel with info circle).
class InfoBox extends StatelessWidget {
  const InfoBox(this.text, {super.key, this.tone = Tone.primary, this.icon = Icons.info_rounded});
  final String text;
  final Tone tone;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = tone.colors(context.c);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: fg, size: 22),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(fontSize: 13, height: 1.4, color: context.c.text))),
      ]),
    );
  }
}

class Muted extends StatelessWidget {
  const Muted(this.text, {super.key, this.size = 13, this.align});
  final String text;
  final double size;
  final TextAlign? align;
  @override
  Widget build(BuildContext context) => Text(text, textAlign: align, style: TextStyle(fontSize: size, color: context.c.muted, height: 1.4));
}

/// Key/value row used in bills and summaries.
class KV extends StatelessWidget {
  const KV(this.k, this.v, {super.key, this.total = false, this.positive = false, this.valueColor});
  final String k, v;
  final bool total, positive;
  final Color? valueColor;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (total) {
      return Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.only(top: 12),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line))),
        child: Row(children: [
          Expanded(child: Text(k, style: sora(17, color: c.text))),
          Text(v, style: sora(19, color: valueColor ?? c.text)),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(child: Text(k, style: TextStyle(color: c.muted, fontSize: 14.5))),
        Text(v, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: valueColor ?? (positive ? c.ok : c.text))),
      ]),
    );
  }
}

// =====================================================================
// Lists
// =====================================================================

class ListGroup extends StatelessWidget {
  const ListGroup({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) items.add(Divider(height: 1, thickness: 1, color: c.line, indent: 64));
      items.add(children[i]);
    }
    return Container(
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
      clipBehavior: Clip.antiAlias,
      child: Material(type: MaterialType.transparency, child: Column(children: items)),
    );
  }
}

class RowTile extends StatelessWidget {
  const RowTile({super.key, this.icon, this.leading, required this.title, this.subtitle, this.trailing, this.onTap, this.tone = Tone.primary, this.titleColor, this.chevron = true, this.solidIcon});
  final IconData? icon;
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Tone tone;
  final Color? titleColor;
  final bool chevron;
  final Color? solidIcon;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(children: [
          if (leading != null)
            leading!
          else if (icon != null)
            solidIcon != null ? IconSquare(icon!, color: solidIcon!, size: 42) : IconChip(icon!, tone: tone),
          if (leading != null || icon != null) const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: titleColor ?? c.text)),
              if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2), child: Muted(subtitle!)),
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          if (trailing == null && onTap != null && chevron) Icon(Icons.chevron_right_rounded, color: c.muted),
        ]),
      ),
    );
  }
}

// =====================================================================
// Inputs
// =====================================================================

class Segmented<T> extends StatelessWidget {
  const Segmented({super.key, required this.options, required this.value, required this.onChanged});
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line)),
      child: Row(children: [
        for (final (v, label) in options)
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(v),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: 40,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: v == value ? c.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: v == value ? c.primaryInk : c.muted)),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Pill tabs (Overview / Levels / Rewards / History).
class TabPills extends StatelessWidget {
  const TabPills({super.key, required this.labels, required this.selected, required this.onTap});
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line)),
      child: Row(children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: GestureDetector(
              onTap: () => onTap(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: i == selected && c.isDark ? cyanGradient : null,
                  color: i == selected && !c.isDark ? c.primary : null,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: i == selected ? c.primaryInk : c.text)),
              ),
            ),
          ),
      ]),
    );
  }
}

class ChoiceChips extends StatelessWidget {
  const ChoiceChips({super.key, required this.labels, required this.selected, required this.onTap});
  final List<String> labels;
  final Set<int> selected;
  final ValueChanged<int> onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (var i = 0; i < labels.length; i++)
        GestureDetector(
          onTap: () => onTap(i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: selected.contains(i) ? c.primary : c.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: selected.contains(i) ? c.primary : c.line),
            ),
            child: Text(labels[i],
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: selected.contains(i) ? c.primaryInk : c.text)),
          ),
        ),
    ]);
  }
}

/// Radio card: whole card is the tap target.
class OptionCard extends StatelessWidget {
  const OptionCard({super.key, required this.title, this.subtitle, required this.selected, this.onTap, this.trailing, this.leading, this.disabled = false});
  final String title;
  final String? subtitle;
  final bool selected, disabled;
  final VoidCallback? onTap;
  final Widget? trailing, leading;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Opacity(
        opacity: disabled ? 0.62 : 1,
        child: Material(
          color: selected ? c.primarySoft : c.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: selected ? c.primary : c.line, width: 1.5)),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: disabled ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                leading ?? RadioDot(selected: selected),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: c.text)),
                    if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2), child: Muted(subtitle!)),
                  ]),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class RadioDot extends StatelessWidget {
  const RadioDot({super.key, required this.selected, this.color, this.size = 22});
  final bool selected;
  final Color? color;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final col = color ?? c.primary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: selected ? col : c.muted, width: 2)),
      padding: const EdgeInsets.all(3),
      child: selected ? DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: col)) : null,
    );
  }
}

class Stepper2 extends StatelessWidget {
  const Stepper2({super.key, required this.value, required this.onChanged, this.min = 1, this.max = 99});
  final int value, min, max;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    Widget b(String s, int to) => SizedBox(
          width: 44,
          height: 44,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(44, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            onPressed: to < min || to > max ? null : () => onChanged(to),
            child: Text(s, style: const TextStyle(fontSize: 20)),
          ),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      b('−', value - 1),
      SizedBox(width: 48, child: Text('$value', textAlign: TextAlign.center, style: sora(22, color: context.c.text))),
      b('+', value + 1),
    ]);
  }
}

InputDecoration fieldDecoration(BuildContext context, {String? hint, Widget? prefix, Widget? suffix}) {
  final c = context.c;
  OutlineInputBorder b(Color col, [double w = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: col, width: w));
  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(color: c.muted),
    filled: true,
    fillColor: c.surface,
    prefixIcon: prefix,
    suffixIcon: suffix,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
    enabledBorder: b(c.line),
    focusedBorder: b(c.primary, 1.6),
    border: b(c.line),
  );
}

/// Cyan gradient button for navy screens.
class GradButton extends StatelessWidget {
  const GradButton({super.key, required this.label, this.onTap, this.icon, this.trailingIcon, this.height = 54, this.gradient = cyanGradient, this.textColor = const Color(0xFF052033)});
  final String label;
  final VoidCallback? onTap;
  final IconData? icon, trailingIcon;
  final double height;
  final Gradient gradient;
  final Color textColor;
  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(height / 2.6),
          boxShadow: enabled ? [BoxShadow(color: JalColors.cyan.withValues(alpha: 0.28), blurRadius: 18, offset: const Offset(0, 6))] : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(height / 2.6),
            onTap: onTap,
            child: SizedBox(
              height: height,
              width: double.infinity,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (icon != null) ...[Icon(icon, color: textColor, size: 22), const SizedBox(width: 10)],
                Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: sora(17, color: textColor, weight: FontWeight.w700)))),
                if (trailingIcon != null) ...[const SizedBox(width: 10), Icon(trailingIcon, color: textColor, size: 22)],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Coloured gradient stat tile (partner "Today's Orders Summary", "Referral Summary").
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.color, required this.icon, required this.value, required this.label, this.sub, this.width, this.onTap, this.selected = false});
  final Color color;
  final IconData icon;
  final String value, label;
  final String? sub;
  final double? width;
  final VoidCallback? onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.55), color.withValues(alpha: 0.22)]),
          border: Border.all(color: color.withValues(alpha: selected ? 1 : 0.7), width: selected ? 2 : 1),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, color: Color.lerp(color, Colors.white, 0.35), size: 26),
                const SizedBox(height: 4),
                Text(value, style: sora(24, color: Colors.white)),
                Text(label, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.2)),
                if (sub != null) Text(sub!, textAlign: TextAlign.center, style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 11.5)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// Progress, jar gauge and jar illustration
// =====================================================================

class Bar extends StatelessWidget {
  const Bar(this.value, {super.key, this.color, this.height = 8, this.gradient});
  final double value;
  final Color? color;
  final double height;
  final Gradient? gradient;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final v = value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: Stack(children: [
          Container(color: c.isDark ? const Color(0xFF1C3A5A) : c.surface2),
          FractionallySizedBox(
            widthFactor: v,
            child: Container(
              decoration: BoxDecoration(
                color: gradient == null ? (color ?? c.primary) : null,
                gradient: gradient,
                borderRadius: BorderRadius.circular(height / 2),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The JalLink jar: water level animates in and gently moves.
class JarGauge extends StatefulWidget {
  const JarGauge({super.key, required this.left, required this.total, this.width = 90, this.glass = false});
  final int left, total;
  final double width;
  /// Glass look (blue body, white cap) for illustrations.
  final bool glass;
  @override
  State<JarGauge> createState() => _JarGaugeState();
}

class _JarGaugeState extends State<JarGauge> with SingleTickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final level = widget.total == 0 ? 0.0 : widget.left / widget.total;
    final reduce = MediaQuery.of(context).disableAnimations;
    return Semantics(
      label: '${widget.left} of ${widget.total} jars left',
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: level),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => AnimatedBuilder(
          animation: _wave,
          builder: (context, _) => CustomPaint(
            size: Size(widget.width, widget.width * 1.5),
            painter: _JarPainter(level: v, phase: reduce ? 0 : _wave.value, c: c, glass: widget.glass),
          ),
        ),
      ),
    );
  }
}

class _JarPainter extends CustomPainter {
  _JarPainter({required this.level, required this.phase, required this.c, required this.glass});
  final double level, phase;
  final JalColors c;
  final bool glass;

  Path _body(Size s) {
    final w = s.width, h = s.height;
    return Path()
      ..moveTo(w * .37, h * .12)
      ..lineTo(w * .63, h * .12)
      ..lineTo(w * .63, h * .18)
      ..quadraticBezierTo(w * .86, h * .23, w * .86, h * .36)
      ..lineTo(w * .86, h * .88)
      ..quadraticBezierTo(w * .86, h * .97, w * .72, h * .97)
      ..lineTo(w * .28, h * .97)
      ..quadraticBezierTo(w * .14, h * .97, w * .14, h * .88)
      ..lineTo(w * .14, h * .36)
      ..quadraticBezierTo(w * .14, h * .23, w * .37, h * .18)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size s) {
    final body = _body(s);
    canvas.drawPath(body, Paint()..color = glass ? const Color(0xFFBFE6FF).withValues(alpha: 0.55) : (c.isDark ? const Color(0xFF12324F) : const Color(0xFFE8F2FB)));
    canvas.save();
    canvas.clipPath(body);
    final top = s.height * .26, bottom = s.height * .97;
    final y = bottom - (bottom - top) * level;
    final wave = Path()..moveTo(0, y);
    for (double x = 0; x <= s.width; x += 2) {
      wave.lineTo(x, y + math.sin((x / s.width * 2 * math.pi) + phase * 2 * math.pi) * 2.6);
    }
    wave
      ..lineTo(s.width, s.height)
      ..lineTo(0, s.height)
      ..close();
    canvas.drawPath(
      wave,
      Paint()
        ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF6FE3FF), Color(0xFF1C86D0)])
            .createShader(Rect.fromLTWH(0, y, s.width, bottom - y)),
    );
    // ribs
    final rib = Paint()
      ..color = Colors.white.withValues(alpha: 0.25)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    for (final f in [0.48, 0.64, 0.8]) {
      canvas.drawLine(Offset(s.width * .14, s.height * f), Offset(s.width * .86, s.height * f), rib);
    }
    canvas.drawLine(Offset(s.width * .27, math.max(y + 10, s.height * .4)), Offset(s.width * .27, s.height * .86),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.45)
          ..strokeWidth = s.width * .05
          ..strokeCap = StrokeCap.round);
    canvas.restore();
    canvas.drawPath(body, Paint()
      ..color = glass ? Colors.white.withValues(alpha: 0.7) : (c.isDark ? const Color(0xFF2B5A83) : const Color(0xFFB9D3EA))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(s.width * .37, s.height * .02, s.width * .26, s.height * .09), const Radius.circular(4)),
        Paint()..color = const Color(0xFF1C6FE0));
  }

  @override
  bool shouldRepaint(covariant _JarPainter old) => old.level != level || old.phase != phase || old.c != c;
}

/// Decorative jar with water splash, for banners ("Pure Water At Your Doorstep").
class JarIllustration extends StatelessWidget {
  const JarIllustration({super.key, this.width = 110});
  final double width;
  @override
  Widget build(BuildContext context) {
    final h = width * 1.5;
    return SizedBox(
      width: width * 1.3,
      height: h,
      child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
        // splash rings
        Positioned(
          bottom: 0,
          child: Container(
            width: width * 1.25,
            height: width * 0.34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(width),
              gradient: RadialGradient(colors: [const Color(0xFF8FE3FF).withValues(alpha: 0.9), const Color(0xFF2B9BEA).withValues(alpha: 0.0)]),
            ),
          ),
        ),
        JarGauge(left: 9, total: 10, width: width, glass: true),
        for (final (dx, dy, r) in const [(-0.55, -0.3, 6.0), (0.55, -0.45, 5.0), (0.6, 0.05, 7.0), (-0.6, 0.15, 4.0), (0.42, -0.62, 3.5)])
          Align(
            alignment: Alignment(dx, dy),
            child: Container(
              width: r * 2,
              height: r * 2,
              decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFBDEBFF).withValues(alpha: 0.9), border: Border.all(color: Colors.white.withValues(alpha: 0.8))),
            ),
          ),
        Positioned(
          right: -2,
          bottom: h * 0.08,
          child: Transform.rotate(angle: -0.5, child: const Icon(Icons.eco_rounded, color: Color(0xFF3DBE5B), size: 30)),
        ),
        Align(
          alignment: const Alignment(0, 0.38),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.water_drop_rounded, color: const Color(0xFF1C6FE0), size: width * 0.16),
            Text('JalLink', style: sora(width * 0.13, color: const Color(0xFF0D3F8F), weight: FontWeight.w800)),
          ]),
        ),
      ]),
    );
  }
}

// =====================================================================
// Feedback helpers
// =====================================================================

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
}

Future<bool> confirmSheet(BuildContext context, {required String title, required String body, required String confirm, String cancel = 'Cancel', bool danger = false}) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.white,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => Theme(
      data: AppTheme.light,
      child: Builder(builder: (ctx) {
        final c = ctx.c;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: sora(20, color: c.text)),
              const SizedBox(height: 8),
              Muted(body, size: 15),
              const SizedBox(height: 20),
              FilledButton(
                style: danger ? FilledButton.styleFrom(backgroundColor: c.danger, foregroundColor: Colors.white) : null,
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(confirm),
              ),
              const SizedBox(height: 10),
              OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancel)),
            ]),
          ),
        );
      }),
    ),
  );
  return r ?? false;
}
