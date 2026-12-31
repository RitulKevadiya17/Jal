import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../../core/format.dart';
import '../../core/links.dart';
import '../../core/map.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/session.dart';
import 'account.dart' show Team;
import 'records.dart' show NoticesPage, DocumentsPage;
import '../../core/i18n.dart';

class TodayTab extends StatefulWidget {
  const TodayTab({super.key});
  @override
  State<TodayTab> createState() => TodayTabState();
}

class TodayTabState extends State<TodayTab> {
  Json? data;
  String? error;
  String filter = 'next';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final d = await api.get('/partner/today');
      // While the app is open, the server knows roughly where the partner is (live orders nearby).
      quietLocation().then((p) { if (p != null) api.post('/partner/location', {'lat': p.latitude, 'lng': p.longitude}).ignore(); });
      if (!mounted) return;
      setState(() {
        data = d;
        error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => error = e.message);
      if (data != null) toast(e.message);
    }
  }

  Future<void> _duty(bool on) async {
    final r = await run(() => api.post('/partner/duty', {'on': on}));
    if (r != null) {
      HapticFeedback.mediumImpact();
      await load();
      session.refresh().ignore();
    }
  }

  // Today / Tomorrow ON-OFF. Tomorrow can be changed 12 noon to midnight; OFF in advance has no penalty
  // and customers go to a nearby partner for that day.
  Future<void> _day(String day, bool on) async {
    final title = on ? (day == 'today' ? 'Turn today ON?' : 'Turn tomorrow ON?') : (day == 'today' ? 'Turn today OFF?' : 'Turn tomorrow OFF?');
    final text = on
        ? 'Your customers come back to you.'
        : day == 'today'
            ? 'Same-day leave: today’s stops go to a nearby partner and JalLink is told. Please use Tomorrow OFF when you can.'
            : 'Advance leave, no penalty. Tomorrow’s stops go to a nearby partner and come back to you the day after.';
    if (!await confirm(context, title: title, text: text, ok: on ? 'Turn ON' : 'Turn OFF', danger: !on)) return;
    final r = await run(() => api.put('/partner/days', {'day': day, 'on': on}));
    if (r == null) return;
    toast(on ? 'You are ON.' : (r.i('notCovered') > 0 ? '${r.i('notCovered')} stops could not be covered. JalLink will call you.' : 'You are OFF. ${r.i('moved')} stops went to nearby partners.'));
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    if (d == null) {
      return Scaffold(body: SafeArea(child: error == null ? const Center(child: CircularProgressIndicator()) : ErrorView(message: error!, onRetry: load)));
    }
    final pme = session.pme ?? {};
    final owner = d.s('role') == 'owner';
    final stops = d.l('stops');
    final sum = d.m('summary') ?? {};
    final tiles = d.m('tiles');
    final days = d.m('days') ?? {};
    final onDuty = d.b('onDuty');
    final shown = switch (filter) {
      'done' => stops.where((s) => s.s('status') == 'delivered').toList(),
      _ when filter.startsWith('m:') => stops.where((s) => s.s('memberId') == filter.substring(2) && s.s('status') != 'delivered').toList(),
      _ => stops.where((s) => s.s('status') != 'delivered').toList(),
    };
    final total = sum.i('bottles'), done = sum.i('delivered');
    // One chip per person who has stops today ("Vijay's 9"), so the owner can follow each route.
    final people = <String, (String, int)>{};
    for (final x in stops.where((x) => x.s('status') != 'delivered')) {
      final id = x.s('memberId'), cur = people[id];
      people[id] = (firstName(x.s('member')), (cur?.$2 ?? 0) + 1);
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: C.navy,
        body: RefreshIndicator(
          onRefresh: load,
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Tr('${pme.m('partner')?.s('name') ?? ''}${pme.m('member')?.iOrNull('route') != null ? tr(' · Route ${pme.m('member')!.i('route')}') : ''}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.inkSoft, fontSize: 14)),
                      ),
                      const Tr('On duty', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 6),
                      Switch(
                        value: onDuty,
                        onChanged: _duty,
                        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.marigold : C.inkLine),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Tr('$done', style: Tx.d(60, color: Colors.white).copyWith(height: 0.9)),
                      const SizedBox(width: 10),
                      Padding(padding: const EdgeInsets.only(bottom: 6), child: Tr('of ${plural(total, 'bottle')} delivered', style: const TextStyle(color: Colors.white, fontSize: 16))),
                    ]),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(value: total == 0 ? 0 : done / total, minHeight: 8, color: C.waterLight, backgroundColor: C.inkLine),
                    ),
                    if (tiles != null) ...[
                      const SizedBox(height: 14),
                      Row(children: [
                        Expanded(child: _Tile(rupee(tiles.i('estimated')), 'Estimated')),
                        const SizedBox(width: 8),
                        Expanded(child: _Tile(rupee(tiles.i('credited')), 'Credited')),
                        const SizedBox(width: 8),
                        Expanded(child: _Tile(rupee(tiles.i('pending')), 'Pending')),
                      ]),
                    ],
                    if (owner) ...[
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(child: _DaySwitch('Today', days.s('today') == 'on', days.s('todayHow') == 'suspended', (v) => _day('today', v))),
                        const SizedBox(width: 8),
                        Expanded(child: _DaySwitch('Tomorrow', days.s('tomorrow') == 'on', days.s('tomorrowHow') == 'suspended', (v) => _day('tomorrow', v))),
                      ]),
                    ],
                  ]),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Container(
                decoration: const BoxDecoration(color: C.surface, borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (d.s('status') == 'pending') Padding(padding: const EdgeInsets.only(bottom: 12), child: _Approval(waiting: d.iOrNull('waitingNearby'), owner: owner)),
                  if (!owner && !onDuty && stops.isEmpty) Padding(padding: const EdgeInsets.only(bottom: 12), child: _MemberHello(pme: pme)),
                  if (d.s('status') == 'suspended')
                    const Padding(padding: EdgeInsets.only(bottom: 12), child: Note('Your business is paused by JalLink. Customers can’t find you. Call JalLink to talk about it.', tone: Tone.red)),
                  if (owner && d.i('requests') > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Box(
                        color: C.marigoldTint,
                        border: false,
                        onTap: () async {
                          await push(context, const Requests());
                          load();
                        },
                        child: Row(children: [
                          const Icon(Icons.notifications_active_outlined, color: C.marigoldDeep),
                          const SizedBox(width: 12),
                          Expanded(child: Tr(d.i('requests') == 1 ? '1 new request. Answer within an hour.' : '${d.i('requests')} new requests. Answer within an hour.', style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF4A2C00)))),
                          const Icon(Icons.chevron_right_rounded, color: C.marigoldDeep),
                        ]),
                      ),
                    ),
                  if (owner && d.i('notices') > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Note('${plural(d.i('notices'), 'notice')} from JalLink. Explain within 24 hours.', tone: Tone.red, action: LinkBtn('Open notices', color: C.redText, onTap: () async {
                        await push(context, const NoticesPage());
                        load();
                      })),
                    ),
                  if (!onDuty && stops.any((s) => s.s('status') == 'scheduled'))
                    const Padding(padding: EdgeInsets.only(bottom: 12), child: Note('Turn on duty to mark deliveries.')),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      _FilterChip('Upcoming ${stops.where((s) => s.s('status') != 'delivered').length}', filter == 'next', () => setState(() => filter = 'next')),
                      if (owner)
                        Badge(
                          isLabelVisible: d.i('requests') > 0,
                          label: Text('${d.i('requests')}'),
                          backgroundColor: C.orange,
                          child: _FilterChip('Requests', false, () async {
                            await push(context, const Requests());
                            load();
                          }),
                        ),
                      _FilterChip('Completed ${stops.where((s) => s.s('status') == 'delivered').length}', filter == 'done', () => setState(() => filter = 'done')),
                      IconButton(tooltip: tr('Refresh'), icon: const Icon(Icons.refresh_rounded, color: C.navy), onPressed: load),
                      if (owner && people.length > 1)
                        for (final e in people.entries) _FilterChip('${e.value.$1} ${e.value.$2}', filter == 'm:${e.key}', () => setState(() => filter = 'm:${e.key}')),
                    ]),
                  ),
                  const SizedBox(height: 8),
                ]),
              ),
            ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Container(
                color: C.surface,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Column(children: [
                  if (shown.isEmpty)
                    Empty(
                      text: stops.isEmpty
                          ? (d.s('status') == 'approved' ? 'No deliveries today. New customers show up here once you accept them.' : 'Deliveries show up here once JalLink approves you and customers choose you.')
                          : (filter == 'done' ? 'Nothing delivered yet.' : 'All done for today. Well done!'),
                      icon: filter == 'next' && stops.isNotEmpty ? Icons.check_circle_outline_rounded : Icons.local_shipping_outlined,
                    ),
                  for (var i = 0; i < shown.length; i++) _StopRow(n: i + 1, s: shown[i], owner: owner, onChanged: load, onDuty: onDuty),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.v, this.k);
  final String v, k;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(color: C.navyMid, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Tr(v, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
          Tr(k, style: const TextStyle(color: C.inkSoft, fontSize: 12.5)),
        ]),
      );
}

class _DaySwitch extends StatelessWidget {
  const _DaySwitch(this.label, this.on, this.locked, this.onChanged);
  final String label;
  final bool on, locked;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.only(left: 12, right: 4),
        decoration: BoxDecoration(color: C.navyMid, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Tr(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            Tr(locked ? 'Suspended' : (on ? 'ON' : 'OFF'), style: TextStyle(color: on ? C.waterLight : C.marigold, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ])),
          Switch(value: on, onChanged: locked ? null : onChanged, trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.green : C.inkLine)),
        ]),
      );
}

class _FilterChip extends StatelessWidget {
  const _FilterChip(this.text, this.on, this.onTap);
  final String text;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(label: Tr(text), selected: on, onSelected: (_) => onTap(), showCheckmark: false, selectedColor: C.ink, labelStyle: TextStyle(color: on ? Colors.white : C.ink, fontWeight: FontWeight.w600)),
      );
}

class _StopRow extends StatelessWidget {
  const _StopRow({required this.n, required this.s, required this.owner, required this.onChanged, required this.onDuty});
  final int n;
  final Json s;
  final bool owner, onDuty;
  final Future<void> Function() onChanged;
  @override
  Widget build(BuildContext context) {
    final done = s.s('status') == 'delivered';
    final dispute = s.m('dispute');
    final open = dispute != null && dispute.s('status') == 'open';
    final floor = s.i('floor');
    return InkWell(
      onTap: () => stopSheet(context, s, onChanged, onDuty),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: done ? C.leaf : (open ? C.red : C.tealTint), shape: BoxShape.circle),
            child: done ? const Icon(Icons.check_rounded, size: 17, color: Colors.white) : Tr('$n', style: TextStyle(fontWeight: FontWeight.w700, color: open ? Colors.white : C.tealDeep)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Tr(s.s('customer', 'Customer'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: done ? C.muted : C.ink)),
              Tr('${s.s('address')}${floor > 1 ? tr(' · floor $floor${s.b('lift') ? '' : tr(', no lift')}') : ''}', style: Tx.small),
              Wrap(spacing: 6, runSpacing: 4, children: [
                Tr(s.s('slot'), style: const TextStyle(fontSize: 12.5, color: C.muted)),
                if (s.b('changed')) const Tr('changed today', style: TextStyle(fontSize: 12.5, color: C.marigoldDeep, fontWeight: FontWeight.w600)),
                if (s.b('bulk')) const Tr('bulk order', style: TextStyle(fontSize: 12.5, color: C.tealDeep, fontWeight: FontWeight.w600)),
                if (s.b('extra')) const Tr('extra from JalLink', style: TextStyle(fontSize: 12.5, color: C.tealDeep, fontWeight: FontWeight.w600)),
                if (owner && s.sOrNull('member') != null) Tr('· ${s.s('member')}', style: const TextStyle(fontSize: 12.5, color: C.muted)),
              ]),
              if (open) Padding(padding: const EdgeInsets.only(top: 4), child: Tr(dispute.sOrNull('partner_reply') == null ? 'Customer says not received. Tap to reply.' : 'Customer says not received.', style: const TextStyle(fontSize: 13, color: C.redText, fontWeight: FontWeight.w600))),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Tr('${s.i('bottles')}', style: Tx.d(24, color: done ? C.muted : C.ink)),
            if (!done && !open && s.s('status') == 'scheduled')
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (s.dOrNull('lat') != null) ...[RoundBtn(Icons.navigation_rounded, label: 'Navigate', size: 36, onTap: () => openMaps(s.dOrNull('lat')!, s.dOrNull('lng')!)), const SizedBox(width: 6)],
                  if (onDuty) Btn('Confirm', height: 36, expand: false, icon: Icons.check_rounded, onTap: () => markDelivered(context, s, onChanged)),
                ]),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// Confirms one stop at the customer's door: the phone's location must be within 100 m of the
/// customer's pin (the server checks). Bulk and live orders also need the customer's 4-digit code.
Future<bool> markDelivered(BuildContext context, Json s, Future<void> Function() onChanged) async {
  final at = await currentLocation();
  if (at == null) {
    toast('Turn on location to confirm at the customer’s door.');
    return false;
  }
  String? code;
  if (s.b('needsCode') && context.mounted) {
    code = await _askCode(context);
    if (code == null) return false;
  }
  final r = await run(() => api.post('/partner/deliveries/${s.s('id')}/delivered', {'lat': at.latitude, 'lng': at.longitude, if (code != null) 'code': code}));
  if (r == null) return false;
  HapticFeedback.heavyImpact();
  toast(r.b('redelivered') ? 'Marked delivered again. The customer got a message.' : 'Delivered. The customer got a message.');
  await onChanged();
  return true;
}

Future<String?> _askCode(BuildContext context) {
  final c = TextEditingController();
  return sheet<String>(
    context,
    (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Tr('Customer’s code', style: Tx.d(24)),
        const Tr('Ask the customer for the 4-digit code in their JalLink app.', style: Tx.small),
        const SizedBox(height: 12),
        Field(label: 'Code', controller: c, keyboard: TextInputType.number, maxLength: 4, autofocus: true),
        Btn('Confirm delivery', onTap: () async {
          if (c.text.trim().length != 4) return toast('Enter the 4 digits.');
          Navigator.pop(ctx, c.text.trim());
        }),
      ]),
    ),
  );
}

class _Approval extends StatelessWidget {
  const _Approval({required this.waiting, required this.owner});
  final int? waiting;
  final bool owner;
  @override
  Widget build(BuildContext context) => Box(
        color: C.marigoldTint,
        border: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Tr('Almost there', style: Tx.d(22)),
          const SizedBox(height: 4),
          const Tr('JalLink is checking your business, usually within 1 working day; we may call you. We send an SMS when customers can see you.', style: TextStyle(fontSize: 14.5, color: Color(0xFF4A2C00), height: 1.45)),
          if (owner) ...[
            const SizedBox(height: 10),
            const Tr('While you wait', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF4A2C00))),
            if (waiting != null && waiting! > 0) Tr(waiting == 1 ? '1 person is waiting near your areas.' : '$waiting people are waiting near your areas.', style: const TextStyle(color: Color(0xFF4A2C00))),
            const SizedBox(height: 8),
            Btn('Upload your 7 documents', kind: BtnKind.light, height: 44, icon: Icons.folder_shared_outlined, onTap: () async => push(context, const DocumentsPage())),
            const SizedBox(height: 8),
            Btn('Add your delivery team', kind: BtnKind.light, height: 44, icon: Icons.person_add_alt_rounded, onTap: () async => push(context, const Team())),
          ],
        ]),
      );
}

class _MemberHello extends StatelessWidget {
  const _MemberHello({required this.pme});
  final Json pme;
  @override
  Widget build(BuildContext context) => Box(
        color: C.tealTint,
        border: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Tr('Hi ${firstName(pme.m('user')?.s('name'))}', style: Tx.d(24)),
          const SizedBox(height: 4),
          Tr('${pme.m('partner')?.s('name') ?? tr('The owner')} added you to the team. Turn on duty to see today’s stops. Your deliveries are paid to the owner, who pays you. Your emergency contact is the owner; change it in Account.', style: const TextStyle(fontSize: 14.5, color: C.tealDeep, height: 1.45)),
        ]),
      );
}

Future<void> stopSheet(BuildContext context, Json s, Future<void> Function() onChanged, bool onDuty) async {
  final dispute = s.m('dispute');
  final open = dispute != null && dispute.s('status') == 'open';
  final status = s.s('status');
  final lat = s.dOrNull('lat'), lng = s.dOrNull('lng');
  Future<void> mark(BuildContext ctx) async {
    if (await markDelivered(ctx, s, onChanged) && ctx.mounted) Navigator.pop(ctx);
  }

  await sheet<void>(context, (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Tr(s.s('customer', 'Customer'), style: Tx.d(26)),
        Tr(s.s('address'), style: Tx.bodyMuted),
        if (s.sOrNull('landmark') != null) Tr(s.s('landmark'), style: Tx.small),
        if (s.sOrNull('note') != null) ...[const SizedBox(height: 8), Note('${tr('Customer’s note')}: ${s.s('note')}')],
        const SizedBox(height: 12),
        if (lat != null && lng != null) ...[
          Stack(children: [
            StaticMap(point: LatLng(lat, lng), height: 140),
            Positioned(right: 10, bottom: 10, child: Btn('Directions', kind: BtnKind.light, icon: Icons.directions_rounded, height: 40, expand: false, onTap: () => openMaps(lat, lng))),
          ]),
          const SizedBox(height: 12),
        ],
        Box(
          color: C.paper,
          border: false,
          child: Column(children: [
            KV('Bottles', '${s.i('bottles')}${s.b('changed') ? tr(' (usually ${s.i('usual')})') : ''}'),
            KV('Time', s.s('slot')),
            KV('Floor', s.i('floor') == 0 ? 'Ground' : '${s.i('floor')}${s.b('lift') ? tr(', lift') : tr(', no lift')}'),
            if (s.iOrNull('planLeft') != null) KV('Left in their plan', '${s.i('planLeft')}'),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Btn('Call', kind: BtnKind.ghost, icon: Icons.call_rounded, height: 48, onTap: () => callPhone(s.s('phone')))),
          const SizedBox(width: 10),
          Expanded(child: Btn('WhatsApp', kind: BtnKind.ghost, icon: Icons.chat_outlined, height: 48, onTap: () => whatsApp(s.s('phone')))),
        ]),
        const SizedBox(height: 12),
        if (open) ...[
          const Note('The customer says it didn’t come. Bring it today and mark it again, or tell JalLink you did deliver. Not brought by 9 PM: the bottle goes back to their plan.', tone: Tone.red),
          const SizedBox(height: 10),
          if (dispute.sOrNull('partner_reply') == null)
            Row(children: [
              Expanded(
                child: Btn('I did deliver', kind: BtnKind.ghost, height: 48, onTap: () async {
                  if (await run(() => api.post('/partner/disputes/${dispute.s('id')}/reply', {'reply': 'did_deliver'}), done: 'Sent. JalLink will check and decide.') != null) {
                    if (ctx.mounted) Navigator.pop(ctx);
                    await onChanged();
                  }
                }),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Btn('Will bring it today', height: 48, onTap: () async {
                  if (await run(() => api.post('/partner/disputes/${dispute.s('id')}/reply', {'reply': 'will_deliver'}), done: 'The customer has been told.') != null) {
                    if (ctx.mounted) Navigator.pop(ctx);
                    await onChanged();
                  }
                }),
              ),
            ]),
          if (dispute.sOrNull('partner_reply') != 'did_deliver') ...[
            const SizedBox(height: 10),
            Btn('Delivered again', icon: Icons.check_rounded, onTap: onDuty ? () => mark(ctx) : null),
          ],
        ] else if (status == 'scheduled')
          Btn(onDuty ? 'Delivered' : 'Turn on duty to mark', icon: Icons.check_rounded, onTap: onDuty ? () => mark(ctx) : null)
        else if (status == 'delivered')
          Note('Delivered ${s.time('deliveredAt') == null ? '' : tr('at ${clock(s.time('deliveredAt')!)}')}.', tone: Tone.leaf),
      ]));
}

// ============================================================ new requests

class Requests extends StatefulWidget {
  const Requests({super.key});
  @override
  State<Requests> createState() => _RequestsState();
}

class _RequestsState extends State<Requests> {
  Timer? _tick;
  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Loader(
        title: 'New requests',
        load: () async {
          final d = await api.get('/partner/requests');
          final l = await api.get('/partner/live').catchError((_) => <String, dynamic>{});
          return {...d, 'live': l['items'] ?? const []};
        },
        builder: (context, d, reload) {
          final all = [...d.l('plans'), ...d.l('bulk')];
          final team = d.l('team');
          final live = d.l('live');
          return Screen(
            title: 'New requests',
            sub: 'Accept within the time shown, or they go to no one.',
            onRefresh: reload,
            children: [
              for (final o in live) _LiveCard(o: o, onDone: reload),
              if (all.isEmpty && live.isEmpty) const Empty(text: 'No requests waiting.', icon: Icons.inbox_outlined),
              for (final r in all) _RequestCard(r: r, team: team, onDone: reload),
            ],
          );
        },
      );
}

class _RequestCard extends StatefulWidget {
  const _RequestCard({required this.r, required this.team, required this.onDone});
  final Json r;
  final List<Json> team;
  final Future<void> Function() onDone;
  @override
  State<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<_RequestCard> {
  late String? member = widget.team.firstOrNull?.s('id'); // the owner comes first

  @override
  Widget build(BuildContext context) {
    final r = widget.r, team = widget.team, onDone = widget.onDone;
    final until = r.time('expiresAt');
    final mins = until?.difference(nowIst()).inMinutes;
    final plan = r.s('type') == 'plan';
    return Box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Tr(r.s('customer', 'Customer'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
          if (mins != null) Tag(mins <= 0 ? 'Ending' : (mins < 60 ? '$mins min left' : 'Until ${clock(until!)}'), tone: mins < 15 ? Tone.red : Tone.marigold),
        ]),
        Tr('${r.s('address')}${r.i('floor') > 1 ? tr(' · floor ${r.i('floor')}${r.b('lift') ? '' : tr(', no lift')}') : ''}', style: Tx.small),
        const SizedBox(height: 8),
        if (plan) ...[
          KV('Plan', '${r.i('bottles')} bottles · ${scheduleText(r.s('schedule'), r.strings('weekdays'))}'),
          KV('Each time', '${plural(r.i('perDelivery'), 'bottle')} · ${r.s('slot')}'),
          KV('Starts', relDay(r.s('start'))),
        ] else ...[
          KV('Bulk order', '${r.i('bottles')} bottles'),
          KV('Day', '${relDay(r.s('date'))} · ${r.s('slot')}'),
        ],
        KV('You get', '${rupee(r.i('total'))} (${rupee(r.i('price'))} a bottle)', color: C.leafText),
        if (plan && team.length > 1) ...[
          const SizedBox(height: 8),
          const Tr('Who delivers', style: Tx.label),
          const SizedBox(height: 6),
          Pills<String>(options: [for (final m in team) (m.s('id'), firstName(m.s('name')))], selected: {if (member != null) member!}, onTap: (v) => setState(() => member = v)),
        ],
        const SizedBox(height: 10),
        Row(children: [
          RoundBtn(Icons.call_rounded, label: 'Call', onTap: () => callPhone(r.s('phone'))),
          const SizedBox(width: 10),
          Expanded(
            child: Btn('Decline', kind: BtnKind.ghost, height: 48, onTap: () async {
              if (!await confirm(context, title: 'Decline this request?', text: 'The customer isn’t charged (any held money goes back to them) and can choose another partner.', ok: 'Decline', danger: true)) return;
              if (await run(() => api.post('/partner/requests/${r.s('type')}/${r.s('id')}/decline'), done: 'Declined.') != null) await onDone();
            }),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Btn('Accept', height: 48, onTap: () async {
              final who = plan && team.length > 1 ? member : null;
              if (await run(() => api.post('/partner/requests/${r.s('type')}/${r.s('id')}/accept', {if (who != null) 'memberId': who}), done: 'Accepted. The customer has been told.') != null) await onDone();
            }),
          ),
        ]),
      ]),
    );
  }
}

/// A live order: bottles now. The first partner to accept gets it.
class _LiveCard extends StatelessWidget {
  const _LiveCard({required this.o, required this.onDone});
  final Json o;
  final Future<void> Function() onDone;
  @override
  Widget build(BuildContext context) => Box(
        color: C.marigoldTint,
        border: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.bolt_rounded, color: C.orange),
            const SizedBox(width: 6),
            Expanded(child: Tr('Live order · ${plural(o.i('bottles'), 'bottle')} now', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
            Tag(o.b('own') ? 'Your customer' : 'Nearby', tone: o.b('own') ? Tone.leaf : Tone.marigold),
          ]),
          Tr(o.s('area'), style: Tx.small),
          KV('You get', rupee(o.i('earn')), color: C.leafText),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Btn('Not now', kind: BtnKind.ghost, height: 46, onTap: () async {
              if (await run(() => api.post('/partner/live/${o.s('id')}/decline')) != null) await onDone();
            })),
            const SizedBox(width: 10),
            Expanded(child: Btn('Accept', height: 46, onTap: () async {
              if (await run(() => api.post('/partner/live/${o.s('id')}/accept'), done: 'Yours. It is on today’s list; ask for the code at the door.') != null) await onDone();
            })),
          ]),
        ]),
      );
}
