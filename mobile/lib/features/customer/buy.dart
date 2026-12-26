import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/links.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/payments.dart';
import '../../data/session.dart';
import '../../core/i18n.dart';

// ============================================================ partners near you

class FindPartner extends StatelessWidget {
  const FindPartner({super.key});
  @override
  Widget build(BuildContext context) => Loader(
        title: 'Partners near you',
        load: () => api.get('/partners/near'),
        builder: (context, data, reload) {
          final list = data.l('partners');
          if (list.isEmpty) return const NoPartner();
          final a = session.me?.m('address');
          final floor = a?.i('floor') ?? 0;
          final lift = a?.b('hasLift') ?? false;
          return Screen(
            title: 'Partners near you',
            sub: 'Delivering to ${a?.sOrNull('society') ?? a?.sOrNull('area') ?? tr('your address')} · prices for ${floor == 0 ? tr('ground floor') : tr('floor $floor')}${floor > 0 ? (lift ? tr(', lift') : tr(', no lift')) : ''}',
            onRefresh: reload,
            gap: 0,
            children: [
              for (final p in list) _PartnerRow(p: p),
              const SizedBox(height: 14),
              LinkBtn('Have a partner’s number? Search by number', icon: Icons.search_rounded, onTap: () => push(context, const SearchByNumber())),
            ],
          );
        },
      );
}

class _PartnerRow extends StatelessWidget {
  const _PartnerRow({required this.p});
  final Json p;
  @override
  Widget build(BuildContext context) {
    final slots = p.l('slots').map((s) => s.s('label')).join(', ');
    final km = p.dOrNull('distanceKm');
    final accepting = p['accepting'] != false;
    return InkWell(
      onTap: () => push(context, PartnerDetail(offer: p)),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
        child: Row(children: [
          Avatar(initials(p.s('name'))),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Tr(p.s('name'), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600)),
              Tr([p.sOrNull('owner'), if (km != null) '$km km', if (p.b('isNew')) 'New on JalLink'].whereType<String>().join(' · '), style: Tx.small),
              Tr(accepting ? slots : 'Not taking new customers now', style: TextStyle(fontSize: 13, color: accepting ? C.muted : C.marigoldDeep)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Tr(rupee(p.i('price')), style: Tx.d(22)),
            const Tr('a bottle', style: TextStyle(fontSize: 12.5, color: C.muted)),
          ]),
        ]),
      ),
    );
  }
}

/// Nobody delivers here: nearby partners to call, search by number, waiting list.
class NoPartner extends StatelessWidget {
  const NoPartner({super.key});
  @override
  Widget build(BuildContext context) => Loader(
        load: () => api.get('/partners/nearby'),
        builder: (context, data, reload) {
          final near = data.l('partners');
          return Screen(
            title: 'Nobody delivers here yet',
            sub: addressLine(session.me?.m('address')),
            children: [
              const Center(child: Jar(fill: 0, width: 96, label: 'Empty jar')),
              P(near.isEmpty ? 'No JalLink partner is close to you yet. Join the waiting list and we’ll tell you as soon as one starts here.' : 'These partners are close. Call and ask them to add your area. Once they do, you can order here.', color: C.ink, size: 15.5),
              for (final p in near)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
                  child: Row(children: [
                    Avatar(initials(p.s('name')), size: 40),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Tr(p.s('name'), style: Tx.strong), Tr('${p.s('km')} km away', style: Tx.small)])),
                    RoundBtn(Icons.call_rounded, label: 'Call ${p.s('name')}', onTap: () => callPhone(p.s('phone'))),
                    const SizedBox(width: 8),
                    RoundBtn(Icons.chat_outlined, label: 'WhatsApp ${p.s('name')}', onTap: () => whatsApp(p.s('phone'), 'Hello, I found you on JalLink. Do you deliver water jars to ${addressLine(session.me?.m('address'))}?')),
                  ]),
                ),
              Btn('Search by partner’s number', kind: BtnKind.ghost, icon: Icons.search_rounded, height: 50, onTap: () async => push(context, const SearchByNumber())),
            ],
            bottom: Btn('Tell me when someone delivers here', kind: BtnKind.marigold, onTap: () async {
              await run(() => api.post('/waitlist'), done: 'Done. We’ll send you a message.');
            }),
          );
        },
      );
}

class SearchByNumber extends StatefulWidget {
  const SearchByNumber({super.key});
  @override
  State<SearchByNumber> createState() => _SearchByNumberState();
}

class _SearchByNumberState extends State<SearchByNumber> {
  final phone = TextEditingController();
  Json? result;
  String? error;

  Future<void> _find() async {
    if (!validPhone(phone.text)) return setState(() => error = 'Enter a 10-digit mobile number.');
    setState(() {
      error = null;
      result = null;
    });
    try {
      final r = await api.get('/partners/by-phone?phone=${phone.text.trim()}');
      setState(() => result = r);
    } on ApiException catch (e) {
      setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = result;
    final p = r?.m('partner');
    final offer = r?.m('offer');
    return Screen(
      title: 'Find by number',
      sub: 'Your water supplier’s mobile number',
      children: [
        PhoneField(controller: phone, label: 'Partner’s mobile number', error: error, autofocus: true),
        if (r == null) Btn('Find', kind: BtnKind.ghost, height: 50, onTap: _find),
        if (p != null)
          Box(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Avatar(initials(p.s('name')), size: 52),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Tr(p.s('name'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)), Tr('${p.s('owner')} · ${p.strings('areas').join(', ')}', style: Tx.small)])),
              ]),
              const SizedBox(height: 10),
              if (offer != null) KV('Price for you', '${rupee(offer.i('price'))} a bottle'),
              KV('Delivery times', p.l('slots').map((s) => s.s('label')).join(', ')),
              KV('Delivers to you', r!.b('deliversToYou') ? 'Yes' : 'Not yet', color: r.b('deliversToYou') ? C.leafText : C.marigoldDeep),
            ]),
          ),
        if (p != null && !r!.b('deliversToYou')) Note('${p.s('name')} doesn’t deliver to your address yet. Call ${firstName(p.s('owner'))} and ask to add your area.', tone: Tone.marigold),
      ],
      bottom: p == null
          ? null
          : (r!.b('deliversToYou') && offer != null
              ? Btn('See plans from ${p.s('name')}', onTap: () async => push(context, PartnerDetail(offer: offer)))
              : Btn('Call ${firstName(p.s('owner'))}', icon: Icons.call_rounded, onTap: () => callPhone(p.s('phone')))),
    );
  }
}

// ============================================================ one partner

class PartnerDetail extends StatelessWidget {
  const PartnerDetail({super.key, required this.offer});
  final Json offer; // one row from /partners/near
  @override
  Widget build(BuildContext context) {
    final km = offer.dOrNull('distanceKm');
    final accepting = offer['accepting'] != false;
    final upper = offer.i('priceUpper') != offer.i('priceNormal');
    return Screen(
      title: offer.s('name'),
      sub: [offer.sOrNull('owner'), if (km != null) '$km km', offer.sOrNull('code')].whereType<String>().join(' · '),
      children: [
        Box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Tr('Your price', style: Tx.small),
            Tr('${rupee(offer.i('price'))} a bottle', style: Tx.d(30)),
            if (upper) Tr('${rupee(offer.i('priceNormal'))} normally, ${rupee(offer.i('priceUpper'))} from the upper floors without a lift.', style: Tx.small),
            const SizedBox(height: 10),
            KV('Delivery times', offer.l('slots').map((s) => s.s('label')).join(', ')),
            if (offer.sOrNull('waterSource') != null) KV('Water', offer.s('waterSource')),
            if (offer.s('areas').isNotEmpty) KV('Areas', offer.s('areas')),
            if (offer.b('isNew')) const Padding(padding: EdgeInsets.only(top: 6), child: Tag('New on JalLink')),
          ]),
        ),
        Row(children: [
          Expanded(child: Btn('Call', kind: BtnKind.ghost, icon: Icons.call_rounded, height: 50, onTap: () => callPhone(offer.s('phone')))),
          const SizedBox(width: 10),
          Expanded(child: Btn('WhatsApp', kind: BtnKind.ghost, icon: Icons.chat_outlined, height: 50, onTap: () => whatsApp(offer.s('phone')))),
        ]),
        if (!accepting) const Note('This partner is not taking new customers right now. Call them, or choose another partner.', tone: Tone.marigold),
        const Note('Every jar is a sealed 20 litre jar. You pay in the app; no cash at the door.', tone: Tone.leaf),
        const Note('You pay when you send the request, but the money is only held. It’s taken when the partner accepts, and released if they don’t answer within an hour.'),
      ],
      bottom: Btn('Choose a plan', onTap: accepting ? () async => push(context, ChoosePlan(offer: offer)) : null),
    );
  }
}

// ============================================================ choose plan

class ChoosePlan extends StatefulWidget {
  const ChoosePlan({super.key, required this.offer, this.renew = false, this.current});
  final Json offer; // partnerId, name, price, slots
  final bool renew;
  final Json? current; // running plan, when renewing
  @override
  State<ChoosePlan> createState() => _ChoosePlanState();
}

class _ChoosePlanState extends State<ChoosePlan> {
  late final cfg = session.me?.m('config') ?? {};
  late final lengths = (cfg['planLengths'] is List ? (cfg['planLengths'] as List).map((e) => (e as num).toInt()).toList() : const [14, 28]);
  late int bottles = widget.current?.i('bottles') ?? lengths.last;
  late String schedule = widget.current?.s('schedule', 'daily') ?? 'daily';
  late Set<int> days = {...?widget.current?.strings('weekdays').map(int.parse)};
  late int perDelivery = widget.current?.i('perDelivery', 1) ?? 1;
  late String start = addDaysYmd(todayIst(), 1);
  late String? slot = widget.current?.m('slot')?.s('code') ?? (widget.offer.l('slots').isNotEmpty ? widget.offer.l('slots').first.s('code') : null);

  int _deliveries() => (bottles / perDelivery).ceil();
  // Same formula as the server: days the schedule needs + spare days, rounded up to 5.
  int _validDays() {
    final n = _deliveries();
    final need = switch (schedule) {
      'alternate' => 2 * n - 1,
      'weekdays' => (n / (days.isEmpty ? 1 : days.length)).ceil() * 7,
      _ => n,
    };
    final extra = cfg.i('extraValidDays', 30);
    return ((need + extra) / 5).ceil() * 5;
  }

  Future<void> _next() async {
    if (schedule == 'weekdays' && days.isEmpty) return toast('Pick at least one day.');
    if (slot == null) return toast('Choose a delivery time.');
    final body = {
      'partnerId': widget.offer.s('partnerId', widget.offer.s('id')),
      'bottles': bottles,
      'schedule': schedule,
      'weekdays': (days.toList()..sort()),
      'perDelivery': perDelivery,
      'slot': slot,
      'startDate': start,
    };
    final q = await run(() => api.post('/plans/quote', body));
    if (q == null || !mounted) return;
    push(context, Bill(order: body, quote: q, renew: widget.renew));
  }

  @override
  Widget build(BuildContext context) {
    final price = widget.offer.i('price');
    return Screen(
      title: widget.renew ? 'Renew your plan' : 'Choose your plan',
      sub: '${widget.offer.s('name')} · ${rupee(price)} a bottle',
      children: [
        const Label('Bottles in the plan'),
        Row(children: [
          for (final n in lengths) ...[
            if (n != lengths.first) const SizedBox(width: 10),
            Expanded(
              child: Box(
                onTap: () => setState(() => bottles = n),
                color: bottles == n ? C.ink : C.surface,
                radius: 22,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Tr('$n bottles', style: Tx.d(22, color: bottles == n ? Colors.white : C.ink)),
                  Tr(rupee(n * price), style: TextStyle(fontSize: 14.5, color: bottles == n ? C.inkSoft : C.muted)),
                ]),
              ),
            ),
          ],
        ]),
        const Label('When'),
        Seg<String>(options: const [('daily', 'Every day'), ('alternate', 'Alternate days'), ('weekdays', 'Chosen days')], value: schedule, onChanged: (v) => setState(() => schedule = v)),
        if (schedule == 'weekdays')
          Pills<int>(
            options: [for (var i = 1; i <= 7; i++) (i, weekdayShort[i - 1])],
            selected: days,
            onTap: (d) => setState(() => days.contains(d) ? days.remove(d) : days.add(d)),
          ),
        if (schedule == 'weekdays' && days.isNotEmpty)
          P('${days.length} ${days.length == 1 ? 'day' : 'days'} a week: $bottles bottles last about ${((bottles / perDelivery) / days.length).ceil()} weeks.'),
        Row(children: [
          const Expanded(child: Tr('Bottles each time', style: Tx.strong)),
          Counter(value: perDelivery, min: 1, max: 5, onChanged: (v) => setState(() => perDelivery = v)),
        ]),
        const Label('Delivery time'),
        Pills<String>(options: [for (final s in widget.offer.l('slots')) (s.s('code'), s.s('label'))], selected: {if (slot != null) slot!}, onTap: (v) => setState(() => slot = v)),
        if (!widget.renew) ...[
          const Label('Start'),
          SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (var i = 1; i <= 14; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Tr(i == 1 ? 'Tomorrow, ${dayMonth(addDaysYmd(todayIst(), 1))}' : dayShort(addDaysYmd(todayIst(), i))),
                    selected: start == addDaysYmd(todayIst(), i),
                    onSelected: (_) => setState(() => start = addDaysYmd(todayIst(), i)),
                  ),
                ),
            ]),
          ),
        ],
        Note(widget.renew
            ? 'Starts the day after your current plan ends. Valid for ${_validDays()} days from then. Skipped days stay in your plan.'
            : '$bottles bottles ${scheduleText(schedule, days.map((d) => '$d').toList()).toLowerCase()}: valid for ${_validDays()} days (till ${dayMonth(addDaysYmd(start, _validDays() - 1))}). Skipped days stay in your plan; bottles left after that are lost.'),
      ],
      bottom: Btn('See the bill', onTap: _next),
    );
  }
}

// ============================================================ bill and how you buy

class Bill extends StatefulWidget {
  const Bill({super.key, required this.order, required this.quote, this.renew = false, this.changePlan});
  final Json order, quote;
  final bool renew;
  final VoidCallback? changePlan;
  @override
  State<Bill> createState() => _BillState();
}

class _BillState extends State<Bill> {
  late final bool locked = widget.quote.b('modeLocked');
  late String? mode = widget.quote.sOrNull('mode');
  bool understood = false;
  Json get cfg => session.me?.m('config') ?? {};

  Json? _bill(String m) => widget.quote.m('bills')?.m(m);

  Future<void> _pay() async {
    if (mode == null) return toast('Choose how you want to buy.');
    if (!locked && !understood) return toast('Tick the box to confirm you understand this can’t be changed later.');
    final r = await run(() => api.post('/plans', {...widget.order, 'mode': mode, if (widget.renew) 'renew': true}));
    if (r == null || !mounted) return;
    final ok = await payNow(context, r.m('payment')!);
    if (!ok || !mounted) return;
    await session.refresh();
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    toast(widget.renew ? 'Renewed. Your next plan starts when this one ends.' : 'Request sent. The partner has an hour to accept.');
  }

  Widget _modeCard(String m, String title, String lines) {
    final b = _bill(m)!;
    final sel = mode == m;
    return Semantics(
      selected: sel,
      button: true,
      child: Box(
        onTap: () => setState(() => mode = m),
        border: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(sel ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: sel ? C.teal : C.muted),
            const SizedBox(width: 10),
            Expanded(child: Tr(title, style: const TextStyle(fontSize: 18.5, fontWeight: FontWeight.w700))),
            Tr(rupee(b.i('amount')), style: Tx.d(23)),
          ]),
          Padding(padding: const EdgeInsets.only(left: 34, top: 4), child: Tr(lines, style: Tx.bodyMuted)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.quote;
    final pct = cfg.i('benefitsPct', 15), lvl = cfg.i('levelPct', 5);
    final b = mode == null ? null : _bill(mode!);
    return Screen(
      title: widget.renew ? 'Renew your plan' : (locked ? 'Your bill' : 'How do you want to buy?'),
      sub: '${q.i('bottles')} bottles · ${rupee(q.i('price'))} a bottle · ${q.m('partner')?.s('name') ?? ''}',
      children: [
        if (!locked) ...[
          _modeCard('direct', 'Direct Delivery', 'Just water. The plan price and the JalLink fee.'),
          _modeCard('benefits', 'JalLink Benefits', 'Pay $pct% more and share it as ${cfg.i('levelsGive', 3)} levels with people you know. Get up to ${cfg.i('levelsReceive', 10)} levels back: each gives you $lvl% of that person’s plan as credit.'),
        ],
        if (b != null)
          Box(
            child: Column(children: [
              KV('${q.i('bottles')} bottles × ${rupee(q.i('price'))}', rupee(b.i('base'))),
              if (b.i('extra') > 0) KV('JalLink Benefits ($pct%)', rupee(b.i('extra'))),
              KV('JalLink fee', rupee(b.i('fee'))),
              if (b.i('creditUsed') > 0) KV('Your level credit', '−${rupee(b.i('creditUsed'))}', color: C.leafText),
              KV('To pay', rupee(b.i('amount')), big: true),
              const SizedBox(height: 6),
              if (widget.renew) KV('Starts', 'After your current plan') else KV('Starts', relDay(q.s('start'))),
              if (widget.renew) KV('Valid for', '${q.i('validDays')} days') else KV('Valid till', '${dayMonth(q.s('validTill'))} (${q.i('validDays')} days)'),
            ]),
          ),
        if (!locked && mode != null)
          CheckRow(
            value: understood,
            onChanged: (v) => setState(() => understood = v),
            child: Tr('I understand I choose ${mode == 'benefits' ? tr('JalLink Benefits') : tr('Direct Delivery')} once. It can’t be changed later.', style: Tx.body),
          ),
        if (locked && mode != null) P('Your choice stays ${mode == 'benefits' ? tr('JalLink Benefits') : tr('Direct Delivery')}.'),
        if (widget.changePlan != null) LinkBtn('Change plan', icon: Icons.tune_rounded, onTap: widget.changePlan),
        const Note('No refunds. You can pause, skip days or stop after this plan instead.', tone: Tone.marigold),
      ],
      bottom: Btn(b == null ? 'Choose an option' : 'Pay ${rupee(b.i('amount'))}', onTap: mode == null ? null : _pay),
    );
  }
}
