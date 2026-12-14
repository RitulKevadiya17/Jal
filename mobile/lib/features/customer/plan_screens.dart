import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/app_state.dart';
import '../../data/models.dart';
import '../../data/remote.dart';
import '../../data/rules.dart';

// =====================================================================
// 26 My Plan
// =====================================================================
const _card = Color(0xFF0C2445);
const _cardLine = Color(0xFF1B3D63);
const _soft = Color(0xFFC9D6E4);

BoxDecoration _box({Gradient? gradient}) => BoxDecoration(
      color: gradient == null ? _card : null,
      gradient: gradient,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: _cardLine),
    );

class MyPlanScreen extends ConsumerWidget {
  const MyPlanScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final rules = ref.watch(rulesProvider);
    final ctrl = ref.read(appProvider.notifier);
    final sub = s.subscription;

    final header = <Widget>[
      Row(children: [
        const JalLogo(size: 24),
        const Spacer(),
        NotifBell(onTap: () => context.push('/c/notifications')),
      ]),
      const Gap(8),
      Text('My Plan', style: sora(28, color: Colors.white)),
      const Text('Your water plan at a glance', style: TextStyle(color: _soft, fontSize: 15)),
      const Gap(10),
    ];

    if (sub == null) {
      return TabPage(onRefresh: ref.read(appProvider.notifier).refreshQuiet, children: [
        ...header,
        Container(
          padding: const EdgeInsets.all(20),
          decoration: _box(),
          child: Column(children: [
            const JarGauge(left: 0, total: 27, width: 90),
            const Gap(14),
            Text('No plan yet', style: sora(20, color: Colors.white)),
            const Gap(6),
            const Text('Pick a delivery partner and a plan to start getting water.', textAlign: TextAlign.center, style: TextStyle(color: _soft, fontSize: 14.5)),
            const Gap(16),
            GradButton(label: 'Choose a plan', onTap: () => context.push(s.partnerId == null ? '/c/partners' : '/c/plans')),
          ]),
        ),
      ]);
    }

    final premium = sub.tier == Tier.premium;
    final next = ctrl.nextDelivery();
    final bill = Bill.compute(
      rules: rules,
      planPrice: sub.plan.price,
      mode: s.jallinkBenefits ? SaveMode.referral : SaveMode.instant,
      useCredit: s.jallinkBenefits,
      creditAvailable: s.creditAvailable,
    );
    final received = s.credits.where((e) => e.amount > 0).fold(0, (a, e) => a + e.amount);
    final pct = (sub.jarsLeft / sub.plan.jars * 100).round();

    Widget fact(IconData icon, String label, Widget value) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            decoration: BoxDecoration(color: const Color(0xFF0B2342).withValues(alpha: 0.85), borderRadius: BorderRadius.circular(12), border: Border.all(color: _cardLine)),
            child: Row(children: [
              Icon(icon, color: JalColors.cyan, size: 26),
              const SizedBox(width: 6),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 11.5)),
                  value,
                ]),
              ),
            ]),
          ),
        );

    return TabPage(onRefresh: ref.read(appProvider.notifier).refreshQuiet, children: [
      ...header,
      // ---------------- current plan ----------------
      Container(
        decoration: _box(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0B2A4F), Color(0xFF0E3F70)])),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          const Positioned(right: -18, top: -10, child: Opacity(opacity: 0.9, child: JarIllustration(width: 70))),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Text('Current Plan', style: TextStyle(color: _soft, fontSize: 14)),
                const Spacer(),
                Pill(sub.paused ? 'Paused' : 'Active', tone: sub.paused ? Tone.gold : Tone.ok, solid: true),
                const SizedBox(width: 64),
              ]),
              Text('${premium ? 'Premium' : 'Standard'} Plan', style: sora(24, color: Colors.white, weight: FontWeight.w800)),
              Text(premium ? 'Second Floor & Above' : 'Ground Floor + First Floor', style: const TextStyle(color: _soft, fontSize: 14.5)),
              const Gap(10),
              Row(children: [
                fact(Icons.water_drop_rounded, 'Bottles', Text('${sub.plan.jars}', style: sora(19, color: Colors.white))),
                const SizedBox(width: 6),
                fact(Icons.currency_rupee_rounded, 'Plan Price', Text(rs(sub.plan.price), style: sora(19, color: Colors.white))),
                const SizedBox(width: 6),
                fact(Icons.calendar_month_rounded, 'Validity', Text.rich(TextSpan(children: [
                  TextSpan(text: '${sub.plan.validityDays}', style: sora(19, color: Colors.white)),
                  const TextSpan(text: ' Days', style: TextStyle(color: Colors.white, fontSize: 13)),
                ]))),
              ]),
              const Gap(12),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Bottles Remaining', style: TextStyle(color: _soft, fontSize: 14)),
                    const Gap(8),
                    Bar(sub.jarsLeft / sub.plan.jars, height: 12, gradient: const LinearGradient(colors: [Color(0xFF3FE0F5), Color(0xFF1AA7E8)])),
                  ]),
                ),
                const SizedBox(width: 16),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    TextSpan(text: '${sub.jarsLeft}', style: sora(24, color: JalColors.cyan)),
                    TextSpan(text: ' / ${sub.plan.jars}', style: sora(24, color: Colors.white)),
                  ])),
                  Text('$pct%', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ]),
              ]),
              const Gap(8),
              Text('Plan started on ${dateFull(sub.startsOn)}   |   Ends on ${dateFull(sub.endsOn)}', style: const TextStyle(color: _soft, fontSize: 12)),
            ]),
          ),
        ]),
      ),
      const Gap(12),
      // ---------------- referral benefits ----------------
      Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(colors: [Color(0xFFFFE9A6), Color(0xFFFFF4D6), Color(0xFFFFE7A0)]),
        ),
        child: Column(children: [
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: const Color(0xFF1B1405), borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.redeem_rounded, color: Color(0xFFF5C451)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text('My Referral Benefits', style: sora(17, color: const Color(0xFF1B1405)))),
            GestureDetector(
              onTap: () => context.go('/c/benefits'),
              child: const Row(children: [
                Text('View Details', style: TextStyle(color: Color(0xFF1B1405), fontWeight: FontWeight.w600, fontSize: 13)),
                Icon(Icons.chevron_right_rounded, size: 18, color: Color(0xFF1B1405)),
              ]),
            ),
          ]),
          const Gap(8),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(10)),
            child: IntrinsicHeight(
              child: Row(children: [
                Expanded(
                  child: Column(children: [
                    const Text('Available Benefit', style: TextStyle(color: Color(0xFF1B1405), fontWeight: FontWeight.w600, fontSize: 13)),
                    Text(rs(s.creditAvailable), style: sora(25, color: const Color(0xFF1AA7E8), weight: FontWeight.w800)),
                  ]),
                ),
                const VerticalDivider(color: Color(0xFFD8C690), width: 1),
                Expanded(
                  child: Column(children: [
                    const Text('Total Received', style: TextStyle(color: Color(0xFF1B1405), fontWeight: FontWeight.w600, fontSize: 13)),
                    Text(rs(received), style: sora(25, color: const Color(0xFF0D2440), weight: FontWeight.w800)),
                  ]),
                ),
              ]),
            ),
          ),
          const Gap(6),
          const Text('This benefit will be used to reduce your next plan cost.', style: TextStyle(color: Color(0xFF1B1405), fontSize: 12)),
        ]),
      ),
      const Gap(12),
      // ---------------- next plan estimate ----------------
      Container(
        padding: const EdgeInsets.all(14),
        decoration: _box(gradient: const LinearGradient(colors: [Color(0xFF0B2A4F), Color(0xFF0C3157)])),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const IconSquare(Icons.calculate_rounded, color: Color(0xFF0B2342), iconColor: JalColors.cyan, size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(children: [
              Row(children: [
                Expanded(child: Text('Next Plan Estimate', style: sora(17, color: Colors.white))),
                GestureDetector(
                  onTap: () => toast(context, s.jallinkBenefits ? 'Referral credit comes off automatically' : 'Direct Delivery gets the ${rules.instantDiscountPct}% instant discount'),
                  child: const Icon(Icons.info_outline_rounded, color: Colors.white),
                ),
              ]),
              const Gap(6),
              _row('Plan Price (Same Plan)', rs(sub.plan.price)),
              if (bill.instantDiscount > 0) _row('Instant Discount (${rules.instantDiscountPct}%)', '- ${rs(bill.instantDiscount)}', green: true),
              if (s.jallinkBenefits) _row('Referral Benefit to be used', '- ${rs(bill.creditUsed)}', green: true),
              const Divider(color: _cardLine, height: 14),
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('You Pay', style: sora(18, color: Colors.white)),
                    const Text('Estimated next recharge amount', style: TextStyle(color: _soft, fontSize: 12.5)),
                  ]),
                ),
                Text(rs(bill.total), style: sora(28, color: JalColors.cyan, weight: FontWeight.w800)),
              ]),
            ]),
          ),
        ]),
      ),
      const Gap(12),
      // ---------------- actions ----------------
      Row(children: [
        _Action(const Icon(Icons.payment_rounded, color: JalColors.cyan, size: 34), 'Recharge Plan', () => context.push('/c/plans')),
        const SizedBox(width: 8),
        _Action(const Icon(Icons.swap_horiz_rounded, color: JalColors.cyan, size: 34), 'Change Plan', () => context.push('/c/plan/change')),
        const SizedBox(width: 8),
        _Action(const CircleAvatar(radius: 17, backgroundColor: Color(0xFF22B8F0), child: Icon(Icons.pause_rounded, color: Color(0xFF0B2342))), 'Pause Plan', () => context.push('/c/skip')),
        const SizedBox(width: 8),
        _Action(const CircleAvatar(radius: 17, backgroundColor: Color(0xFFF05252), child: Icon(Icons.close_rounded, color: Colors.white)), 'Cancel Plan', () => context.push('/c/plan/cancel')),
      ]),
      const Gap(10),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: _Tap(
              onTap: () => context.push('/c/delivery'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [
                  Icon(Icons.calendar_month_rounded, color: JalColors.cyan, size: 28),
                  SizedBox(width: 8),
                  Expanded(child: Text('Upcoming Delivery', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14))),
                  Icon(Icons.chevron_right_rounded, color: Colors.white),
                ]),
                const Gap(12),
                const Text('Next Delivery Date', style: TextStyle(color: _soft, fontSize: 12.5)),
                Text(next == null ? '—' : dateFull(next), style: sora(17, color: Colors.white)),
                const Gap(8),
                Pill(next == null ? 'Not scheduled' : 'Scheduled', tone: next == null ? Tone.gold : Tone.ok, outline: true),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _Tap(
              onTap: () => context.push('/c/partner/${s.partnerId}'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [
                  Icon(Icons.local_shipping_rounded, color: JalColors.cyan, size: 26),
                  SizedBox(width: 8),
                  Expanded(child: Text('My Delivery Partner', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14))),
                  Icon(Icons.chevron_right_rounded, color: Colors.white),
                ]),
                const Gap(10),
                Row(children: [
                  const PersonAvatar(size: 44),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.partner?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
                      Row(children: [
                        const Icon(Icons.location_on_rounded, color: JalColors.cyan, size: 13),
                        Expanded(child: Text(s.partner?.area ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 11.5))),
                      ]),
                    ]),
                  ),
                ]),
                const Gap(8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: JalColors.cyan),
                    minimumSize: const Size.fromHeight(36),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => toast(context, 'Calling ${s.partner?.name ?? 'partner'}…'),
                  icon: const Icon(Icons.call_rounded, size: 18, color: JalColors.cyan),
                  label: const Text('Call'),
                ),
              ]),
            ),
          ),
        ]),
      ),
      const Gap(10),
      _Tap(
        onTap: () => context.push('/c/history'),
        child: const Row(children: [
          Icon(Icons.description_rounded, color: JalColors.cyan, size: 34),
          SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Plan & Delivery History', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
              Text('View your past plan recharges, deliveries and payments.', style: TextStyle(color: _soft, fontSize: 12.5)),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: Colors.white),
        ]),
      ),
    ]);
  }

  Widget _row(String k, String v, {bool green = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(k, style: const TextStyle(color: _soft, fontSize: 14.5))),
          Text(v, style: TextStyle(color: green ? const Color(0xFF22C55E) : Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
        ]),
      );
}

class _Tap extends StatelessWidget {
  const _Tap({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: _card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: _cardLine)),
        child: InkWell(borderRadius: BorderRadius.circular(16), onTap: onTap, child: Padding(padding: const EdgeInsets.all(12), child: child)),
      );
}

class _Action extends StatelessWidget {
  const _Action(this.icon, this.label, this.onTap);
  final Widget icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Expanded(
        child: Material(
          color: _card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: _cardLine)),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: SizedBox(
              height: 92,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                icon,
                const Gap(8),
                Text(label, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w500)),
              ]),
            ),
          ),
        ),
      );
}

// =====================================================================
// 27 Change plan
// =====================================================================
class ChangePlanScreen extends ConsumerStatefulWidget {
  const ChangePlanScreen({super.key});
  @override
  ConsumerState<ChangePlanScreen> createState() => _ChangePlanScreenState();
}

class _ChangePlanScreenState extends ConsumerState<ChangePlanScreen> {
  Tier _tier = Tier.standard;
  int _plan = 1;
  bool _now = false;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final sub = s.subscription;
    final catalog = s.planCatalog ?? (s.partnerId == null ? null : ref.watch(partnerDetailProvider(s.partnerId!)).valueOrNull?.$2);
    final plans = catalog?[_tier] ?? const <PlanOption>[];
    if (plans.isEmpty) {
      return const AppPage(title: 'Change plan', children: [Gap(60), Center(child: CircularProgressIndicator())]);
    }
    if (_plan >= plans.length) _plan = plans.length - 1;
    final unusedValue = sub == null ? 0 : sub.jarsLeft * sub.plan.perJar;
    return AppPage(
      title: 'Change plan',
      subtitle: sub == null ? null : 'Now: ${sub.plan.jars} bottles · ${rs(sub.plan.price)}',
      bottom: FilledButton(
        onPressed: () {
          ref.read(appProvider.notifier).changePlanNextRecharge(_plan, _tier);
          if (_now) {
            context.push('/c/checkout');
          } else {
            toast(context, 'Change saved for your next recharge');
            context.pop();
          }
        },
        child: Text(_now ? 'Continue to pay' : 'Save change'),
      ),
      children: [
        Segmented<Tier>(options: const [(Tier.standard, 'Standard'), (Tier.premium, 'Premium')], value: _tier, onChanged: (t) => setState(() => _tier = t)),
        const Gap(12),
        for (var i = 0; i < plans.length; i++)
          OptionCard(
            title: '${plans[i].jars} bottles',
            subtitle: '${rs2(plans[i].perJar)} a bottle',
            selected: _plan == i,
            onTap: () => setState(() => _plan = i),
            trailing: Text(rs(plans[i].price), style: sora(17, color: context.c.text)),
          ),
        const FieldLabel('When should it start?'),
        OptionCard(title: 'At my next recharge', subtitle: 'Your current bottles carry on as they are.', selected: !_now, onTap: () => setState(() => _now = false)),
        OptionCard(
          title: 'Right away',
          subtitle: '${sub?.jarsLeft ?? 0} unused bottles are valued at ${rs(unusedValue)} and put toward the new plan.',
          selected: _now,
          onTap: () => setState(() => _now = true),
        ),
      ],
    );
  }
}

// =====================================================================
// 28 Cancel plan
// =====================================================================
class CancelPlanScreen extends ConsumerStatefulWidget {
  const CancelPlanScreen({super.key});
  @override
  ConsumerState<CancelPlanScreen> createState() => _CancelPlanScreenState();
}

class _CancelPlanScreenState extends ConsumerState<CancelPlanScreen> {
  int? _reason;
  static const _reasons = ['Moving house', 'Price', 'Delivery problems', 'Water quality', 'Switching supplier', 'Other'];

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final c = context.c;
    final sub = s.subscription;
    final refund = sub == null ? 0 : sub.jarsLeft * sub.plan.perJar;
    return AppPage(
      title: 'Cancel plan',
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.danger, foregroundColor: Colors.white),
          onPressed: _reason == null
              ? null
              : () {
                  ref.read(appProvider.notifier).cancelPlan();
                  toast(context, 'Plan cancelled. Refund of ${rs(refund)} started');
                  context.go('/c/home');
                },
          child: Text(_reason == null ? 'Pick a reason to continue' : 'Cancel plan and refund ${rs(refund)}'),
        ),
        const Gap(10),
        OutlinedButton(onPressed: () => context.pop(), child: const Text('Keep my plan')),
      ]),
      children: [
        AppCard(
          color: c.primarySoft,
          child: Row(children: [
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Need a break instead?', style: TextStyle(fontWeight: FontWeight.w600)),
                Muted('Pause up to 15 days and keep your bottles.'),
              ]),
            ),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: () => context.push('/c/skip'), child: const Text('Pause')),
          ]),
        ),
        const FieldLabel('Why are you cancelling?'),
        ChoiceChips(labels: _reasons, selected: _reason == null ? const {} : {_reason!}, onTap: (i) => setState(() => _reason = i)),
        const Gap(16),
        AppCard(
          child: Column(children: [
            KV('Unused bottles', '${sub?.jarsLeft ?? 0} × ${rs2(sub?.plan.perJar ?? 0)}'),
            const KV('Cancellation fee', '₹0'),
            KV('Refund', rs(refund), total: true),
            const Gap(8),
            Muted('To your original payment method in 5–7 working days. Your ${rs(s.creditAvailable)} referral credit stays in your account.'),
          ]),
        ),
      ],
    );
  }
}

// =====================================================================
// 29 History
// =====================================================================
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  int _tab = 0;
  Map<String, dynamic>? _data;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    Api.instance.get('/me/history').then((j) {
      if (mounted) setState(() => (_data = j as Map<String, dynamic>, _loading = false));
    }).catchError((Object e) {
      if (mounted) setState(() => _loading = false);
      showAppMessage(e is ApiException ? e.message : 'Could not load history');
    });
  }

  @override
  Widget build(BuildContext context) {
    String d(String iso) => dayShort(DateTime.parse(iso));
    final deliveries = ((_data?['deliveries'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final orders = ((_data?['orders'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final rows = switch (_tab) {
      0 => [
          for (final x in deliveries)
            (
              d('${x['date']}'),
              '${x['jars']} bottle${x['jars'] == 1 ? '' : 's'}',
              switch ('${x['status']}') { 'delivered' || 'completed' => 'Delivered', 'skipped' => 'Skipped', 'scheduled' => 'Scheduled', final o => o },
              switch ('${x['status']}') { 'delivered' || 'completed' => Tone.ok, 'skipped' => Tone.muted, _ => Tone.sky },
            ),
        ],
      1 => [
          for (final o in orders.where((o) => o['type'] == 'plan'))
            ('${o['jar_count']} bottles', '${d('${o['created_at']}'.substring(0, 10))} · order ${o['order_no']}', '${o['status']}', o['status'] == 'paid' ? Tone.ok : Tone.gold),
        ],
      _ => [
          for (final o in orders)
            ('${rs(o['total'] as int)} · ${o['type']}', '${d('${o['created_at']}'.substring(0, 10))} · ${o['order_no']}', '${o['status']}', o['status'] == 'paid' ? Tone.ok : Tone.gold),
        ],
    };
    return AppPage(
      title: 'Plan & delivery history',
      children: [
        Segmented<int>(options: const [(0, 'Deliveries'), (1, 'Plans'), (2, 'Payments')], value: _tab, onChanged: (v) => setState(() => _tab = v)),
        const Gap(14),
        if (_loading) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
        if (!_loading && rows.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Muted('Nothing here yet.', align: TextAlign.center)),
        ListGroup(children: [
          for (final (t, sub, status, tone) in rows)
            RowTile(
              icon: _tab == 2 ? Icons.receipt_long_outlined : Icons.water_drop_outlined,
              tone: tone,
              title: t,
              subtitle: sub,
              trailing: Pill(status, tone: tone),
              onTap: null,
            ),
        ]),
      ],
    );
  }
}
