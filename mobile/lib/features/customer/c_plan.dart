import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/remote.dart';
import '../../data/store.dart';

String _ymd(String s) {
  final d = DateTime.tryParse(s);
  return d == null ? s : dayShort(d);
}

// =====================================================================
// My Plan tab
// =====================================================================
class MyPlanTab extends ConsumerWidget {
  const MyPlanTab({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final s = me.m('subscription');
    final p = me.m('partner');
    if (s == null) {
      return AppPage(title: 'My Plan', showBack: false, children: [
        const Gap(40),
        const Icon(Icons.water_drop_outlined, size: 54, color: Color(0xFF94A3B8)),
        const Gap(10),
        const Muted('No plan yet. Pick a supplier near you and choose a plan.', align: TextAlign.center, size: 15),
        const Gap(16),
        FilledButton(onPressed: () => context.go('/c/home'), child: const Text('Find a supplier')),
        const Gap(8),
        TextButton(onPressed: () => context.push('/c/history'), child: const Text('Order history')),
      ]);
    }
    final kind = s.s('kind');
    final bill = s.m('bill');
    final ap = me.m('autopay') ?? const {};
    final jars = me.m('jars');
    final sc = me.m('schedule');
    return AppPage(
      title: 'My Plan',
      showBack: false,
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(planKindLabel(kind), style: sora(19, color: c.text))),
                  Pill(s.b('paused') ? 'Paused' : (s.s('status') == 'pending_payment' ? 'Starting' : 'Active'), tone: s.b('paused') ? Tone.gold : Tone.ok),
                ]),
                Muted(p?.s('name') ?? ''),
                const Gap(10),
                KV('Price a jar', '${rs(s.i('pricePerJar'))}${s.s('tier') == 'premium' ? ' (upper floor)' : ''}'),
                if (kind != 'monthly_bill') KV('Jars', '${s.i('jarsLeft')} left of ${s.i('jarsTotal')}'),
                if (kind == 'monthly_bill') KV('Jars this month', '${s.i('monthJars')}'),
                if (s.date('startsOn') != null) KV('Started', dateFull(s.date('startsOn')!)),
                if (s.date('endsOn') != null) KV('Use by', dateFull(s.date('endsOn')!)),
                if (jars != null) KV('Jars at home', '${jars.i('atHome')} (deposit ${rs(jars.i('depositPaid'))})'),
              ]),
            ),
            if (me.m('nextPlan') != null)
              InfoBox('Next plan already paid: ${me.m('nextPlan')!.i('jars')} jars for ${rs(me.m('nextPlan')!.i('pricePaid'))}. It starts when this one ends.', tone: Tone.ok, icon: Icons.check_circle_rounded),
            if (bill != null && kind != 'monthly_bill') ...[
              const SectionTitle('What you paid'),
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  KV('Plan', rs2(bill.i('subtotal'))),
                  if (bill.i('supplierOffer') > 0) KV('Supplier offer', '− ${rs2(bill.i('supplierOffer'))}', positive: true),
                  if (bill.i('platformFee') > 0) KV('JalLink fee', rs2(bill.i('platformFee'))),
                  if (bill.i('discount') > 0) KV(_discountLabel(bill.s('discountKind')), '− ${rs2(bill.i('discount'))}', positive: true),
                  if (bill.i('deposit') > 0) KV('Jar deposit (refundable)', rs2(bill.i('deposit'))),
                  KV('Total', rs2(bill.i('total')), total: true),
                ]),
              ),
            ],
            if (kind == 'monthly_bill' && me.l('bills').isNotEmpty) ...[
              const SectionTitle('Monthly bills'),
              ListGroup(children: [
                for (final b in me.l('bills'))
                  RowTile(
                    icon: Icons.receipt_long_rounded,
                    title: '${DateTime.tryParse(b.s('month')) == null ? b.s('month') : monthYear(DateTime.parse(b.s('month')))} · ${b.i('jars')} jars',
                    subtitle: b.s('status') == 'paid' ? 'Paid' : (b.s('status') == 'due' ? 'Due' : b.s('status')),
                    trailing: Text(rs(b.i('amount')), style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
                    chevron: false,
                  ),
              ]),
            ],
            const SectionTitle('Manage'),
            ListGroup(children: [
              RowTile(
                icon: Icons.autorenew_rounded,
                tone: Tone.ok,
                title: 'AutoPay',
                subtitle: ap.b('on') ? 'On · up to ${rs(ap.i('max'))} a charge' : 'Off · renew by hand',
                onTap: () => context.push('/c/autopay'),
              ),
              if (kind != 'pack' && sc != null)
                RowTile(
                  icon: Icons.calendar_month_rounded,
                  title: 'Delivery days and time',
                  subtitle: '${_freq(sc.s('frequency'))} · ${sc.i('jarsPerDelivery')} jar${sc.i('jarsPerDelivery') > 1 ? 's' : ''} · ${sc.s('slot')}',
                  onTap: () => _editSchedule(context, ref, sc),
                ),
              if (kind != 'pack') RowTile(icon: Icons.event_busy_rounded, title: 'Skip a day or pause', onTap: () => context.push('/c/skip')),
              RowTile(icon: Icons.add_shopping_cart_rounded, title: 'Buy next plan now', subtitle: 'Starts when this one ends', onTap: () => context.push('/c/supplier/${s.s('partnerId')}')),
              RowTile(icon: Icons.receipt_long_rounded, title: 'Orders, deliveries and refunds', onTap: () => context.push('/c/history')),
              RowTile(icon: Icons.cancel_outlined, tone: Tone.danger, titleColor: c.danger, title: 'Cancel plan', onTap: () => context.push('/c/cancel')),
            ]),
          ]);
        }),
      ],
    );
  }
}

String _discountLabel(String k) => switch (k) {
      'coupon' => 'Coupon',
      'welcome' => 'Welcome offer',
      'credit' => 'JalLink credit',
      _ => 'Discount',
    };

String _freq(String f) => switch (f) {
      'alternate' => 'Every other day',
      'weekdays' => 'Chosen weekdays',
      _ => 'Every day',
    };

Future<void> _editSchedule(BuildContext context, WidgetRef ref, Json sc) async {
  final slots = ref.read(meProvider).m('partner')?.l('slots') ?? const <Json>[];
  var freq = sc.s('frequency', 'daily');
  var jpd = sc.i('jarsPerDelivery', 1);
  var slotId = sc.sOrNull('slotId');
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (ctx) => Theme(
      data: AppTheme.light,
      child: StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Delivery days and time', style: sora(19, color: ctx.c.text)),
              const FieldLabel('How often'),
              Segmented<String>(options: const [('daily', 'Every day'), ('alternate', 'Other day')], value: freq == 'weekdays' ? 'daily' : freq, onChanged: (v) => set(() => freq = v)),
              const FieldLabel('Jars each time'),
              Stepper2(value: jpd, min: 1, max: 5, onChanged: (v) => set(() => jpd = v)),
              if (slots.isNotEmpty) ...[
                const FieldLabel('Time'),
                Wrap(spacing: 8, children: [
                  for (final s in slots) ChoiceChip(label: Text(s.s('label')), selected: slotId == s.s('id'), onSelected: (_) => set(() => slotId = s.s('id'))),
                ]),
              ],
              const Hint('Changes start from the next possible day (cut-off 8 PM).'),
              const Gap(14),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
            ]),
          ),
        ),
      ),
    ),
  );
  if (saved != true) return;
  await ref.read(sessionProvider.notifier).act('PUT', '/me/schedule', {'frequency': freq, 'jarsPerDelivery': jpd, if (slotId != null) 'slotId': slotId});
}

// =====================================================================
// AutoPay
// =====================================================================
class AutoPayScreen extends ConsumerStatefulWidget {
  const AutoPayScreen({super.key});
  @override
  ConsumerState<AutoPayScreen> createState() => _AutoPayScreenState();
}

class _AutoPayScreenState extends ConsumerState<AutoPayScreen> {
  late final _max = TextEditingController(text: '${(ref.read(meProvider).m('autopay')?.i('max', 200000) ?? 200000) ~/ 100}');

  @override
  void dispose() {
    _max.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final ap = me.m('autopay') ?? const {};
    final ch = ap.m('nextCharge');
    final bill = me.m('subscription')?.s('kind') == 'monthly_bill';
    final ctl = ref.read(sessionProvider.notifier);
    return AppPage(title: 'AutoPay', children: [
      Builder(builder: (context) {
        final c = context.c;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: ap.b('on'),
                onChanged: bill && ap.b('on')
                    ? null
                    : (v) async {
                        if (!v && !await confirmSheet(context, title: 'Turn off AutoPay?', body: 'Your plan will not renew by itself. Any charge that is waiting is cancelled.', confirm: 'Turn off')) return;
                        await ctl.act('POST', '/me/autopay', {'on': v, if (v) 'max': int.tryParse(_max.text.trim()) ?? 2000});
                      },
                title: Text(ap.b('on') ? 'AutoPay is on' : 'AutoPay is off', style: sora(17, color: c.text)),
                subtitle: Muted(bill ? 'The monthly bill always uses AutoPay. Cancel the plan to stop it.' : 'Renews your plan when 3 jars are left.'),
              ),
              const FieldLabel('Maximum per charge (₹)'),
              Row(children: [
                Expanded(child: TextField(controller: _max, keyboardType: TextInputType.number, decoration: fieldDecoration(context, hint: '2000'))),
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(90, 52)),
                  onPressed: () async {
                    if (await ctl.act('POST', '/me/autopay', {'on': true, 'max': int.tryParse(_max.text.trim()) ?? 2000}) != null && context.mounted) toast(context, 'AutoPay limit saved');
                  },
                  child: const Text('Save'),
                ),
              ]),
            ]),
          ),
          if (ch != null) ...[
            const SectionTitle('Next charge'),
            AppCard(
              borderColor: ch.b('needsApproval') ? c.danger : null,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final l in ch.l('lines')) KV(l.s('label'), l.i('amount') < 0 ? '− ${rs2(-l.i('amount'))}' : rs2(l.i('amount')), positive: l.i('amount') < 0),
                KV(ch.date('at') == null ? 'Amount' : 'On ${dateFull(ch.date('at')!)}', rs2(ch.i('amount')), total: true),
                if (ch.b('needsApproval'))
                  const InfoBox('This is more than your AutoPay limit, so it will not be taken. Raise the limit above or buy the next plan by hand.', tone: Tone.danger),
              ]),
            ),
          ],
          const SectionTitle('How it works'),
          const InfoBox(
            'You approve AutoPay once in your UPI app with a maximum amount.\n'
            '• We work out the exact amount first: your JalLink credit is taken off before the notice.\n'
            '• You get a notice 24 hours before every charge.\n'
            '• You can turn it off any time here or in your UPI app.',
            tone: Tone.sky,
          ),
        ]);
      }),
    ]);
  }
}

// =====================================================================
// Skip a day / pause
// =====================================================================
class SkipPauseScreen extends ConsumerWidget {
  const SkipPauseScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final ctl = ref.read(sessionProvider.notifier);
    final upcoming = me.strings('upcoming');
    final skipped = me.strings('skipped').toSet();
    final now = DateTime.now();
    final cutoff = DateTime(now.year, now.month, now.day).add(Duration(days: now.hour >= 20 ? 2 : 1));
    return AppPage(title: 'Skip or pause', children: [
      Builder(builder: (context) {
        final c = context.c;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Muted('Tap a day to skip it (tap again to undo). Skipped jars stay in your plan. Cut-off is 8 PM the day before.'),
          const Gap(10),
          if (upcoming.isEmpty) const Muted('No upcoming deliveries.'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final d in upcoming)
              () {
                final day = DateTime.tryParse(d);
                final locked = day == null || day.isBefore(cutoff);
                final off = skipped.contains(d);
                return FilterChip(
                  label: Text(_ymd(d)),
                  selected: off,
                  showCheckmark: false,
                  avatar: Icon(off ? Icons.close_rounded : Icons.water_drop_rounded, size: 16, color: off ? c.danger : c.primary),
                  onSelected: locked ? null : (_) => ctl.act('POST', '/me/skip', {'date': d}),
                );
              }(),
          ]),
          const SectionTitle('Pause deliveries'),
          const Muted('Going away? Pause for some days. Your plan end date moves by the same days.'),
          const Gap(10),
          Wrap(spacing: 8, children: [
            for (final n in const [3, 7, 15])
              OutlinedButton(
                onPressed: () async {
                  if (!await confirmSheet(context, title: 'Pause for $n days?', body: 'Starting tomorrow. Your plan end date moves by $n days.', confirm: 'Pause')) return;
                  if (await ctl.act('POST', '/me/pause', {'days': n}) != null && context.mounted) toast(context, 'Paused for $n days');
                },
                child: Text('$n days'),
              ),
          ]),
          if (me.l('pauses').isNotEmpty) ...[
            const Gap(10),
            for (final p in me.l('pauses')) Muted('Paused ${_ymd(p.s('from_date'))} to ${_ymd(p.s('to_date'))}'),
          ],
        ]);
      }),
    ]);
  }
}

// =====================================================================
// Cancel plan
// =====================================================================
class CancelPlanScreen extends ConsumerStatefulWidget {
  const CancelPlanScreen({super.key});
  @override
  ConsumerState<CancelPlanScreen> createState() => _CancelPlanScreenState();
}

class _CancelPlanScreenState extends ConsumerState<CancelPlanScreen> {
  String _reason = 'Moving home';
  Json? _done;

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final s = me.m('subscription');
    if (_done != null) {
      final r = _done!;
      return AppPage(title: 'Plan cancelled', children: [
        const Gap(20),
        const Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 64),
        const Gap(10),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            KV('Back to your UPI / card', rs2(r.i('cash'))),
            if (r.i('credit') > 0) KV('Back as JalLink credit', rs2(r.i('credit'))),
          ]),
        ),
        const InfoBox('Refunds reach your account in 5–7 working days. Your jar deposit comes back when the supplier collects the jars.', tone: Tone.sky),
        const Gap(14),
        FilledButton(onPressed: () => context.go('/c/home'), child: const Text('Done')),
      ]);
    }
    return AppPage(
      title: 'Cancel plan',
      bottom: Builder(
        builder: (context) => FilledButton(
          style: FilledButton.styleFrom(backgroundColor: context.c.danger, minimumSize: const Size.fromHeight(52)),
          onPressed: s == null
              ? null
              : () async {
                  if (!await confirmSheet(context, title: 'Cancel your plan?', body: 'Deliveries stop. Unused jars are refunded.', confirm: 'Cancel plan', danger: true)) return;
                  final j = await ref.read(sessionProvider.notifier).act('POST', '/me/cancel-plan', {'reason': _reason});
                  if (j != null && mounted) setState(() => _done = j.m('refund') ?? const {});
                },
          child: const Text('Cancel plan'),
        ),
      ),
      children: [
        const InfoBox(
          'What you get back:\n'
          '• Unused jars: the part you paid in money goes back to your UPI / card.\n'
          '• The part paid with JalLink credit comes back as credit.\n'
          '• The ₹10 JalLink fee is refunded only if no jar was delivered.\n'
          '• Jar deposit: back when the supplier collects the jars.',
          tone: Tone.sky,
        ),
        const SectionTitle('Why are you cancelling?'),
        for (final r in const ['Moving home', 'Water quality', 'Late or missed deliveries', 'Too expensive', 'Other'])
          OptionCard(title: r, selected: _reason == r, onTap: () => setState(() => _reason = r)),
      ],
    );
  }
}

// =====================================================================
// Report a problem
// =====================================================================
class IssueScreen extends ConsumerStatefulWidget {
  const IssueScreen({super.key});
  @override
  ConsumerState<IssueScreen> createState() => _IssueScreenState();
}

class _IssueScreenState extends ConsumerState<IssueScreen> {
  final _sel = <String>{};
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const reasons = [('not_delivered', 'Jar not delivered'), ('leaking', 'Jar leaking or damaged'), ('quality', 'Water quality'), ('late', 'Came very late'), ('behaviour', 'Delivery person behaviour'), ('other', 'Something else')];
    return AppPage(
      title: 'Report a problem',
      bottom: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: _sel.isEmpty
            ? null
            : () async {
                try {
                  final j = await Api.instance.post('/me/issue', {'reasons': _sel.toList(), 'note': _note.text.trim()}) as Map;
                  if (!context.mounted) return;
                  toast(context, 'Sent. Ticket ${j['ticketNo']}');
                  context.pop();
                } on ApiException catch (e) {
                  showAppMessage(e.message);
                }
              },
        child: const Text('Send'),
      ),
      children: [
        const Muted('About your last delivery. The supplier must answer within 2 hours.'),
        const Gap(10),
        for (final (k, label) in reasons)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _sel.contains(k),
            onChanged: (v) => setState(() => v == true ? _sel.add(k) : _sel.remove(k)),
            title: Text(label),
          ),
        const FieldLabel('Details (optional)'),
        TextField(controller: _note, maxLines: 3, decoration: fieldDecoration(context, hint: 'What happened?')),
      ],
    );
  }
}

// =====================================================================
// History: orders, deliveries (with door photo), refunds
// =====================================================================
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});
  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  int _tab = 0;
  @override
  Widget build(BuildContext context) {
    final async = ref.watch(historyProvider);
    return AppPage(title: 'History', children: [
      TabPills(labels: const ['Deliveries', 'Payments', 'Refunds'], selected: _tab, onTap: (i) => setState(() => _tab = i)),
      const Gap(10),
      if (!async.hasValue)
        Padding(padding: const EdgeInsets.only(top: 40), child: async.hasError ? Muted('${async.error}') : const Center(child: CircularProgressIndicator()))
      else
        Builder(builder: (context) {
          final h = async.requireValue;
          final c = context.c;
          if (_tab == 0) {
            final list = h.l('deliveries').where((d) => d.s('status') != 'scheduled').toList();
            if (list.isEmpty) return const Muted('No deliveries yet.');
            return ListGroup(children: [
              for (final d in list)
                RowTile(
                  icon: d.b('leftAtDoor') ? Icons.door_front_door_outlined : Icons.water_drop_rounded,
                  title: '${_ymd(d.s('date'))} · ${d.i('jars')} jar${d.i('jars') > 1 ? 's' : ''}',
                  subtitle: _deliveryStatus(d),
                  chevron: d.b('hasPhoto'),
                  trailing: d.b('hasPhoto') ? Icon(Icons.photo_camera_rounded, color: c.primary) : null,
                  onTap: d.b('hasPhoto') ? () => _showPhoto(context, d.s('id')) : null,
                ),
            ]);
          }
          if (_tab == 1) {
            final list = h.l('orders');
            if (list.isEmpty) return const Muted('No payments yet.');
            return Column(children: [
              for (final o in list)
                AppCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text('${planKindLabel(o.sOrNull('kind'))}${o.i('jars') > 0 ? ' · ${o.i('jars')} jars' : ''}', style: TextStyle(fontWeight: FontWeight.w700, color: c.text))),
                      Pill(_orderStatus(o.s('status')), tone: o.s('status') == 'paid' ? Tone.ok : Tone.muted),
                    ]),
                    Muted('${o.s('date')}${o.b('autopay') ? ' · AutoPay' : ''} · ${o.s('orderNo')}', size: 12.5),
                    const Gap(6),
                    if (o.i('subtotal') > 0) KV('Plan', rs2(o.i('subtotal'))),
                    if (o.i('supplierOffer') > 0) KV('Supplier offer', '− ${rs2(o.i('supplierOffer'))}', positive: true),
                    if (o.i('fee') > 0) KV('JalLink fee', rs2(o.i('fee'))),
                    if (o.i('discount') > 0) KV('Discount', '− ${rs2(o.i('discount'))}', positive: true),
                    if (o.i('deposit') > 0) KV('Jar deposit', rs2(o.i('deposit'))),
                    KV('Total', rs2(o.i('total')), total: true),
                  ]),
                ),
            ]);
          }
          final list = h.l('refunds');
          if (list.isEmpty) return const Muted('No refunds.');
          return ListGroup(children: [
            for (final r in list)
              RowTile(icon: Icons.undo_rounded, tone: Tone.ok, title: rs2(r.i('amount')), subtitle: '${r.s('date')} · ${r.s('reason')}', chevron: false),
          ]);
        }),
    ]);
  }
}

String _deliveryStatus(Json d) => switch (d.s('status')) {
      'delivered' || 'completed' => d.b('leftAtDoor') ? 'Left at your door' : 'Delivered',
      'skipped' => 'Skipped',
      'issue' => 'Problem reported',
      'failed' => 'Not delivered',
      'cancelled' => 'Cancelled',
      _ => d.s('status'),
    };

String _orderStatus(String s) => switch (s) {
      'paid' => 'Paid',
      'created' => 'On hold',
      'cancelled' => 'Released',
      'refunded' => 'Refunded',
      _ => s,
    };

void _showPhoto(BuildContext context, String id) {
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: Consumer(builder: (ctx, ref, _) {
        final a = ref.watch(deliveryPhotoProvider(id));
        if (!a.hasValue) {
          return SizedBox(height: 240, child: Center(child: a.hasError ? Text('${a.error}') : const CircularProgressIndicator()));
        }
        final data = a.requireValue;
        final i = data.indexOf(',');
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Image.memory(base64Decode(i < 0 ? data : data.substring(i + 1)), fit: BoxFit.contain),
          const Padding(padding: EdgeInsets.all(12), child: Text('Photo taken by the delivery person at your door')),
        ]);
      }),
    ),
  );
}
