import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/links.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/payments.dart';
import '../../data/session.dart';
import 'buy.dart';
import 'live_order.dart';
import '../common/upload.dart';
import '../../core/i18n.dart';

class HomeTab extends StatelessWidget {
  const HomeTab({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final me = session.me ?? {};
          final plan = me.m('plan');
          final name = firstName(me.m('user')?.s('name'));
          return Scaffold(
            body: SafeArea(
              child: RefreshIndicator(
                onRefresh: session.refresh,
                child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 14, 0),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Tr(name.isEmpty ? greeting() : (plan == null && me.m('request') == null ? 'Welcome, $name' : '${greeting()}, $name'), style: Tx.small),
                          Row(children: [
                            const Icon(Icons.place_outlined, size: 15, color: C.teal),
                            const SizedBox(width: 3),
                            Flexible(child: Tr(addressLine(me.m('address')), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: C.muted))),
                          ]),
                        ]),
                      ),
                      _Bell(count: me.i('unread')),
                    ]),
                  ),
                  const _HomeAds(),
                  if (me.sOrNull('liveOrderId') != null) Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 0), child: LiveOrderCard(id: me.s('liveOrderId'))),
                  if (me.m('request') != null)
                    _Waiting(req: me.m('request')!)
                  else if (plan != null)
                    _PlanHome(me: me, plan: plan)
                  else
                    _NoPlan(declined: me.m('lastDeclined')),
                ]),
              ),
            ),
          );
        },
      );
}

class _Bell extends StatelessWidget {
  const _Bell({required this.count});
  final int count;
  @override
  Widget build(BuildContext context) => Badge(
        isLabelVisible: count > 0,
        backgroundColor: C.marigold,
        textColor: const Color(0xFF2B1A00),
        label: Tr('$count'),
        child: Material(
          color: C.surface,
          shape: const CircleBorder(side: BorderSide(color: C.line)),
          child: IconButton(tooltip: tr('Notifications'), icon: const Icon(Icons.notifications_none_rounded, color: C.ink), onPressed: () => push(context, const NotificationsPage())),
        ),
      );
}

// ------------------------------------------------------------ no plan yet

class _NoPlan extends StatelessWidget {
  const _NoPlan({this.declined});
  final Json? declined;
  @override
  Widget build(BuildContext context) {
    final d = declined;
    final p = d?.m('partner');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 20, 0),
        child: Row(children: [
          const Jar(fill: 0, width: 140, label: 'Empty jar'),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Tr(d != null ? '${p?.s('name') ?? tr('The partner')} couldn’t take it.' : 'Your jar is empty.', style: Tx.d(28)),
              const SizedBox(height: 8),
              Tr(
                d != null
                    ? (d.s('status') == 'expired' ? 'They didn’t answer in time. ${tr(moneyBack())}' : 'They declined. ${tr(moneyBack())}')
                    : 'Pick a partner near you and choose a plan. Deliveries start the next morning.',
                style: Tx.bodyMuted,
              ),
            ]),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        child: Column(children: [
          if (d != null && p != null) ...[
            _AskAgain(partnerId: p.s('id'), name: firstName(p.s('owner')).isEmpty ? p.s('name') : firstName(p.s('owner'))),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Btn('Call ${firstName(p.s('owner'))}', kind: BtnKind.ghost, icon: Icons.call_rounded, height: 50, onTap: () => callPhone(p.s('phone')))),
              const SizedBox(width: 10),
              Expanded(child: Btn('WhatsApp', kind: BtnKind.ghost, icon: Icons.chat_outlined, height: 50, onTap: () => whatsApp(p.s('phone')))),
            ]),
            const SizedBox(height: 10),
          ],
          Btn(d != null ? 'See other partners' : 'Find a partner', kind: d != null ? BtnKind.ghost : BtnKind.primary, icon: Icons.local_shipping_outlined, height: d != null ? 50 : 54, onTap: () async => push(context, const FindPartner())),
          const SizedBox(height: 4),
          LinkBtn('Have a partner’s number? Search by number', onTap: () => push(context, const SearchByNumber())),
        ]),
      ),
    ]);
  }
}

/// "Ask Ramesh again": opens the same partner's page if they still deliver here.
class _AskAgain extends StatelessWidget {
  const _AskAgain({required this.partnerId, required this.name});
  final String partnerId, name;
  @override
  Widget build(BuildContext context) => Btn('Ask $name again', icon: Icons.replay_rounded, onTap: () async {
        final r = await run(() => api.get('/partners/near'));
        if (r == null || !context.mounted) return;
        final offer = r.l('partners').where((x) => x.s('partnerId') == partnerId).firstOrNull;
        if (offer == null) return toast('$name doesn’t deliver to your address any more. Choose another partner.');
        push(context, PartnerDetail(offer: offer));
      });
}

// ------------------------------------------------------------ request waiting for the partner

class _Waiting extends StatefulWidget {
  const _Waiting({required this.req});
  final Json req;
  @override
  State<_Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<_Waiting> {
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final until = widget.req.time('expiresAt');
      if (until != null && until.difference(nowIst()).inSeconds <= -5) {
        _t?.cancel();
        session.refresh();
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  String _left(DateTime until) {
    final d = until.difference(nowIst());
    if (d.isNegative) return '0:00';
    final h = d.inHours, m = d.inMinutes % 60, sec = d.inSeconds % 60;
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}' : '$m:${sec.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final req = widget.req;
    final p = req.m('partner') ?? {};
    final paid = req.b('paid');
    final until = req.time('expiresAt');
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Jar(fill: 0.15, width: 110, label: 'Waiting'),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Tr(paid ? 'Waiting for ${firstName(p.s('owner')).isEmpty ? p.s('name') : firstName(p.s('owner'))}' : 'Finish paying', style: Tx.d(28)),
              const SizedBox(height: 6),
              Tr(
                paid
                    ? '${p.s('name')} has until ${until == null ? 'soon' : when(until)} to accept. Your ${rupee(req.i('amount'))} is only held until then.'
                    : 'Your request to ${p.s('name')} is ready. Pay to send it.',
                style: Tx.bodyMuted,
              ),
            ]),
          ),
        ]),
        if (paid && until != null) ...[
          const SizedBox(height: 14),
          Box(
            color: C.paper,
            border: false,
            child: Column(children: [
              Tr(_left(until), style: Tx.d(44)),
              Tr(until.difference(nowIst()).inMinutes > 60 ? 'left to accept · the clock runs only between 7 AM and 9 PM' : 'left to accept', style: Tx.small, textAlign: TextAlign.center),
            ]),
          ),
        ],
        const SizedBox(height: 16),
        if (!paid)
          Btn('Pay ${rupee(req.i('amount'))}', onTap: () async {
            if (await payNow(context, req.m('payment') ?? {})) await session.refresh();
          }),
        if (paid) Note(livePayments ? 'If they don’t answer in time, the request ends by itself and your money comes back in 5–7 working days. You can call them to speed things up.' : 'If they don’t answer in time, the request ends by itself and no money is taken. You can call them to speed things up.'),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: Btn('Call', kind: BtnKind.ghost, icon: Icons.call_rounded, height: 50, onTap: () => callPhone(p.s('phone')))),
          const SizedBox(width: 10),
          Expanded(
            child: Btn('Cancel request', kind: BtnKind.danger, height: 50, onTap: () async {
              if (!await confirm(context, title: 'Cancel this request?', text: 'Nothing is charged. You can ask again any time.', ok: 'Cancel request', cancel: 'Keep it', danger: true)) return;
              if (await run(() => api.post('/plans/${req.s('id')}/cancel-request'), done: 'Request cancelled.') != null) await session.refresh();
            }),
          ),
        ]),
      ]),
    );
  }
}

// ------------------------------------------------------------ running plan

class _PlanHome extends StatelessWidget {
  const _PlanHome({required this.me, required this.plan});
  final Json me, plan;

  @override
  Widget build(BuildContext context) {
    final left = plan.i('left'), total = plan.i('bottles');
    final partner = plan.m('partner') ?? {};
    final week = plan.l('week');
    final today = todayIst();
    final next = week.firstWhere((d) => d.s('date').compareTo(today) > 0 && d.i('bottles') > 0, orElse: () => {});
    final todayDel = me.m('today');
    final queued = me.m('queued') != null;
    final end = plan.sOrNull('projectedEnd');
    final endSoon = end != null && parseYmd(end).difference(parseYmd(today)).inDays <= 3;
    final cutoff = plan.i('cutoffHour', 20);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 16, 0),
        child: Row(children: [
          Jar(fill: total == 0 ? 0 : left / total, width: 156, label: '$left of $total bottles left'),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Tr('$left', style: Tx.d(64).copyWith(height: 0.95)),
              Tr('of $total bottles left', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
              const SizedBox(height: 10),
              Tr('Plan runs till ${dayMonth(plan.s('validTill'))}.', style: Tx.bodyMuted),
              Tr(_nextPlanLine(me, plan), style: Tx.bodyMuted),
              const SizedBox(height: 10),
              Tag('Free bottles: ${me.i('freeBottles')}', icon: Icons.card_giftcard_rounded, tone: me.i('freeBottles') > 0 ? Tone.leaf : Tone.teal),
            ]),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: Box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: Tr(next.isEmpty ? 'No delivery planned' : '${relDay(next.s('date'))}, ${plan.m('slot')?.s('label') ?? ''}', style: Tx.title)),
              Tr('change by ${hourText(cutoff)}', style: const TextStyle(fontSize: 13, color: C.muted)),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 12),
              child: Tr(next.isEmpty ? 'Tap a day to add bottles.' : '${plural(next.i('bottles'), 'bottle')} from ${partner.s('name')}', style: Tx.small),
            ),
            WeekStrip(week: week, plan: plan),
          ]),
        ),
      ),
      if (todayDel != null) Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: _TodayDelivery(d: todayDel)),
      if (endSoon && !queued && plan.b('renews'))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Note(
            plan.b('runsOutEarly') ? 'Only $left left, before your plan’s end date. Top up now so deliveries don’t stop.' : 'Your plan ends ${end == todayIst() ? tr('today') : tr('on ${dayShort(end)}')}. Renew so deliveries don’t stop.',
            tone: Tone.marigold,
            action: LinkBtn('Renew now', color: C.marigoldDeep, onTap: () => renewPlan(context, plan)),
          ),
        ),
      if (queued) const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 0), child: Note('Your next plan is paid. It starts when this one ends.', tone: Tone.leaf)),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Row(children: [
          Expanded(child: Btn('Order now', kind: BtnKind.ghost, icon: Icons.bolt_rounded, height: 50, onTap: () async => push(context, const LiveOrder()))),
          const SizedBox(width: 10),
          Expanded(child: Btn(firstName(partner.s('owner')).isEmpty ? 'Call' : firstName(partner.s('owner')), kind: BtnKind.ghost, icon: Icons.call_rounded, height: 50, onTap: () => callPhone(partner.s('phone')))),
        ]),
      ),
    ]);
  }
}

/// "Next plan ₹744 (₹719 with your free bottle)." From the server's bill.
String _nextPlanLine(Json me, Json plan) {
  final n = plan.m('nextPlan'), f = plan.m('nextPlanWithFree');
  if (n == null) return '';
  return f != null && f.i('amount') < n.i('amount') ? 'Next plan ${rupee(n.i('amount'))}, or ${rupee(f.i('amount'))} with free bottles.' : 'Next plan ${rupee(n.i('amount'))}.';
}

Json renewOffer(Json plan) {
  final p = plan.m('partner') ?? {};
  final slots = p.l('slots');
  return <String, dynamic>{'partnerId': p.s('id'), 'name': p.s('name'), 'price': plan.i('price'), 'slots': slots.isEmpty ? [plan.m('slot') ?? {}] : slots};
}

/// Renew: the same plan's bill straight away (one tap to pay), with "Change plan" on it.
Future<void> renewPlan(BuildContext context, Json plan) async {
  final p = plan.m('partner') ?? {};
  final body = {
    'partnerId': p.s('id'),
    'bottles': plan.i('bottles'),
    'schedule': plan.s('schedule', 'daily'),
    'weekdays': plan.strings('weekdays').map(int.parse).toList(),
    'perDelivery': plan.i('perDelivery', 1),
    'slot': plan.m('slot')?.s('code'),
  };
  final q = await run(() => api.post('/plans/quote', body));
  if (q == null || !context.mounted) return;
  await push(context, Bill(order: body, quote: q, renew: true, changePlan: () => push(context, ChoosePlan(offer: renewOffer(plan), renew: true, current: plan))));
}

/// One week of days; tap a day to change it.
class WeekStrip extends StatelessWidget {
  const WeekStrip({super.key, required this.week, required this.plan, this.all = false});
  final List<Json> week;
  final Json plan;
  final bool all;
  @override
  Widget build(BuildContext context) {
    final today = todayIst();
    final days = all ? week : week.where((d) => d.s('date').compareTo(today) >= 0).take(7).toList();
    final cells = [
      for (final d in days)
        Expanded(
          child: _DayCell(d: d, onTap: d.b('locked') ? null : () => daySheet(context, plan, d)),
        ),
    ];
    if (!all) return Row(children: cells);
    return Wrap(spacing: 0, runSpacing: 8, children: [for (final d in days) SizedBox(width: (MediaQuery.of(context).size.width - 72) / 7, child: _DayCell(d: d, onTap: d.b('locked') ? null : () => daySheet(context, plan, d)))]);
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({required this.d, this.onTap});
  final Json d;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final st = d.s('status');
    final n = d.i('bottles');
    final isToday = d.s('date') == todayIst();
    final (bg, fg, mark) = switch (st) {
      'delivered' => (C.leafTint, C.leafText, '✓'),
      'missed' => (C.redTint, C.redText, '–'),
      'disputed' => (C.redTint, C.redText, '!'),
      'paused' => (C.paper, C.muted, 'II'),
      'skipped' => (C.paper, C.muted, 'Skip'),
      _ => (n > 0 ? (d.b('changed') ? C.marigoldTint : C.tealTint) : C.paper, n > 0 ? C.ink : C.muted, n > 0 ? '$n' : '·'),
    };
    final label = '${dayLong(d.s('date'))}: ${switch (st) { 'delivered' => tr('delivered'), 'missed' => tr('missed'), 'paused' => tr('paused'), 'skipped' => tr('skipped'), 'disputed' => tr('reported'), _ => n > 0 ? plural(n, 'bottle') : tr('no delivery') }}${onTap == null ? '' : tr(', tap to change')}';
    return Semantics(
      button: onTap != null,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(children: [
            Tr(isToday ? 'Today' : weekdayOf(d.s('date')), style: TextStyle(fontSize: 12, color: isToday ? C.teal : C.muted, fontWeight: isToday ? FontWeight.w700 : FontWeight.w500)),
            Tr('${dayOfMonth(d.s('date'))}', style: const TextStyle(fontSize: 12, color: C.muted)),
            const SizedBox(height: 4),
            Container(
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12), border: onTap != null && n > 0 && st == 'planned' ? Border.all(color: C.line) : null),
              child: Tr(mark, style: mark.length > 2 ? TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: fg) : Tx.d(17, color: fg)),
            ),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ change one day

Future<void> daySheet(BuildContext context, Json plan, Json day) async {
  final usual = day.i('usual');
  var n = day.i('bottles');
  var always = false;
  final cutoff = plan.i('cutoffHour', 20);
  final date = day.s('date');
  await sheet<void>(context, (ctx) => StatefulBuilder(
        builder: (ctx, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Tr(dayLong(date), style: Tx.d(26)),
          Tr('${plan.m('slot')?.s('label') ?? ''} · change until ${weekdayOf(addDaysYmd(date, -1))} ${hourText(cutoff)}', style: Tx.bodyMuted),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 18),
            decoration: BoxDecoration(color: C.paper, borderRadius: BorderRadius.circular(22)),
            child: Center(child: Counter(value: n, min: 0, max: 10, big: true, unit: n == 1 ? 'bottle' : 'bottles', onChanged: (v) => set(() => n = v))),
          ),
          const SizedBox(height: 8),
          P(n == usual ? 'Your usual is $usual.' : (n > usual ? 'Your usual is $usual. The extra ${n - usual == 1 ? tr('bottle comes') : tr('bottles come')} from your plan.' : (n == 0 ? 'Skipped. The bottle stays in your plan.' : 'Your usual is $usual. The rest stays in your plan.')), center: true),
          if (n > 0 && n != usual) CheckRow(value: always, onChanged: (v) => set(() => always = v), child: Tr('Make $n my usual from now on', style: Tx.body)),
          const SizedBox(height: 10),
          Row(children: [
            if (n > 0)
              Expanded(
                child: Btn('Skip this day', kind: BtnKind.danger, icon: Icons.close_rounded, onTap: () async {
                  if (await run(() => api.post('/plan/day', {'date': date, 'bottles': 0}), done: 'Skipped ${dayShort(date)}.') != null) {
                    await session.refresh();
                    if (ctx.mounted) Navigator.pop(ctx);
                  }
                }),
              ),
            if (n > 0) const SizedBox(width: 10),
            Expanded(
              child: Btn('Save', onTap: () async {
                if (await run(() => api.post('/plan/day', {'date': date, 'bottles': n, 'always': always}), done: 'Saved.') != null) {
                  await session.refresh();
                  if (ctx.mounted) Navigator.pop(ctx);
                }
              }),
            ),
          ]),
          LinkBtn('Pause for several days', onTap: () {
            Navigator.pop(ctx);
            pauseSheet(context, plan);
          }),
        ]),
      ));
}

Future<void> pauseSheet(BuildContext context, Json plan) async {
  final leftDays = plan.i('pauseDaysLeft');
  if (leftDays <= 0) {
    toast('You have used all pause days for this plan. You can still skip single days.');
    return;
  }
  final week = plan.l('week');
  final first = week.firstWhere((d) => !d.b('locked'), orElse: () => {});
  var from = first.isEmpty ? addDaysYmd(todayIst(), 2) : first.s('date');
  var days = leftDays < 3 ? leftDays : 3;
  await sheet<void>(context, (ctx) => StatefulBuilder(
        builder: (ctx, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Tr('Pause deliveries', style: Tx.d(26)),
          Tr('Going away? Your plan gets the days back. $leftDays pause ${leftDays == 1 ? 'day' : 'days'} left in this plan.', style: Tx.bodyMuted),
          const SizedBox(height: 14),
          const Label('From'),
          const SizedBox(height: 6),
          SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final d in week.where((d) => !d.b('locked')).take(10))
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(label: Tr(dayShort(d.s('date'))), selected: from == d.s('date'), onSelected: (_) => set(() => from = d.s('date'))),
                ),
            ]),
          ),
          const SizedBox(height: 12),
          Row(children: [const Expanded(child: Tr('Days', style: Tx.strong)), Counter(value: days, min: 1, max: leftDays, onChanged: (v) => set(() => days = v))]),
          const SizedBox(height: 6),
          P('Deliveries stop ${dayShort(from)} and start again ${dayShort(addDaysYmd(from, days))}. Your plan end moves by $days ${days == 1 ? 'day' : 'days'}.'),
          const SizedBox(height: 12),
          Btn('Pause $days ${days == 1 ? 'day' : 'days'}', onTap: () async {
            final r = await run(() => api.post('/plan/pause', {'from': from, 'days': days}));
            if (r == null) return;
            toast('Paused. Back on ${dayShort(r.s('back'))}.');
            await session.refresh();
            if (ctx.mounted) Navigator.pop(ctx);
          }),
        ]),
      ));
}

// ------------------------------------------------------------ today's delivery and reporting it

class _TodayDelivery extends StatelessWidget {
  const _TodayDelivery({required this.d});
  final Json d;
  @override
  Widget build(BuildContext context) {
    final at = d.time('deliveredAt');
    final until = d.time('reportUntil');
    final dispute = d.sOrNull('dispute');
    if (dispute != null) {
      return Note(
        switch (dispute) {
          'open' => 'You reported today’s delivery. The partner has been told to bring it today. If it doesn’t come by 9 PM, the bottle goes back to your plan.',
          'redelivered' => 'The partner brought it again.',
          'customer_right' => 'The bottle went back to your plan.',
          _ => 'JalLink checked your report: the delivery was confirmed.',
        },
        tone: dispute == 'open' ? Tone.marigold : Tone.teal,
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(color: C.leafTint, borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        Container(width: 32, height: 32, decoration: const BoxDecoration(color: C.leaf, shape: BoxShape.circle), child: const Icon(Icons.check_rounded, color: Colors.white, size: 18)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Tr('Today ${at == null ? '' : clock(at)}, ${plural(d.i('bottles'), 'bottle')} delivered', style: Tx.strong),
            if (d.b('canReport') && until != null) Tr('Report a problem until ${clock(until)}', style: const TextStyle(fontSize: 13, color: C.muted)),
          ]),
        ),
        if (d.b('canReport')) TextButton(onPressed: () => reportSheet(context, d), child: const Tr('Not received?', style: TextStyle(color: C.redText, fontWeight: FontWeight.w600))),
      ]),
    );
  }
}

Future<void> reportSheet(BuildContext context, Json d) async {
  final partner = session.me?.m('plan')?.m('partner') ?? {};
  final who = firstName(partner.s('owner')).isEmpty ? 'The partner' : firstName(partner.s('owner'));
  final at = d.time('deliveredAt');
  var reason = 'not_received';
  final details = TextEditingController();
  const reasons = [('not_received', 'The bottle didn’t come'), ('wrong_count', 'Fewer bottles than marked'), ('damaged', 'Jar damaged or leaking'), ('quality', 'Water quality problem'), ('other', 'Something else')];
  await sheet<void>(context, (ctx) => StatefulBuilder(
        builder: (ctx, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Tr('What went wrong?', style: Tx.d(26)),
          Tr('Today${at == null ? '' : ' ${clock(at)}'} · ${plural(d.i('bottles'), 'bottle')} · $who', style: Tx.bodyMuted),
          const SizedBox(height: 8),
          RadioGroup<String>(
            groupValue: reason,
            onChanged: (v) => set(() => reason = v ?? reason),
            child: Column(children: [for (final (v, t) in reasons) RadioListTile<String>(value: v, title: Tr(t, style: Tx.body), contentPadding: EdgeInsets.zero)]),
          ),
          Field(label: 'More details (optional)', controller: details, lines: 2, caps: TextCapitalization.sentences),
          const SizedBox(height: 10),
          Note('$who is asked to bring it today. If not, the bottle stays in your plan and your end date moves by a day.'),
          const SizedBox(height: 12),
          Btn('Send report', kind: BtnKind.danger, onTap: () async {
            final r = await run(() => api.post('/deliveries/${d.s('id')}/report', {'reason': reason, 'details': details.text.trim()}), done: 'Reported. The partner has been told.');
            if (r == null) return;
            await session.refresh();
            if (ctx.mounted) Navigator.pop(ctx);
          }),
        ]),
      ));
}

// ------------------------------------------------------------ bulk order

class BulkOrder extends StatefulWidget {
  const BulkOrder({super.key, required this.plan});
  final Json plan;
  @override
  State<BulkOrder> createState() => _BulkOrderState();
}

class _BulkOrderState extends State<BulkOrder> {
  late final cfg = session.me?.m('config') ?? {};
  late int bottles = cfg.i('bulkMin', 5) < 10 ? 10 : cfg.i('bulkMin', 5);
  late String date = addDaysYmd(todayIst(), 1);
  Json? bill;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _quote();
  }

  late String? slot = widget.plan.m('slot')?.s('code');
  List<Json> get _slots {
    final l = widget.plan.m('partner')?.l('slots') ?? const [];
    return l.isEmpty ? [widget.plan.m('slot') ?? {}] : l;
  }

  Map<String, dynamic> get _body => {'bottles': bottles, 'date': date, 'slot': slot};

  Future<void> _quote() async {
    final my = ++_seq;
    try {
      final r = await api.post('/bulk', {..._body, 'quote': true});
      if (mounted && my == _seq) setState(() => bill = r.m('bill'));
    } on ApiException catch (e) {
      if (mounted && my == _seq) {
        setState(() => bill = null);
        toast(e.message);
      }
    }
  }

  Future<void> _order() async {
    final r = await run(() => api.post('/bulk', _body));
    if (r == null || !mounted) return;
    if (!await payNow(context, r.m('payment')!)) return;
    if (!mounted) return;
    Navigator.pop(context);
    toast('Bulk order sent. The partner has an hour to accept.');
  }

  @override
  Widget build(BuildContext context) {
    final min = cfg.i('bulkMin', 5);
    final dates = [for (var i = 1; i <= 14; i++) addDaysYmd(todayIst(), i)];
    return Screen(
      title: 'Bulk order',
      sub: 'Extra bottles for a function. Not taken from your plan.',
      children: [
        Row(children: [const Expanded(child: Tr('Bottles', style: Tx.strong)), Counter(value: bottles, min: min, max: 200, onChanged: (v) => setState(() { bottles = v; _quote(); }))]),
        P('At least $min bottles, ordered a day ahead.'),
        const Label('Day'),
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final d in dates) Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Tr(d == addDaysYmd(todayIst(), 1) ? 'Tomorrow' : dayShort(d)), selected: d == date, onSelected: (_) => setState(() { date = d; _quote(); }))),
          ]),
        ),
        const Label('Time'),
        Pills<String>(options: [for (final x in _slots) (x.s('code'), x.s('label'))], selected: {if (slot != null) slot!}, onTap: (v) => setState(() { slot = v; _quote(); })),
        KV('From', widget.plan.m('partner')?.s('name') ?? ''),
        if (bill != null)
          Box(
            child: Column(children: [
              KV('$bottles bottles × ${rupee(widget.plan.i('price'))}', rupee(bill!.i('base'))),
              if (bill!.i('fee') > 0) KV('JalLink fee', rupee(bill!.i('fee'))),
              KV('To pay', rupee(bill!.i('amount')), big: true),
            ]),
          ),
        const Note('The partner has an hour to accept. Your money is only held until then.'),
        _OpenBulk(),
      ],
      bottom: Btn(bill == null ? 'Getting the price…' : 'Pay ${rupee(bill!.i('amount'))}', onTap: bill == null ? null : _order),
    );
  }
}

class _OpenBulk extends StatelessWidget {
  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
        future: api.get('/bulk'),
        builder: (context, snap) {
          final list = snap.data?.l('orders') ?? const [];
          if (list.isEmpty) return const SizedBox();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Label('Your bulk orders'),
            for (final o in list) KV('${dayShort(o.s('date'))} · ${o.s('partner')}', '${o.i('bottles')} bottles · ${o.s('status') == 'accepted' ? 'accepted' : 'waiting'}'),
          ]);
        },
      );
}

// ------------------------------------------------------------ notifications

class NotificationsPage extends StatelessWidget {
  const NotificationsPage({super.key});
  @override
  Widget build(BuildContext context) => Loader(
        title: 'Notifications',
        load: () async {
          final r = await api.get('/notifications');
          api.post('/notifications/read').then((_) => session.refresh()).ignore();
          return r;
        },
        builder: (context, data, reload) {
          final items = data.l('items');
          return Screen(
            title: 'Notifications',
            onRefresh: reload,
            gap: 0,
            children: [
              if (items.isEmpty) const Empty(text: 'Nothing yet. Delivery messages and reminders show up here.', icon: Icons.notifications_none_rounded),
              for (final n in items)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(margin: const EdgeInsets.only(top: 7, right: 12), width: 8, height: 8, decoration: BoxDecoration(color: n['read_at'] == null ? C.marigold : Colors.transparent, shape: BoxShape.circle)),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Tr(n.s('title'), style: Tx.strong),
                        if (n.s('body').isNotEmpty) Tr(n.s('body'), style: Tx.bodyMuted),
                        const SizedBox(height: 2),
                        Tr(when(n.time('created_at')), style: const TextStyle(fontSize: 12.5, color: C.muted)),
                      ]),
                    ),
                  ]),
                ),
            ],
          );
        },
      );
}

// ------------------------------------------------------------ ads

class _HomeAds extends StatelessWidget {
  const _HomeAds();
  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
        future: _ads ??= api.get('/banners?place=home_ad'),
        builder: (context, s) {
          final items = s.data?.l('items') ?? const <Json>[];
          if (items.isEmpty) return const SizedBox.shrink();
          return Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: AdCarousel(items: items));
        },
      );
}

Future<Json>? _ads;

/// Banners that change every 4 seconds. Home ads carry an "Ad" label (Play policy: ads are marked).
class AdCarousel extends StatefulWidget {
  const AdCarousel({super.key, required this.items, this.ad = true});
  final List<Json> items;
  final bool ad;
  @override
  State<AdCarousel> createState() => _AdCarouselState();
}

class _AdCarouselState extends State<AdCarousel> {
  final _pc = PageController();
  Timer? _t;
  int _i = 0;
  @override
  void initState() {
    super.initState();
    if (widget.items.length > 1) {
      _t = Timer.periodic(const Duration(seconds: 4), (_) {
        if (!_pc.hasClients) return;
        _i = (_i + 1) % widget.items.length;
        _pc.animateToPage(_i, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 132,
        child: Stack(children: [
          PageView(
            controller: _pc,
            onPageChanged: (i) => setState(() => _i = i),
            children: [
              for (final b in widget.items)
                GestureDetector(
                  onTap: b.sOrNull('link') == null
                      ? null
                      : () {
                          api.post('/banners/${b.s('id')}/click').ignore();
                          openWeb(b.s('link'));
                        },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(fit: StackFit.expand, children: [
                      if (b.sOrNull('image') != null) NetPic(b.s('image'), height: 132, radius: 0) else Container(color: C.navy),
                      Container(decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xCC001A40), Color(0x00001A40)]))),
                      Positioned(
                        left: 14,
                        right: 14,
                        bottom: 12,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Tr(b.s('title'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
                          if (b.sOrNull('subtitle') != null) Tr(b.s('subtitle'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 13.5)),
                        ]),
                      ),
                    ]),
                  ),
                ),
            ],
          ),
          if (widget.ad)
            Positioned(top: 8, left: 8, child: Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)), child: const Tr('Ad', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: C.ink)))),
          if (widget.items.length > 1)
            Positioned(
              right: 12,
              bottom: 10,
              child: Row(children: [for (var i = 0; i < widget.items.length; i++) Container(width: 7, height: 7, margin: const EdgeInsets.only(left: 4), decoration: BoxDecoration(shape: BoxShape.circle, color: i == _i ? Colors.white : Colors.white38))]),
            ),
        ]),
      );
}
