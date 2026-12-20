import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/json.dart';
import '../../data/remote.dart';
import '../../data/store.dart';

/// Customer Home: what is happening with my water right now.
class CustomerHome extends ConsumerWidget {
  const CustomerHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final ctl = ref.read(sessionProvider.notifier);
    final name = me.m('user')?.s('name') ?? '';
    final sub = me.m('subscription');
    final conn = me.m('connection');
    final pending = conn != null && conn.s('status') == 'requested';
    final ended = conn != null && ['declined', 'expired', 'cancelled'].contains(conn.s('status')) && sub == null;

    return TabPage(
      onRefresh: () async {
        await ctl.refresh();
        ref.invalidate(deliveryCodeProvider);
        ref.invalidate(suppliersProvider);
      },
      children: [
        Row(children: [
          const JalLogo(size: 24),
          const Spacer(),
          NotifBell(count: me.i('unread'), onTap: () => context.push('/c/notifications')),
        ]),
        const Gap(14),
        Text(name.isEmpty ? 'Hello' : 'Hello, ${name.split(' ').first}', style: sora(24, color: Colors.white)),
        if (me.m('address') != null)
          InkWell(
            onTap: () => context.push('/addresses'),
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                const Icon(Icons.location_on_rounded, size: 16, color: JalColors.cyan),
                const SizedBox(width: 4),
                Expanded(child: Text(me.m('address')!.s('text'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFB7C8DA), fontSize: 13))),
                const Icon(Icons.edit_outlined, size: 15, color: Color(0xFFB7C8DA)),
              ]),
            ),
          ),
        const Gap(16),
        if (me.b('needsPin'))
          _ActionCard(
            icon: Icons.add_location_alt_rounded,
            title: 'Put your home on the map',
            body: 'Suppliers deliver by distance now. Set your pin once so we can show who delivers to you.',
            button: 'Set my home',
            onTap: () => context.push('/address'),
          )
        else if (pending)
          _PendingCard(conn)
        else if (ended)
          _EndedCard(conn)
        else if (sub == null)
          const _FindSupplier()
        else ...[
          _PlanHero(me),
          const Gap(12),
          _NextDelivery(me),
          if (me.m('autopay')?.m('nextCharge') != null) ...[const Gap(12), _ChargeCard(me.m('autopay')!.m('nextCharge')!)],
          const Gap(12),
          _QuickActions(me),
        ],
        const Gap(14),
        _ReferTeaser(me),
      ],
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({required this.icon, required this.title, required this.body, required this.button, required this.onTap, this.tone = Tone.primary});
  final IconData icon;
  final String title, body, button;
  final VoidCallback onTap;
  final Tone tone;
  @override
  Widget build(BuildContext context) => LightZone(
        child: Builder(builder: (context) {
          final c = context.c;
          return AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                IconChip(icon, tone: tone),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: sora(17, color: c.text))),
              ]),
              const Gap(8),
              Muted(body, size: 14),
              const Gap(12),
              FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: onTap, child: Text(button)),
            ]),
          );
        }),
      );
}

// ---------------------------------------------------------------- waiting for the supplier
class _PendingCard extends ConsumerWidget {
  const _PendingCard(this.conn);
  final Json conn;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final p = me.m('partner');
    final by = conn.date('respondBy');
    return LightZone(
      child: Builder(builder: (context) {
        final c = context.c;
        return AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const IconChip(Icons.hourglass_top_rounded, tone: Tone.gold),
              const SizedBox(width: 12),
              Expanded(child: Text('Waiting for ${p?.s('name') ?? 'the supplier'}', style: sora(17, color: c.text))),
            ]),
            const Gap(8),
            Muted('Your payment of ${rs(conn.i('amountHeld'))} is on hold. It is taken only when the supplier accepts. '
                '${by == null ? '' : 'They have until ${clock(by)}, ${dateOnly(by)} to answer.'} If they say no, the hold is released.'),
            const Gap(12),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), foregroundColor: c.danger),
              onPressed: () async {
                if (!await confirmSheet(context, title: 'Cancel this request?', body: 'The payment hold is released right away.', confirm: 'Cancel request', danger: true)) return;
                await ref.read(sessionProvider.notifier).act('POST', '/me/connection/cancel');
              },
              child: const Text('Cancel request'),
            ),
          ]),
        );
      }),
    );
  }
}

class _EndedCard extends ConsumerWidget {
  const _EndedCard(this.conn);
  final Json conn;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final why = switch (conn.s('status')) {
      'declined' => 'The supplier could not take your order',
      'expired' => 'The supplier did not answer in time',
      _ => 'Your request was cancelled',
    };
    return _ActionCard(
      icon: Icons.info_outline_rounded,
      tone: Tone.gold,
      title: why,
      body: 'Any payment hold has been released. Choose another supplier near you.',
      button: 'Choose a supplier',
      onTap: () async {
        await ref.read(sessionProvider.notifier).act('POST', '/me/connection/clear');
        ref.invalidate(suppliersProvider);
      },
    );
  }
}

// ---------------------------------------------------------------- no plan yet
class _FindSupplier extends ConsumerWidget {
  const _FindSupplier();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(suppliersProvider);
    return LightZone(
      child: Builder(builder: (context) {
        final c = context.c;
        if (!async.hasValue) {
          return AppCard(
            child: async.hasError
                ? Muted('${async.error}', size: 14)
                : const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
          );
        }
        final j = async.requireValue;
        final list = j.l('partners');
        if (list.isEmpty) {
          return AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const IconChip(Icons.location_off_outlined, tone: Tone.gold),
                const SizedBox(width: 12),
                Expanded(child: Text('No supplier delivers to your pin yet', style: sora(17, color: c.text))),
              ]),
              const Gap(8),
              const Muted('Join the waiting list. We tell you as soon as a supplier starts delivering near you. Local suppliers can also see where people are waiting.'),
              const Gap(12),
              if (j.b('onWaitlist'))
                const Pill('You are on the waiting list', tone: Tone.ok, icon: Icons.check_rounded)
              else
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                  onPressed: () async {
                    if (await ref.read(sessionProvider.notifier).act('POST', '/waitlist') != null) ref.invalidate(suppliersProvider);
                  },
                  child: const Text('Join the waiting list'),
                ),
              TextButton(onPressed: () => context.push('/address'), child: const Text('Check my pin on the map')),
            ]),
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Suppliers who deliver to you', style: sora(18, color: Colors.white)),
          const Gap(4),
          Text(j.s('tier') == 'premium' ? 'Upper-floor prices shown (no lift)' : 'Normal prices shown', style: const TextStyle(color: Color(0xFFB7C8DA), fontSize: 13)),
          const Gap(8),
          for (final p in list) SupplierCard(p),
        ]);
      }),
    );
  }
}

/// One supplier in a list (also used on the Suppliers screen).
class SupplierCard extends StatelessWidget {
  const SupplierCard(this.p, {super.key});
  final Json p;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final offers = p.l('offers');
    final open = p.b('acceptingNew');
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      onTap: () => context.push('/c/supplier/${p.s('id')}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Avatar(p.s('initials'), tone: Tone.sky),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.s('name'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: c.text)),
              Muted([
                if (p.sOrNull('zone') != null) p.s('zone'),
                if (p.dOrNull('km') != null) '${p.d('km')} km',
                p.sOrNull('ratingText') ?? '★ ${p.d('rating').toStringAsFixed(1)} (${p.i('ratingCount')})',
              ].join(' · ')),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(rs(p.i('price')), style: sora(20, color: c.text)),
            const Muted('per jar', size: 12),
          ]),
        ]),
        if (offers.isNotEmpty || p.i('deposit') > 0 || !open) ...[
          const Gap(10),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final o in offers) Pill(o.s('title'), tone: Tone.ok, icon: Icons.local_offer_rounded),
            if (p.i('deposit') > 0) Pill('Jar deposit ${rs(p.i('deposit'))} (refundable)', tone: Tone.muted),
            if (!open) const Pill('Not taking new customers', tone: Tone.danger),
          ]),
        ],
      ]),
    );
  }
}

// ---------------------------------------------------------------- my plan
class _PlanHero extends StatelessWidget {
  const _PlanHero(this.me);
  final Json me;
  @override
  Widget build(BuildContext context) {
    final s = me.m('subscription')!;
    final p = me.m('partner');
    final kind = s.s('kind');
    final bill = kind == 'monthly_bill';
    final left = s.i('jarsLeft'), total = s.i('jarsTotal');
    final ends = s.date('endsOn');
    return HeroCard(
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(planKindLabel(kind), style: const TextStyle(color: Color(0xFFB7C8DA), fontSize: 13)),
            const Gap(2),
            Text(p?.s('name') ?? 'Your supplier', style: sora(19, color: Colors.white)),
            const Gap(10),
            if (bill)
              Text('${s.i('monthJars')} jars this month', style: sora(26, color: Colors.white))
            else
              Text('$left of $total jars left', style: sora(24, color: Colors.white)),
            const Gap(4),
            Text(
              bill
                  ? 'Billed at ${rs(s.i('pricePerJar'))} a jar after the month'
                  : '${rs(s.i('pricePerJar'))} a jar${ends == null ? '' : ' · use by ${dateOnly(ends)}'}',
              style: const TextStyle(color: Color(0xFFB7C8DA), fontSize: 13),
            ),
            if (s.b('paused')) ...[const Gap(8), const Pill('Paused', tone: Tone.gold)],
            if (s.b('paymentDue')) ...[const Gap(8), const Pill('Payment due: deliveries stop after the grace days', tone: Tone.danger)],
            if (me.m('nextPlan') != null) ...[
              const Gap(8),
              Pill('Next ${me.m('nextPlan')!.i('jars')} jars already paid', tone: Tone.ok, icon: Icons.check_rounded),
            ],
          ]),
        ),
        if (!bill && total > 0) JarGauge(left: left, total: total, width: 84, glass: true),
      ]),
    );
  }
}

class _NextDelivery extends ConsumerWidget {
  const _NextDelivery(this.me);
  final Json me;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = me.m('subscription')!;
    final pack = s.s('kind') == 'pack';
    final code = ref.watch(deliveryCodeProvider).valueOrNull;
    final next = me.sOrNull('nextDelivery');
    final slot = me.m('schedule')?.s('slot');
    return LightZone(
      child: Builder(builder: (context) {
        final c = context.c;
        return AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const IconChip(Icons.local_shipping_rounded, tone: Tone.sky),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(code != null ? 'Next delivery' : (pack ? 'Jar pack' : 'Next delivery'), style: TextStyle(color: c.muted, fontSize: 13)),
                  Text(
                    code != null
                        ? _day(code.$3)
                        : pack
                            ? 'Tap "Send a jar" when you need one'
                            : next == null
                                ? 'No delivery scheduled'
                                : _day(next),
                    style: sora(17, color: c.text),
                  ),
                  if (!pack && slot != null && slot.isNotEmpty) Muted(slot),
                ]),
              ),
            ]),
            if (code != null) ...[
              const Gap(12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  QrImageView(data: code.$2, size: 86, padding: EdgeInsets.zero),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Muted('Handover code', size: 12.5),
                      Text(code.$1, style: sora(30, color: c.text).copyWith(letterSpacing: 6)),
                      Muted(me.m('address')?.b('leaveAtDoor') == true ? 'Not home? The jar is left at your door with a photo.' : 'Tell this code to the delivery person.', size: 12),
                    ]),
                  ),
                ]),
              ),
            ],
            if (pack) ...[
              const Gap(12),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                onPressed: () async {
                  if (await ref.read(sessionProvider.notifier).act('POST', '/me/send-jar', {'jars': 1}) != null) {
                    ref.invalidate(deliveryCodeProvider);
                    if (context.mounted) toast(context, 'Jar requested: today if before 10 AM, else tomorrow');
                  }
                },
                icon: const Icon(Icons.water_drop_rounded),
                label: const Text('Send a jar'),
              ),
            ],
          ]),
        );
      }),
    );
  }
}

class _ChargeCard extends StatelessWidget {
  const _ChargeCard(this.ch);
  final Json ch;
  @override
  Widget build(BuildContext context) {
    final at = ch.date('at');
    return LightZone(
      child: Builder(builder: (context) {
        final c = context.c;
        return AppCard(
          borderColor: ch.b('needsApproval') ? c.danger : null,
          onTap: () => context.push('/c/autopay'),
          child: Row(children: [
            IconChip(Icons.autorenew_rounded, tone: ch.b('needsApproval') ? Tone.danger : Tone.ok),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(ch.s('kind') == 'bill' ? 'Monthly bill by AutoPay' : 'Next plan by AutoPay', style: TextStyle(color: c.muted, fontSize: 13)),
                Text('${rs(ch.i('amount'))}${at == null ? '' : ' on ${dateOnly(at)}'}', style: sora(17, color: c.text)),
                if (ch.b('needsApproval')) Muted('More than your AutoPay limit: open to approve or pay.', size: 12.5),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: c.muted),
          ]),
        );
      }),
    );
  }
}

class _QuickActions extends ConsumerWidget {
  const _QuickActions(this.me);
  final Json me;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pack = me.m('subscription')?.s('kind') == 'pack';
    final phone = me.m('partner')?.s('phone') ?? '';
    Widget tile(IconData i, String label, VoidCallback onTap) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(color: const Color(0xFF0E2A4A), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFF1A3D60))),
              child: Column(children: [
                Icon(i, color: JalColors.cyan),
                const Gap(4),
                Text(label, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        );
    return Row(children: [
      if (!pack) tile(Icons.event_busy_rounded, 'Skip / pause', () => context.push('/c/skip')),
      if (!pack) const SizedBox(width: 8),
      tile(Icons.receipt_long_rounded, 'History', () => context.push('/c/history')),
      const SizedBox(width: 8),
      tile(Icons.report_gmailerrorred_rounded, 'Problem', () => context.push('/c/issue')),
      const SizedBox(width: 8),
      tile(Icons.call_rounded, 'Call supplier', () => callPhone(phone)),
    ]);
  }
}

class _ReferTeaser extends StatelessWidget {
  const _ReferTeaser(this.me);
  final Json me;
  @override
  Widget build(BuildContext context) {
    final r = me.m('referral') ?? const {};
    final credit = me.m('credit')?.i('available') ?? 0;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => context.go('/c/refer'),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(colors: [Color(0xFF123A5C), Color(0xFF0E2A4A)]),
          border: Border.all(color: const Color(0xFF1A3D60)),
        ),
        child: Row(children: [
          const Icon(Icons.card_giftcard_rounded, color: JalColors.cyan, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Invite a neighbour', style: sora(16, color: Colors.white)),
              Text('They get ${rs(r.i('friendDiscount'))} off, you get ${rs(r.i('reward'))} credit after their first delivery.',
                  style: const TextStyle(color: Color(0xFFB7C8DA), fontSize: 12.5)),
              if (credit > 0) Text('Your credit: ${rs(credit)}', style: const TextStyle(color: JalColors.cyan, fontWeight: FontWeight.w700, fontSize: 13)),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: Colors.white),
        ]),
      ),
    );
  }
}

String _day(String ymd) {
  final d = DateTime.tryParse(ymd);
  if (d == null) return ymd;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final diff = DateTime(d.year, d.month, d.day).difference(today).inDays;
  return diff == 0 ? 'Today' : diff == 1 ? 'Tomorrow' : dayShort(d);
}
