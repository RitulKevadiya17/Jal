import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/app_state.dart';
import '../../data/connection.dart';
import '../../data/models.dart';
import 'buy_screens.dart' show ConnectionSteps;

/// Customer Home. Before the first plan: "No active delivery scheduled" layout.
/// With a plan: partner, service, plan, next delivery, issue window, my plan, bulk order.
class CustomerHomeScreen extends ConsumerWidget {
  const CustomerHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final conn = ref.watch(connectionProvider);
    final mine = conn.customerPhone == s.phone && conn.partnerId == s.partnerId;
    final waiting = s.subscription != null && mine && conn.status == ConnStatus.requested;
    final justAccepted = mine && conn.status == ConnStatus.accepted && conn.firstDelivery != null && conn.firstDelivery!.isAfter(DateTime.now());
    final declined = conn.customerPhone == s.phone && (conn.status == ConnStatus.declined || conn.status == ConnStatus.cancelled);
    return TabPage(
      onRefresh: ref.read(appProvider.notifier).refreshQuiet,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
      children: [
        const HomeHeader(),
        const Gap(10),
        if (declined) ...[
          const LightZone(child: _DeclinedCard()),
          const Gap(10),
          const _NewHome(),
        ] else if (waiting)
          const LightZone(child: _WaitingCard())
        else if (s.subscription != null) ...[
          if (justAccepted) ...[const LightZone(child: _AcceptedBanner()), const Gap(10)],
          const _ActiveHome(),
        ] else
          const _NewHome(),
      ],
    );
  }
}

String greeting() {
  final h = DateTime.now().hour;
  return h < 12 ? 'Good Morning' : (h < 17 ? 'Good Afternoon' : 'Good Evening');
}

/// Logo · greeting + city · bell · avatar.
class HomeHeader extends ConsumerWidget {
  const HomeHeader({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final first = s.name.split(' ').first;
    final active = s.subscription != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 0, 0),
      child: Row(children: [
        const JalLogo(size: 21),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(greeting(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFC9D6E4), fontSize: 12)),
            Text(first, maxLines: 1, overflow: TextOverflow.ellipsis, style: sora(17, color: Colors.white)),
            if (active)
              InkWell(
                onTap: () => context.push('/c/addresses'),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.location_on_rounded, color: Colors.white, size: 13),
                  const SizedBox(width: 2),
                  Flexible(child: Text(ref.watch(appProvider.select((s) => s.address?.area)) ?? 'Set your address', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11.5))),
                  Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 15),
                ]),
              ),
          ]),
        ),
        if (active) NotifBell(count: 0, onTap: () => context.push('/c/notifications')),
        const SizedBox(width: 4),
        GestureDetector(
          onTap: () => context.go('/c/account'),
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFF6FDCFF), Color(0xFF27B5EE)])),
            child: Text(first.isEmpty ? 'A' : first[0], style: sora(18, color: const Color(0xFF0A2A4A))),
          ),
        ),
      ]),
    );
  }
}

// =====================================================================
// New customer (no plan yet)
// =====================================================================
class _NewHome extends ConsumerWidget {
  const _NewHome();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final nextStep = s.partnerId == null ? '/c/partners' : '/c/plans';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // hero
      Container(
        padding: const EdgeInsets.fromLTRB(18, 18, 6, 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFF1C4C78)),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0B2A4F), Color(0xFF0F4C86), Color(0xFF0B2E58)]),
        ),
        child: Row(children: [
          Expanded(
            flex: 11,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: const Color(0xFF15426E), borderRadius: BorderRadius.circular(20)),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.water_drop_rounded, color: JalColors.cyan, size: 16),
                  SizedBox(width: 6),
                  Text('Your Water Delivery', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
                ]),
              ),
              const Gap(12),
              Text('No active delivery scheduled', style: sora(22, color: Colors.white, height: 1.15, weight: FontWeight.w800)),
              const Gap(8),
              const Text('Stay hydrated! Set up your next delivery now.', style: TextStyle(color: Color(0xFFD5E3F1), fontSize: 13.5, height: 1.35)),
              const Gap(14),
              GradButton(label: 'Schedule Delivery', icon: Icons.calendar_month_outlined, trailingIcon: Icons.chevron_right_rounded, height: 46, onTap: () => context.push(nextStep)),
            ]),
          ),
          const Expanded(flex: 8, child: FittedBox(child: JarIllustration(width: 110))),
        ]),
      ),
      const Gap(14),
      Row(children: [
        _ActionTile(color: const Color(0xFF2563EB), icon: Icons.person_pin_circle_rounded, title: 'Find Delivery Partner', sub: 'Choose your partner', onTap: () => context.push('/c/partners')),
        const SizedBox(width: 8),
        _ActionTile(color: const Color(0xFF16A34A), icon: Icons.calendar_month_rounded, title: 'Delivery Schedule', sub: 'Daily / Alternate / Custom', onTap: () => context.push(s.partnerId == null ? '/c/partners' : '/c/schedule')),
        const SizedBox(width: 8),
        _ActionTile(color: const Color(0xFF7C4DFF), icon: Icons.receipt_long_rounded, title: 'Plans & Benefits', sub: 'JalLink or Direct', onTap: () => context.push(nextStep)),
        const SizedBox(width: 8),
        _ActionTile(color: const Color(0xFFF59E0B), icon: Icons.groups_rounded, title: 'Refer & Earn', sub: 'Your 3 slots\n(5% + 5% + 5%)', onTap: () => context.go('/c/benefits')),
      ]),
      const Gap(14),
      LightZone(
        child: Builder(builder: (context) {
          final c = context.c;
          return AppCard(
            padding: const EdgeInsets.all(16),
            child: IntrinsicHeight(
              child: Row(children: [
                Expanded(
                  flex: 3,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const IconSquare(Icons.event_note_rounded, color: Color(0xFF1AA7E8), size: 42, circle: true),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Next Delivery', style: sora(17, color: c.text)),
                        Text('No delivery scheduled', style: TextStyle(color: c.text, fontSize: 13.5)),
                        const Gap(12),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 12), shape: const StadiumBorder()),
                          onPressed: () => context.push(s.partnerId == null ? '/c/partners' : '/c/schedule'),
                          child: const FittedBox(child: Text('Set Schedule')),
                        ),
                      ]),
                    ),
                  ]),
                ),
                VerticalDivider(color: c.line, width: 20),
                Expanded(
                  flex: 2,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(Icons.description_outlined, color: c.text),
                      const SizedBox(width: 8),
                      Expanded(child: Text('Your Plan', style: TextStyle(fontWeight: FontWeight.w700, color: c.text, fontSize: 15))),
                    ]),
                    const Gap(10),
                    Text('Not Selected', style: TextStyle(color: c.text, fontSize: 13.5)),
                    const Gap(8),
                    GestureDetector(
                      onTap: () => context.push(nextStep),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('View Plans', style: TextStyle(color: c.primary, fontWeight: FontWeight.w600)),
                        Icon(Icons.arrow_forward_rounded, color: c.primary, size: 16),
                      ]),
                    ),
                  ]),
                ),
              ]),
            ),
          );
        }),
      ),
      const Gap(12),
      Container(
        height: 104,
        padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(colors: [Color(0xFFEAF6FF), Color(0xFFBFE6FF), Color(0xFF7CC8F5)]),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('Stay Healthy\nStay Hydrated', style: sora(19, color: const Color(0xFF0D2E5C), height: 1.1, weight: FontWeight.w800)),
              const Gap(4),
              const Text('Pure Water for a Better Tomorrow', style: TextStyle(color: Color(0xFF0D2E5C), fontSize: 12.5)),
            ]),
          ),
          const Icon(Icons.local_drink_rounded, size: 62, color: Color(0xFF2B9BEA)),
          const Icon(Icons.eco_rounded, size: 24, color: Color(0xFF3DBE5B)),
        ]),
      ),
    ]);
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({required this.color, required this.icon, required this.title, required this.sub, required this.onTap});
  final Color color;
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Expanded(
        child: Material(
          color: const Color(0xFF0C2445),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFF1B3D63))),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox(
              height: 168,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                child: Column(children: [
                  IconSquare(icon, color: color, size: 46, circle: true),
                  const Gap(8),
                  Text(title, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13, height: 1.2)),
                  const Gap(4),
                  Text(sub, textAlign: TextAlign.center, maxLines: 3, style: const TextStyle(color: Color(0xFFB7C8DA), fontSize: 11, height: 1.25)),
                ]),
              ),
            ),
          ),
        ),
      );
}

// =====================================================================
// Active customer
// =====================================================================
class _ActiveHome extends ConsumerWidget {
  const _ActiveHome();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const LightZone(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _HeroBanner(),
        Gap(10),
        _PartnerCard(),
        Gap(10),
        _ServiceCard(),
        Gap(10),
        _PlanPickerCard(),
        Gap(10),
        _NextDeliveryCard(),
        Gap(10),
        _IssueCard(),
        Gap(10),
        _MyPlanCard(),
        Gap(10),
        _BulkCard(),
      ]),
    );
  }
}

/// White section card with the reference's soft shadow.
class _Section extends StatelessWidget {
  const _Section({required this.child, this.color, this.padding = const EdgeInsets.all(14), this.onTap, this.gradient});
  final Widget child;
  final Color? color;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Gradient? gradient;
  @override
  Widget build(BuildContext context) => AppCard(radius: 18, padding: padding, onTap: onTap, color: color, gradient: gradient, child: child);
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner();
  @override
  Widget build(BuildContext context) {
    Widget badge(IconData i, String t) => Column(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, border: Border.all(color: const Color(0xFF2E8BEA), width: 1.5)),
            child: Icon(i, size: 18, color: i == Icons.eco_rounded ? const Color(0xFF3DBE5B) : const Color(0xFF1F63E6)),
          ),
          const SizedBox(height: 3),
          Text(t, style: const TextStyle(fontSize: 10.5, color: Color(0xFF0D2440), fontWeight: FontWeight.w500)),
        ]);
    return Container(
      height: 196,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFF4FAFF), Color(0xFFCDEBFF), Color(0xFF6DBEF2)]),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        const Positioned(right: -4, bottom: -6, child: JarIllustration(width: 116)),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 0, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Pure Water\nAt Your Doorstep', style: sora(23, color: const Color(0xFF0B1F3E), height: 1.08, weight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text('Safe. Healthy. Convenient.', style: TextStyle(fontSize: 13.5, color: Color(0xFF0B1F3E), fontWeight: FontWeight.w500)),
            const Spacer(),
            Row(children: [
              badge(Icons.verified_user_outlined, 'Safe & Pure'),
              const SizedBox(width: 14),
              badge(Icons.water_drop_outlined, 'Regular Delivery'),
              const SizedBox(width: 14),
              badge(Icons.eco_rounded, 'Better Health'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _PartnerCard extends ConsumerWidget {
  const _PartnerCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final p = ref.watch(appProvider.select((s) => s.partner));
    return _Section(
      child: Row(children: [
        Container(
          width: 100,
          height: 86,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), gradient: const LinearGradient(colors: [Color(0xFFE3F1FD), Color(0xFFBFDDF7)])),
          child: const Icon(Icons.delivery_dining_rounded, size: 62, color: Color(0xFF1F63E6)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('My Delivery Partner', style: sora(16.5, color: c.text))),
              if (p != null) const Pill('Partner Selected', tone: Tone.ok),
            ]),
            Text('Choose or change your delivery partner', style: TextStyle(color: c.primary, fontSize: 12.5)),
            const Gap(8),
            Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.line)),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => context.push('/c/partners'),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(children: [
                    const PersonAvatar(size: 40),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p?.name ?? 'Choose a partner', style: TextStyle(fontWeight: FontWeight.w600, color: c.text, fontSize: 14)),
                        if (p != null)
                          Row(children: [
                            Icon(Icons.call_rounded, size: 14, color: c.primary),
                            const SizedBox(width: 4),
                            Text(p.phone, style: TextStyle(color: c.text, fontSize: 13)),
                          ]),
                      ]),
                    ),
                    Icon(Icons.chevron_right_rounded, color: c.text),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _ServiceCard extends ConsumerWidget {
  const _ServiceCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final benefits = ref.watch(appProvider.select((s) => s.jallinkBenefits));
    final ctrl = ref.read(appProvider.notifier);

    void explain(String title, String body) => showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          backgroundColor: Colors.white,
          builder: (_) => Theme(
            data: AppTheme.light,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: sora(19, color: const Color(0xFF0D2440))),
                const SizedBox(height: 8),
                Text(body, style: const TextStyle(fontSize: 15, height: 1.45, color: Color(0xFF5E7085))),
              ]),
            ),
          ),
        );

    Widget option({required bool selected, required Color bg, required Color border, required Widget art, required String title, required String sub, required VoidCallback onTap, required VoidCallback onInfo}) =>
        Expanded(
          child: Material(
            color: bg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: selected ? border : c.line, width: selected ? 1.6 : 1)),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
                child: Stack(children: [
                  Row(children: [
                    art,
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: c.text)),
                        const SizedBox(height: 3),
                        Text(sub, style: TextStyle(fontSize: 11.5, color: c.text, height: 1.3)),
                      ]),
                    ),
                    RadioDot(selected: selected, size: 20, color: c.primary),
                  ]),
                  Positioned(
                    right: -6,
                    top: -8,
                    child: IconButton(
                      visualDensity: VisualDensity.compact,
                      iconSize: 16,
                      onPressed: onInfo,
                      icon: Icon(Icons.info_outline_rounded, color: c.primary),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        );

    return _Section(
      child: Column(children: [
        Row(children: [
          const IconSquare(Icons.alt_route_rounded, color: Color(0xFF1F63E6), size: 46),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Choose Your Service', style: sora(16.5, color: c.text)),
              Text('Select how you want to continue', style: TextStyle(color: c.muted, fontSize: 13)),
            ]),
          ),
        ]),
        const Gap(12),
        Row(children: [
          option(
            selected: !benefits,
            bg: const Color(0xFFF1F7FE),
            border: c.primary,
            art: Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFDCEBFB)),
              child: const Icon(Icons.water_drop_rounded, color: Color(0xFF1F63E6), size: 26),
            ),
            title: 'Direct Delivery',
            sub: 'Only water delivery.\nNo referral benefits.',
            onTap: () => ctrl.setJallinkBenefits(false),
            onInfo: () => explain('Direct Delivery', 'You pay the plan price and get water delivered. Referral levels and credit are switched off.'),
          ),
          const SizedBox(width: 8),
          option(
            selected: benefits,
            bg: const Color(0xFFFFF6E2),
            border: c.primary,
            art: Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFFCD34D)),
              child: const Icon(Icons.redeem_rounded, color: Color(0xFFE11D48), size: 26),
            ),
            title: 'JalLink Benefits',
            sub: 'Water delivery +\nReferral Benefits',
            onTap: () => ctrl.setJallinkBenefits(true),
            onInfo: () => explain('JalLink Benefits', 'Water delivery plus referral levels: give up to 3 levels and receive up to 10. Credit from levels comes off your next plan.'),
          ),
        ]),
      ]),
    );
  }
}

class _PlanPickerCard extends ConsumerWidget {
  const _PlanPickerCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final s = ref.watch(appProvider);
    final ctrl = ref.read(appProvider.notifier);
    Widget tierTab(Tier t, String title, String sub) {
      final sel = s.tier == t;
      return Expanded(
        child: GestureDetector(
          onTap: () => ctrl.changePlanNextRecharge(s.planIndex, t),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: sel ? const Color(0xFFD6ECFD) : const Color(0xFFEEF2F6),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: sel ? const Color(0xFF8CC6F2) : Colors.transparent),
            ),
            child: Column(children: [
              Text(title, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, color: c.text)),
              Text(sub, style: TextStyle(fontSize: 10.5, color: c.text)),
            ]),
          ),
        ),
      );
    }

    return _Section(
      child: Column(children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const IconSquare(Icons.assignment_rounded, color: Color(0xFF7C3AED), size: 46),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Choose Your Plan', style: sora(16.5, color: c.text)),
              const Gap(8),
              Row(children: [
                tierTab(Tier.standard, 'Standard Plan', '(Ground + First Floor)'),
                const SizedBox(width: 8),
                tierTab(Tier.premium, 'Premium Plan', '(Second Floor & Above)'),
              ]),
            ]),
          ),
        ]),
        const Gap(12),
        Row(children: [
          for (var i = 0; i < s.plans.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: PlanTile(plan: s.plans[i], selected: i == s.planIndex, onTap: () => ctrl.changePlanNextRecharge(i, s.tier))),
          ],
        ]),
      ]),
    );
  }
}

/// "11 Bottles / 45 Days Validity / ₹330 / (₹30.00 / Bottle)" tile; selected tile is solid blue.
class PlanTile extends StatelessWidget {
  const PlanTile({super.key, required this.plan, required this.selected, this.onTap});
  final PlanOption plan;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = selected ? Colors.white : c.text;
    final sub = selected ? Colors.white.withValues(alpha: 0.85) : c.text;
    return Material(
      color: selected ? const Color(0xFF1F63E6) : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: selected ? const Color(0xFF1F63E6) : c.line)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${plan.jars} Bottles', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: fg))),
              RadioDot(selected: selected, size: 20, color: Colors.white),
            ]),
            Text('${plan.validityDays} Days', style: TextStyle(fontSize: 11.5, color: sub)),
            const Gap(8),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(rs(plan.price), style: sora(20, color: fg, weight: FontWeight.w800))),
            Text('${rs2(plan.perJar)}/bottle', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: sub)),
          ]),
        ),
      ),
    );
  }
}

class _NextDeliveryCard extends ConsumerWidget {
  const _NextDeliveryCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final s = ref.watch(appProvider);
    final ctrl = ref.read(appProvider.notifier);
    final next = ctrl.nextDelivery();
    final tomorrow = dateOf(DateTime.now().add(const Duration(days: 1)));
    final tomorrowScheduled = ctrl.upcomingDeliveryDays().contains(tomorrow);
    final tomorrowSkipped = s.skipped.contains(tomorrow);
    final canSkip = tomorrowScheduled && ctrl.canChange(tomorrow);
    final sub = s.subscription!;
    final tierName = sub.tier == Tier.premium ? 'Premium' : 'Standard';

    Future<void> skip() async {
      if (tomorrowSkipped) {
        ctrl.toggleSkip(tomorrow);
        toast(context, 'Tomorrow\'s delivery is back on');
        return;
      }
      final ok = await confirmSheet(context,
          title: 'Skip tomorrow\'s delivery?',
          body: "${s.partner?.name ?? 'Your partner'} won't come tomorrow and the bottle stays in your plan. You can undo until 8 PM today.",
          confirm: 'Skip delivery',
          cancel: 'Keep delivery');
      if (ok) {
        ctrl.toggleSkip(tomorrow);
        if (context.mounted) toast(context, 'Tomorrow\'s delivery skipped');
      }
    }

    return _Section(
      onTap: () => context.push('/c/delivery'),
      child: Column(children: [
        Row(children: [
          const IconSquare(Icons.event_note_rounded, color: Color(0xFF1F7FE6), size: 46),
          const SizedBox(width: 14),
          Expanded(child: Text('Next Delivery', style: sora(16.5, color: c.text))),
          Pill(next == null ? 'Not scheduled' : 'Scheduled', tone: next == null ? Tone.gold : Tone.ok),
        ]),
        const Gap(8),
        Row(children: [
          const SizedBox(width: 46, child: Icon(Icons.water_drop_rounded, color: Color(0xFF52A8F0), size: 40)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(next == null ? 'Nothing scheduled' : dayLong(next), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, color: c.text)),
              Text(s.schedule?.slot == null ? '08:00 AM - 11:00 AM' : _slotText(s.schedule!.slot), style: TextStyle(fontSize: 13, color: c.text)),
              Text('${s.schedule?.jarsPerDelivery ?? 1} bottle · ${sub.plan.jars}-bottle $tierName Plan', style: TextStyle(fontSize: 13, color: c.muted)),
            ]),
          ),
        ]),
        const Gap(10),
        Material(
          color: const Color(0xFFFDECEC),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: canSkip || tomorrowSkipped ? skip : () => toast(context, tomorrowScheduled ? 'Too late to skip tomorrow (cut-off 8 PM)' : 'No delivery tomorrow'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(children: [
                const Icon(Icons.event_busy_rounded, color: Color(0xFFE11D48), size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tomorrowSkipped ? 'Tomorrow Skipped' : "Skip Tomorrow's Delivery",
                        style: const TextStyle(color: Color(0xFFE11D48), fontWeight: FontWeight.w700, fontSize: 14)),
                    Text(tomorrowSkipped ? 'Tap to undo (until 8 PM today)' : "Don't need water tomorrow? Skip it today.",
                        style: TextStyle(fontSize: 12, color: c.text)),
                  ]),
                ),
                const Icon(Icons.chevron_right_rounded, color: Color(0xFFE11D48)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

String _slotText(String slot) => switch (slot) {
      '7–9 AM' => '07:00 AM - 09:00 AM',
      '9–11 AM' => '09:00 AM - 11:00 AM',
      '5–7 PM' => '05:00 PM - 07:00 PM',
      _ => slot,
    };

class _IssueCard extends StatelessWidget {
  const _IssueCard();
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return _Section(
      color: const Color(0xFFEFF6FE),
      padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
      child: Row(children: [
        Icon(Icons.schedule_rounded, color: c.primary, size: 38),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(TextSpan(children: [
              TextSpan(text: 'Delivery Issue ', style: TextStyle(fontWeight: FontWeight.w700, color: c.text, fontSize: 14)),
              TextSpan(text: 'Reporting (3 Hours)', style: TextStyle(fontWeight: FontWeight.w700, color: c.primary, fontSize: 14)),
            ])),
            const SizedBox(height: 2),
            Text('Report any problem up to 3 hours after delivery is confirmed.', style: TextStyle(fontSize: 11.5, color: c.text)),
          ]),
        ),
        const SizedBox(width: 6),
        OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 12), shape: const StadiumBorder(), backgroundColor: Colors.white),
          onPressed: () => context.push('/c/issue'),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [Text('Report Issue', style: TextStyle(fontSize: 13)), Icon(Icons.chevron_right_rounded, size: 18)]),
        ),
      ]),
    );
  }
}

class _MyPlanCard extends ConsumerWidget {
  const _MyPlanCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final s = ref.watch(appProvider);
    final sub = s.subscription!;
    final next = s.plan;
    Widget stat(String n, String l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(n, style: sora(20, color: c.text)),
          Text(l, style: TextStyle(fontSize: 12.5, color: c.text)),
        ]);
    return _Section(
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const IconSquare(Icons.assignment_rounded, color: Color(0xFF7C3AED), size: 46),
          const SizedBox(width: 12),
          Expanded(
            flex: 6,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('My Plan', style: sora(18, color: c.text)),
                const SizedBox(width: 8),
                Pill(sub.paused ? 'Paused' : 'Active', tone: sub.paused ? Tone.gold : Tone.ok),
              ]),
              const Gap(6),
              Text('${sub.tier == Tier.premium ? 'Premium' : 'Standard'} Plan', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: c.text)),
              Text('${sub.plan.jars} Bottles • ${sub.plan.validityDays} Days Validity', style: TextStyle(fontSize: 12.5, color: c.text)),
              const Gap(10),
              Bar(sub.jarsUsed / sub.plan.jars, height: 8, gradient: const LinearGradient(colors: [Color(0xFF0E9F6E), Color(0xFF22C55E)])),
              const Gap(10),
              Row(children: [
                Expanded(child: stat('${sub.jarsUsed}', 'Bottles Used')),
                Container(width: 1, height: 34, color: c.line),
                const SizedBox(width: 12),
                Expanded(child: stat('${sub.jarsLeft}', 'Bottles Remaining')),
              ]),
            ]),
          ),
          VerticalDivider(color: c.line, width: 20),
          Expanded(
            flex: 4,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              GestureDetector(
                onTap: () => context.go('/c/plan'),
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Text('View Plan', style: TextStyle(color: c.primary, fontWeight: FontWeight.w600, fontSize: 13)),
                  Icon(Icons.chevron_right_rounded, color: c.primary, size: 18),
                ]),
              ),
              const Gap(4),
              Text('Valid Till', style: TextStyle(fontSize: 12.5, color: c.text)),
              Text(dateFull(sub.endsOn), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: c.text)),
              Divider(color: c.line, height: 14),
              Text('Next Plan Amount', style: TextStyle(fontSize: 12.5, color: c.text)),
              Text(rs(next.price), style: sora(20, color: c.text)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _BulkCard extends StatelessWidget {
  const _BulkCard();
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return _Section(
      gradient: const LinearGradient(colors: [Color(0xFFE6F7EE), Color(0xFFF0FAF4)]),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      child: Row(children: [
        const SizedBox(
          width: 70,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Icon(Icons.water_drop_rounded, color: Color(0xFF5AB0F2), size: 20),
            Icon(Icons.water_drop_rounded, color: Color(0xFF2F8FE6), size: 30),
            Icon(Icons.water_drop_rounded, color: Color(0xFF5AB0F2), size: 20),
          ]),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Bulk Order', style: sora(16.5, color: c.text)),
            Text('Need extra bottles? Order anytime.', style: TextStyle(fontSize: 12.5, color: c.text, height: 1.3)),
          ]),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF15803D),
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: () => context.push('/c/bulk'),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.shopping_cart_outlined, size: 20),
            SizedBox(width: 6),
            Text('Order Now', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          ]),
        ),
      ]),
    );
  }
}

// =====================================================================
// First connection with the partner: waiting / accepted / declined
// =====================================================================
class _WaitingCard extends ConsumerWidget {
  const _WaitingCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final conn = ref.watch(connectionProvider);
    final p = conn.partner;
    final left = conn.respondBy!.difference(DateTime.now());
    final leftText = left.isNegative ? 'any moment' : '${left.inHours} h ${left.inMinutes % 60} min';
    return AppCard(
      radius: 18,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const IconSquare(Icons.hourglass_top_rounded, color: Color(0xFF1F63E6), size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Waiting for ${p?.name.split(' ').first ?? 'your partner'} to accept', style: sora(16.5, color: c.text)),
              Text('Answer due in $leftText', style: TextStyle(color: c.muted, fontSize: 13)),
            ]),
          ),
        ]),
        const Gap(12),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFFEFF6FE), borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Icon(Icons.lock_clock_rounded, color: c.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text('${rs(conn.amountHeld)} is on hold, not charged. You pay only when ${p?.name ?? 'the partner'} accepts.',
                  style: TextStyle(color: c.text, fontSize: 13)),
            ),
          ]),
        ),
        const ConnectionSteps(step: 1),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => toast(context, 'Calls ${p?.name ?? 'partner'} through a masked number'),
              icon: const Icon(Icons.call_rounded, size: 18),
              label: const Text('Call'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: c.danger, side: BorderSide(color: c.danger)),
              onPressed: () async {
                final ok = await confirmSheet(context,
                    title: 'Cancel this request?', body: 'The ${rs(conn.amountHeld)} hold is released right away.', confirm: 'Cancel request', cancel: 'Keep waiting', danger: true);
                if (!ok) return;
                await ref.read(appProvider.notifier).cancelRequest();
              },
              child: const Text('Cancel request'),
            ),
          ),
        ]),
        const Gap(8),
        Hint(isOnline
            ? '${ref.watch(appProvider.select((s) => s.partner?.name)) ?? 'Your delivery partner'} gets this request on their phone right away. This screen updates when they answer (pull down to refresh).'
            : 'Demo: Account › Logout › "I deliver water" › Use demo code. Ramesh sees your request on Today and can accept it. Then log back in with the same number.'),
      ]),
    );
  }
}

class _AcceptedBanner extends ConsumerWidget {
  const _AcceptedBanner();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final conn = ref.watch(connectionProvider);
    return AppCard(
      radius: 18,
      color: const Color(0xFFE6F7EE),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const IconSquare(Icons.check_rounded, color: Color(0xFF16A34A), size: 46, circle: true),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${conn.partner?.name ?? 'Your partner'} accepted!', style: sora(16.5, color: c.text)),
            const Gap(2),
            Text('First delivery ${dayLong(conn.firstDelivery!)}, 9–11 AM by ${conn.rider ?? 'the team'}. ${rs(conn.amountHeld)} charged.',
                style: TextStyle(color: c.text, fontSize: 13)),
            const Gap(6),
            Text('Keep your phone handy: show the QR or code to the rider at the door.', style: TextStyle(color: c.muted, fontSize: 12)),
          ]),
        ),
      ]),
    );
  }
}

class _DeclinedCard extends ConsumerWidget {
  const _DeclinedCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final conn = ref.watch(connectionProvider);
    final cancelled = conn.status == ConnStatus.cancelled;
    Future<void> next() async {
      await ref.read(appProvider.notifier).dropPendingPlan();
      ref.read(connectionProvider.notifier).clear();
      if (context.mounted) context.push('/c/partners');
    }

    return AppCard(
      radius: 18,
      color: const Color(0xFFFFF4E5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(cancelled ? 'Request cancelled' : "${conn.partner?.name ?? 'The partner'} can't take you right now",
            style: sora(16.5, color: c.text)),
        const Gap(4),
        Text(
          '${cancelled ? '' : 'Reason: ${conn.declineReason ?? 'not given'}. '}Your ${rs(conn.amountHeld)} hold has been released. Nothing was charged.',
          style: TextStyle(color: c.text, fontSize: 13),
        ),
        const Gap(10),
        FilledButton(onPressed: next, child: const Text('Choose another partner')),
      ]),
    );
  }
}
