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
import '../../data/remote.dart';

// =====================================================================
// 06 Find a partner
// =====================================================================
class PartnersScreen extends ConsumerStatefulWidget {
  const PartnersScreen({super.key});
  @override
  ConsumerState<PartnersScreen> createState() => _PartnersScreenState();
}

class _PartnersScreenState extends ConsumerState<PartnersScreen> {
  int _filter = 0;
  String _q = '';
  bool _waitlisted = false;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final async = ref.watch(partnersNearbyProvider);
    if (async.isLoading || async.hasError) {
      return AppPage(title: 'Find Delivery Partner', children: [
        const Gap(60),
        if (async.isLoading) const Center(child: CircularProgressIndicator()) else ...[
          Muted('${async.error}', align: TextAlign.center, size: 15),
          const Gap(12),
          OutlinedButton(onPressed: () => ref.invalidate(partnersNearbyProvider), child: const Text('Try again')),
        ],
      ]);
    }
    final (served, all) = async.requireValue;
    var list = all.where((p) => p.name.toLowerCase().contains(_q.toLowerCase()) || p.area.toLowerCase().contains(_q.toLowerCase())).toList();
    if (_filter == 1) list = list.where((p) => p.rating >= 4.5).toList();
    list.sort((a, b) => a.acceptingNew == b.acceptingNew ? a.km.compareTo(b.km) : (a.acceptingNew ? -1 : 1));
    final pin = s.address == null ? 'your area' : s.address!.area.split(',').first;

    return AppPage(
      title: 'Find Delivery Partner',
      subtitle: served ? 'Delivering to $pin' : null,
      children: [
        Builder(builder: (context) {
          final c = context.c;
          if (!served) return _notServed(c, s);
          final open = list.where((p) => p.acceptingNew).length;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppCard(
              color: const Color(0xFFEAF2FE),
              child: Row(children: [
                Icon(Icons.location_on_rounded, color: c.primary, size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('$open partners deliver to your pin', style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
                    Text(s.address == null ? 'Set your address first' : '${s.address!.line1}, ${s.address!.area}',
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.muted, fontSize: 12.5)),
                  ]),
                ),
                TextButton(onPressed: () => context.push('/setup'), child: const Text('Change')),
              ]),
            ),
            const Gap(12),
            TextField(
              onChanged: (v) => setState(() => _q = v),
              decoration: fieldDecoration(context, hint: 'Search by name or area', prefix: const Icon(Icons.search_rounded)),
            ),
            const Gap(10),
            ChoiceChips(labels: const ['Nearest', 'Rated 4.5+'], selected: {_filter}, onTap: (i) => setState(() => _filter = i)),
            for (final p in list) _PartnerCard(p),
            if (list.isEmpty) const Padding(padding: EdgeInsets.only(top: 30), child: Muted('No partner matches. Try another name or area.', align: TextAlign.center)),
            const Hint('Only partners whose service area covers your pin are shown. After you pay, the partner confirms within 2 hours; until then your payment is only on hold.'),
          ]);
        }),
      ],
    );
  }

  Widget _notServed(JalColors c, AppState s) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Gap(24),
        Center(
          child: Container(
            width: 110,
            height: 110,
            decoration: BoxDecoration(shape: BoxShape.circle, color: c.primarySoft),
            child: Icon(Icons.wrong_location_rounded, size: 56, color: c.primary),
          ),
        ),
        const Gap(16),
        Text("We're not in your area yet", textAlign: TextAlign.center, style: sora(22, color: c.text)),
        const Gap(8),
        Muted('No delivery partner covers ${s.address?.area ?? 'this address'} yet. Join the waitlist and we\'ll tell you the day a partner starts here.',
            align: TextAlign.center, size: 14.5),
        const Gap(20),
        if (_waitlisted)
          AppCard(
            color: c.okSoft,
            child: Row(children: [
              Icon(Icons.check_circle_rounded, color: c.ok),
              const SizedBox(width: 10),
              Expanded(child: Text("You're on the waitlist. We'll notify you.", style: TextStyle(color: c.text, fontWeight: FontWeight.w600))),
            ]),
          )
        else
          FilledButton.icon(
            onPressed: () async {
              if (isOnline) {
                try {
                  await Api.instance.post('/waitlist');
                } on ApiException catch (e) {
                  if (mounted) showAppMessage(e.message);
                  return;
                }
              }
              setState(() => _waitlisted = true);
              showAppMessage('Added to the waitlist');
            },
            icon: const Icon(Icons.notifications_active_rounded),
            label: const Text('Notify me when available'),
          ),
        const Gap(10),
        OutlinedButton(onPressed: () => context.push('/setup'), child: const Text('Use a different address')),
        const Gap(10),
        OutlinedButton.icon(
          onPressed: () => toast(context, 'Shares a "become a JalLink partner" link'),
          icon: const Icon(Icons.share_rounded),
          label: const Text('Know a water supplier? Invite them'),
        ),
      ]);
}

class _PartnerCard extends StatelessWidget {
  const _PartnerCard(this.p);
  final Partner p;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Opacity(
      opacity: p.acceptingNew ? 1 : 0.6,
      child: AppCard(
        margin: const EdgeInsets.only(top: 10),
        onTap: () => context.push('/c/partner/${p.id}'),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const PersonAvatar(size: 48),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: c.text)),
              const Gap(2),
              Row(children: [
                const Icon(Icons.star_rounded, color: Color(0xFFF5A524), size: 17),
                Text(' ${p.rating} (${p.ratingCount})', style: TextStyle(color: c.text, fontSize: 13)),
                const SizedBox(width: 10),
                Icon(Icons.location_on_rounded, color: c.muted, size: 15),
                Flexible(child: Text(' ${p.km} km · ${p.area}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.muted, fontSize: 13))),
              ]),
              const Gap(2),
              Text('Slots: ${p.slots}', style: TextStyle(color: c.muted, fontSize: 12.5)),
              const Gap(6),
              Wrap(spacing: 6, runSpacing: 4, children: [
                if (!p.acceptingNew) const Pill('Not taking new customers', tone: Tone.muted, icon: Icons.block_rounded)
                else if (p.tag != null) Pill(p.tag!, tone: Tone.primary),
                const Pill('BIS certified', tone: Tone.ok, icon: Icons.verified_rounded),
              ]),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: c.muted),
        ]),
      ),
    );
  }
}

// =====================================================================
// 07 Partner profile
// =====================================================================
class PartnerProfileScreen extends ConsumerWidget {
  const PartnerProfileScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(partnerDetailProvider(id));
    if (!async.hasValue) {
      return AppPage(title: 'Partner profile', children: [
        const Gap(60),
        if (async.hasError) Muted('${async.error}', align: TextAlign.center, size: 15) else const Center(child: CircularProgressIndicator()),
      ]);
    }
    final (p, plans) = async.requireValue;
    final c = context.c;
    final isMine = ref.watch(appProvider).partnerId == p.id && ref.watch(appProvider).subscription != null;
    Widget row(String a, String b, String d) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Expanded(child: Text(a, style: TextStyle(color: c.text))),
            SizedBox(width: 80, child: Text(b, textAlign: TextAlign.right, style: TextStyle(color: c.text))),
            SizedBox(width: 80, child: Text(d, textAlign: TextAlign.right, style: TextStyle(color: c.text))),
          ]),
        );
    final std = plans[Tier.standard]!, pre = plans[Tier.premium]!;
    return AppPage(
      title: 'Partner profile',
      bottom: Row(children: [
        Expanded(child: OutlinedButton.icon(onPressed: () => toast(context, 'Calls through a masked number'), icon: const Icon(Icons.call_outlined), label: const Text('Call'))),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton(
            onPressed: isMine || !p.acceptingNew
                ? null
                : () {
                    ref.read(appProvider.notifier).choosePartner(p.id, info: p, plans: plans);
                    context.push('/c/plans');
                  },
            child: Text(isMine ? 'Your partner' : (p.acceptingNew ? 'Choose ${p.name.split(' ').first}' : 'Area full')),
          ),
        ),
      ]),
      children: [
        AppCard(
          child: Column(children: [
            Avatar(p.initials, size: 72),
            const Gap(10),
            Text(p.name, style: sora(19, color: c.text)),
            const Gap(6),
            const Pill('Verified by JalLink', icon: Icons.verified_outlined),
            const Gap(8),
            Muted('★ ${p.rating} from ${p.ratingCount} ratings · delivering since ${p.since}', align: TextAlign.center),
          ]),
        ),
        const SectionTitle('Rates (45-day plans)'),
        AppCard(
          child: Column(children: [
            Row(children: [
              Expanded(child: Muted('Plan')),
              const SizedBox(width: 80, child: Muted('Standard', align: TextAlign.right)),
              const SizedBox(width: 80, child: Muted('Premium', align: TextAlign.right)),
            ]),
            for (var i = 0; i < std.length && i < pre.length; i++) row('${std[i].jars} bottles', rs(std[i].price), rs(pre[i].price)),
            row('Bulk, per bottle', '₹35', '₹38'),
          ]),
        ),
        const Hint('Standard: ground and 1st floor. Premium: 2nd floor and above.'),
        const SectionTitle('Water source'),
        const ListGroup(children: [
          RowTile(icon: Icons.water_drop_outlined, tone: Tone.sky, title: 'BIS-certified plant', subtitle: 'Licence verified by JalLink · monthly lab test'),
        ]),
        const SectionTitle('Delivers to'),
        ChoiceChips(labels: [p.area], selected: const {}, onTap: (_) {}),
        Hint('Delivery slots: ${p.slots}'),
      ],
    );
  }
}

// =====================================================================
// 08 Choose a plan
// =====================================================================
class PlansScreen extends ConsumerWidget {
  const PlansScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final ctrl = ref.read(appProvider.notifier);
    final rules = ref.watch(rulesProvider);
    final c = context.c;
    final addrTier = s.address == null ? Tier.standard : rules.tierForFloor(s.address!.floor);
    return AppPage(
      title: 'Choose a plan',
      subtitle: 'Rates from ${s.partner?.name ?? 'your partner'}',
      bottom: FilledButton(
        onPressed: () => context.push('/c/checkout'),
        child: Text('Continue · ${s.plan.jars} bottles for ${rs(s.plan.price)}'),
      ),
      children: [
        Segmented<Tier>(
          options: const [(Tier.standard, 'Standard · Ground & 1st'), (Tier.premium, 'Premium · 2nd floor+')],
          value: s.tier,
          onChanged: ctrl.setTier,
        ),
        Hint(s.tier == addrTier
            ? 'Your address is on the ${s.address?.floorText.toLowerCase() ?? '1st floor'}, so ${s.tier.name == 'premium' ? 'Premium' : 'Standard'} applies.'
            : "This doesn't match your saved address floor. Fine if it's for another address."),
        const Gap(14),
        for (var i = 0; i < s.plans.length; i++)
          OptionCard(
            title: '${s.plans[i].jars} bottles',
            subtitle: 'Valid ${s.plans[i].validityDays} days · ${rs2(s.plans[i].perJar)} per bottle',
            selected: s.planIndex == i,
            onTap: () => ctrl.setPlan(i),
            trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(rs(s.plans[i].price), style: sora(18, color: c.text)),
              if (i == 2) const Pill('Best value', tone: Tone.primary),
            ]),
          ),
        const Gap(6),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Every plan includes', style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
            const Hint('Delivery to your floor, empty bottle collected', icon: Icons.check_rounded),
            const Hint('Skip or pause without losing bottles', icon: Icons.check_rounded),
            const Hint('3-hour issue window after every delivery', icon: Icons.check_rounded),
          ]),
        ),
      ],
    );
  }
}

// =====================================================================
// 09 Review and pay — the referral choice lives here
// =====================================================================
class CheckoutScreen extends ConsumerWidget {
  const CheckoutScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final ctrl = ref.read(appProvider.notifier);
    final rules = ref.watch(rulesProvider);
    final bill = ctrl.currentBill();
    final c = context.c;
    final instantAmt = (s.plan.price * rules.instantDiscountPct / 100).round();
    final referralAmt = (s.plan.price * rules.referralCreditPct / 100).round();
    final takeLeft = rules.takeSlots - s.takeUsed;

    return AppPage(
      title: 'Review and pay',
      bottom: FilledButton(onPressed: () => context.push('/c/pay'), child: Text('Pay ${rs(bill.total)}')),
      children: [
        AppCard(
          child: Row(children: [
            const IconChip(Icons.water_drop_rounded, tone: Tone.sky),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${s.tier.name == 'premium' ? 'Premium' : 'Standard'} · ${s.plan.jars} bottles · ${s.plan.validityDays} days',
                    style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
                Muted(s.partner?.name ?? 'Ramesh Patel'),
              ]),
            ),
            TextButton(onPressed: () => context.pop(), child: const Text('Change')),
          ]),
        ),
        const SectionTitle('How do you want to save?'),
        OptionCard(
          title: 'Instant discount',
          subtitle: '${rules.instantDiscountPct}% off this plan, right now',
          selected: s.mode == SaveMode.instant,
          onTap: () => ctrl.setMode(SaveMode.instant),
          trailing: Text('−${rs(instantAmt)}', style: TextStyle(color: c.ok, fontWeight: FontWeight.w700, fontSize: 16)),
        ),
        OptionCard(
          title: 'Support the person who invited you',
          subtitle: 'No discount now. They earn ${rules.referralCreditPct}% (${rs(referralAmt)}) as credit.',
          selected: s.mode == SaveMode.referral,
          disabled: s.inviters.isEmpty || takeLeft <= 0,
          onTap: () {
            ctrl.setMode(SaveMode.referral);
            if (s.referrer == null && s.inviters.isNotEmpty) ctrl.setReferrer(s.inviters.first);
          },
        ),
        if (s.inviters.isEmpty)
          const Hint('Accept an invite first (My Benefits › Invites for you) to use this option.'),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          child: s.mode != SaveMode.referral
              ? const SizedBox(width: double.infinity)
              : AppCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Muted('Who are you supporting?'),
                    const Gap(8),
                    ChoiceChips(
                      labels: [for (final i in s.inviters) i.name],
                      selected: {s.inviters.indexWhere((i) => i.code == s.referrer?.code)},
                      onTap: (i) => ctrl.setReferrer(s.inviters[i]),
                    ),
                    const Gap(8),
                    Muted('You accepted ${s.referrer?.name ?? ''}\'s invite on ${s.referrer?.linkedOn ?? ''}.'),
                    Hint('Uses 1 of your $takeLeft take slots.', icon: Icons.water_drop_outlined),
                  ]),
                ),
        ),
        AppCard(
          child: Row(children: [
            const IconChip(Icons.card_giftcard_rounded, tone: Tone.gold),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Use my referral credit', style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
                Muted('${rs(s.creditAvailable)} available'),
              ]),
            ),
            Switch(value: s.useCredit && s.creditAvailable > 0, onChanged: s.creditAvailable == 0 ? null : ctrl.setUseCredit),
          ]),
        ),
        const Gap(12),
        AppCard(
          child: Column(children: [
            KV('Plan price', rs(bill.subtotal)),
            if (bill.instantDiscount > 0) KV('Instant discount (${rules.instantDiscountPct}%)', '−${rs(bill.instantDiscount)}', positive: true),
            if (bill.creditUsed > 0) KV('Referral credit', '−${rs(bill.creditUsed)}', positive: true),
            KV('You pay', rs(bill.total), total: true),
          ]),
        ),
        const Hint('The final bill is calculated by JalLink when you pay; this is the same formula.', icon: Icons.lock_outline_rounded),
      ],
    );
  }
}

// =====================================================================
// 10 Payment method (Razorpay in production)
// =====================================================================
class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({super.key});
  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  int _app = 0;
  bool _autopay = false;
  bool _paying = false;

  Future<void> _pay(bool ok) async {
    setState(() => _paying = true);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;
    if (ok) {
      final ctrl = ref.read(appProvider.notifier);
      final before = ref.read(appProvider);
      final amount = ctrl.currentBill().total;
      // A first plan, or a plan with a different partner, needs the partner to accept.
      final needsAcceptance = before.subscription == null || before.subscription!.partnerId != before.partnerId;
      final done = await ctrl.buyPlan();
      if (!mounted) return;
      if (!done) {
        setState(() => _paying = false);
        return;
      }
      if (!isOnline && needsAcceptance) ref.read(connectionProvider.notifier).request(ref.read(appProvider), amount);
    }
    setState(() => _paying = false);
    context.push('/c/pay/result?ok=${ok ? 1 : 0}');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final total = ref.read(appProvider.notifier).currentBill().total;
    final c = context.c;
    const apps = ['Google Pay', 'PhonePe', 'Paytm', 'BHIM'];
    return AppPage(
      title: 'Payment',
      subtitle: 'Secured by Razorpay',
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        FilledButton(
          onPressed: _paying ? null : () => _pay(true),
          child: _paying
              ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: c.primaryInk))
              : Text('Pay ${rs(total)} with ${apps[_app]}'),
        ),
        TextButton(onPressed: _paying ? null : () => _pay(false), child: const Text('Demo: payment fails')),
      ]),
      children: [
        AppCard(
          child: Column(children: [
            const Muted('Amount to pay'),
            const Gap(4),
            Text(rs(total), style: sora(32, color: c.text)),
            Muted('${s.tier.name == 'premium' ? 'Premium' : 'Standard'} plan · ${s.plan.jars} bottles'),
          ]),
        ),
        const SectionTitle('Pay by UPI'),
        Row(children: [
          for (var i = 0; i < apps.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: AppCard(
                padding: const EdgeInsets.symmetric(vertical: 12),
                borderColor: _app == i ? c.primary : null,
                onTap: () => setState(() => _app = i),
                child: Column(children: [
                  Avatar(apps[i][0], size: 40, tone: _app == i ? Tone.primary : Tone.sky),
                  const Gap(6),
                  Text(apps[i], style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.text)),
                ]),
              ),
            ),
          ],
        ]),
        const SectionTitle('Other ways'),
        const ListGroup(children: [
          RowTile(icon: Icons.alternate_email_rounded, title: 'Pay with UPI ID', subtitle: 'name@bank'),
          RowTile(icon: Icons.credit_card_rounded, tone: Tone.sky, title: 'Credit or debit card', subtitle: 'Visa, Mastercard, RuPay'),
          RowTile(icon: Icons.account_balance_outlined, tone: Tone.sky, title: 'Netbanking', subtitle: 'All major banks'),
        ]),
        const Gap(12),
        AppCard(
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Renew automatically', style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
                const Muted('UPI Autopay recharges this plan when it ends. Cancel anytime.'),
              ]),
            ),
            Switch(value: _autopay, onChanged: (v) => setState(() => _autopay = v)),
          ]),
        ),
      ],
    );
  }
}

// =====================================================================
// 11/12 Payment result
// =====================================================================
class PaymentResultScreen extends ConsumerWidget {
  const PaymentResultScreen({super.key, required this.success});
  final bool success;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final conn = ref.watch(connectionProvider);
    final c = context.c;
    final sub = s.subscription;
    final waiting = success && conn.status == ConnStatus.requested;
    final partnerName = s.partner?.name ?? 'your partner';
    return AppPage(
      showBack: false,
      bottom: success
          ? Column(mainAxisSize: MainAxisSize.min, children: [
              FilledButton(onPressed: () => context.go('/c/schedule'), child: Text(waiting ? 'Choose delivery days meanwhile' : 'Set delivery days')),
              const Gap(10),
              OutlinedButton(onPressed: () => context.go('/c/home'), child: const Text('Go to home')),
            ])
          : Column(mainAxisSize: MainAxisSize.min, children: [
              FilledButton(onPressed: () => context.pop(), child: const Text('Try again')),
              TextButton(onPressed: () => context.push('/c/help'), child: const Text('Contact support')),
            ]),
      children: [
        const Gap(40),
        Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.4, end: 1),
            duration: const Duration(milliseconds: 500),
            curve: Curves.elasticOut,
            builder: (_, v, child) => Transform.scale(scale: v, child: child),
            child: Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(color: !success ? c.dangerSoft : (waiting ? c.primarySoft : c.okSoft), shape: BoxShape.circle),
              child: Icon(!success ? Icons.close_rounded : (waiting ? Icons.hourglass_top_rounded : Icons.check_rounded),
                  size: 50, color: !success ? c.danger : (waiting ? c.primary : c.ok)),
            ),
          ),
        ),
        const Gap(18),
        Text(!success ? "Payment didn't go through" : (waiting ? 'Request sent to $partnerName' : 'Your plan is active'),
            textAlign: TextAlign.center, style: sora(24, color: c.text)),
        const Gap(8),
        Muted(
          !success
              ? "No money was taken. If your bank shows a debit, it's reversed automatically within 5–7 working days."
              : (waiting
                  ? '${rs(conn.amountHeld)} is on hold, not charged yet. $partnerName usually accepts within 2 hours. If not, the hold is released automatically.'
                  : '${rs(sub?.pricePaid ?? 0)} paid · Ref pay_Nf8kQ2xL'),
          align: TextAlign.center,
          size: 15,
        ),
        if (success && sub != null) ...[
          const Gap(20),
          AppCard(
            child: Column(children: [
              KV('Plan', '${sub.plan.jars} bottles · ${sub.tier == Tier.premium ? 'Premium' : 'Standard'}'),
              KV('Partner', partnerName),
              if (waiting) KV('Answer by', clock(conn.respondBy!)) else KV('Valid till', dayLong(sub.endsOn)),
            ]),
          ),
          if (waiting) const ConnectionSteps(step: 1),
        ],
      ],
    );
  }
}

/// Paid → Partner accepts → Route assigned → First delivery.
class ConnectionSteps extends StatelessWidget {
  const ConnectionSteps({super.key, required this.step, this.dark = false});
  /// Number of completed steps (0–4).
  final int step;
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    const labels = ['Plan paid (on hold)', 'Partner accepts', 'Route and rider assigned', 'First delivery'];
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(children: [
        for (var i = 0; i < labels.length; i++)
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Column(children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < step ? c.ok : (i == step ? c.primary : Colors.transparent),
                    border: Border.all(color: i <= step ? Colors.transparent : c.muted, width: 1.5),
                  ),
                  child: i < step
                      ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
                      : (i == step ? const Padding(padding: EdgeInsets.all(5), child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : null),
                ),
                if (i < labels.length - 1) Expanded(child: Container(width: 2, color: i < step ? c.ok : c.line)),
              ]),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(bottom: 14, top: 1),
                child: Text(labels[i], style: TextStyle(color: i <= step ? c.text : c.muted, fontWeight: i == step ? FontWeight.w700 : FontWeight.w500)),
              ),
            ]),
          ),
      ]),
    );
  }
}

// =====================================================================
// 17 Bulk order
// =====================================================================
class BulkOrderScreen extends ConsumerStatefulWidget {
  const BulkOrderScreen({super.key});
  @override
  ConsumerState<BulkOrderScreen> createState() => _BulkOrderScreenState();
}

class _BulkOrderScreenState extends ConsumerState<BulkOrderScreen> {
  int _jars = 10;
  bool _usePlan = false;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final rules = ref.watch(rulesProvider);
    final rate = rules.bulkRate(s.tier);
    final left = s.subscription?.jarsLeft ?? 0;
    final canUsePlan = left >= _jars;
    final pay = _usePlan ? 0 : _jars * rate;
    return AppPage(
      title: 'Bulk order',
      subtitle: 'One-time, for events or extra need',
      bottom: FilledButton(
        onPressed: _usePlan && !canUsePlan
            ? null
            : () {
                toast(context, _usePlan ? 'Bulk delivery booked from your plan' : 'Bulk order placed');
                context.pop();
              },
        child: Text(_usePlan ? 'Book delivery' : 'Pay ${rs(pay)}'),
      ),
      children: [
        const FieldLabel('How many bottles?'),
        Stepper2(value: _jars, min: 5, max: 50, onChanged: (v) => setState(() => _jars = v)),
        const FieldLabel('When'),
        const ListGroup(children: [
          RowTile(icon: Icons.calendar_month_outlined, title: 'Sat, 5 Dec', subtitle: '9–11 AM'),
        ]),
        const FieldLabel('How to pay'),
        Segmented<bool>(
          options: [(false, 'Pay ${rs(rate)} a bottle'), (true, 'Use plan bottles ($left left)')],
          value: _usePlan,
          onChanged: (v) => setState(() => _usePlan = v),
        ),
        if (_usePlan && !canUsePlan) Hint('You have $left bottles left in your plan.', icon: Icons.error_outline_rounded),
        const Gap(12),
        AppCard(
          child: Column(children: [
            if (_usePlan) ...[
              KV('Bottles from your plan', '$_jars'),
              KV('Left after this', '${left - _jars}'),
            ] else ...[
              KV('$_jars bottles × ${rs(rate)}', rs(pay)),
              const KV('Delivery', 'Free'),
            ],
            KV('You pay', rs(pay), total: true),
          ]),
        ),
      ],
    );
  }
}
