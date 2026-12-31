import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/links.dart';
import '../../core/map.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/payments.dart';
import '../../data/session.dart';
import 'home.dart' show BulkOrder;

/// Live order: bottles now. Your own partner gets 10 minutes; then partners within 3 km see it and
/// the first to accept brings it. Free bottles can be used. You pay only if someone accepts.
class LiveOrder extends StatefulWidget {
  const LiveOrder({super.key});
  @override
  State<LiveOrder> createState() => _LiveOrderState();
}

class _LiveOrderState extends State<LiveOrder> {
  int bottles = 2;
  String where = 'saved';
  bool useFree = true;
  LatLng? here;
  Json? q;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _quote();
  }

  Json get _body => {'bottles': bottles, 'where': where, 'useFree': useFree, if (where == 'live' && here != null) 'lat': here!.latitude, if (where == 'live' && here != null) 'lng': here!.longitude};

  Future<void> _quote() async {
    setState(() => _loading = true);
    final r = await run(() => api.post('/bulk/live', {..._body, 'quote': true}));
    if (mounted) setState(() { q = r; _loading = false; });
  }

  Future<void> _order() async {
    final r = await run(() => api.post('/bulk/live', _body));
    if (r == null || !mounted) return;
    if (!await payNow(context, r.m('payment')!) || !mounted) return;
    await session.refresh();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => LiveTrack(id: r.s('bulkId'))));
  }

  @override
  Widget build(BuildContext context) {
    final b = q?.m('bill');
    final free = q?.i('freeAvailable') ?? 0;
    final own = q?.sOrNull('ownPartner');
    return Screen(
      title: 'Order now',
      sub: 'Bottles today, as soon as a partner can bring them.',
      children: [
        Row(children: [const Expanded(child: Tr('Bottles', style: Tx.strong)), Counter(value: bottles, min: 1, max: 50, big: true, onChanged: (v) => setState(() { bottles = v; _quote(); }))]),
        const Label('Deliver to'),
        Seg<String>(options: const [('saved', 'My address'), ('live', 'Where I am now')], value: where, onChanged: (v) async {
          if (v == 'live') {
            final p = await currentLocation();
            if (p == null) return;
            here = p;
          }
          setState(() => where = v);
          _quote();
        }),
        if (where == 'saved') Tr(addressLine(session.me?.m('address')), style: Tx.small) else const Tr('Your phone’s location right now.', style: Tx.small),
        if (free > 0) SwitchRow(title: 'Use my free bottles', sub: 'You have ${plural(free, 'free bottle')}, ${rupee(q?.i('freeValue', 2500) ?? 2500)} each', value: useFree, onChanged: (v) => setState(() { useFree = v; _quote(); })),
        if (b != null)
          Box(
            child: Column(children: [
              KV('$bottles × ${rupee(q!.i('price'))}', rupee(b.i('base'))),
              if (b.i('free') > 0) KV('Free bottles (${b.i('free')})', '−${rupee(b.i('freeValue'))}', color: C.leafText),
              if (b.i('fee') > 0) KV('Platform fee', rupee(b.i('fee'))),
              KV('To pay', rupee(b.i('amount')), big: true),
            ]),
          ),
        Note(own == null
            ? 'Partners within ${q?.i('radiusKm', 3) ?? 3} km see your order. The first to accept brings it. If no one takes it in 3 hours, ${livePayments ? tr('your money comes back in 5–7 working days.') : tr('no money is taken.')}'
            : '$own gets it first for ${q?.i('ownMinutes', 10) ?? 10} minutes. Then partners within ${q?.i('radiusKm', 3) ?? 3} km can take it. If no one takes it, ${livePayments ? tr('your money comes back in 5–7 working days.') : tr('no money is taken.')}'),
        LinkBtn('Need it on another day? Schedule a bulk order', onTap: () {
          final plan = session.me?.m('plan');
          if (plan == null) return toast('Bulk orders for a later day need a plan. Use Order now instead.');
          push(context, BulkOrder(plan: plan));
        }),
      ],
      bottom: Btn(b == null ? (_loading ? 'Checking…' : 'Order now') : 'Pay ${rupee(b.i('amount'))} and order', onTap: b == null ? null : _order),
    );
  }
}

/// Live tracking: who is coming, how far, ETA, and the 4-digit code to give the partner.
class LiveTrack extends StatefulWidget {
  const LiveTrack({super.key, required this.id});
  final String id;
  @override
  State<LiveTrack> createState() => _LiveTrackState();
}

class _LiveTrackState extends State<LiveTrack> {
  Json? d;
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 20), (_) => _load());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await api.get('/bulk/live/${widget.id}');
      if (mounted) setState(() => d = r);
      if (r.s('status') == 'delivered' || r.s('status') == 'cancelled' || r.s('status') == 'expired') _t?.cancel();
    } on ApiException catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final x = d;
    if (x == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final st = x.s('status');
    final p = x.m('partner');
    final plat = p?.dOrNull('lat'), plng = p?.dOrNull('lng');
    return Screen(
      title: switch (st) { 'accepted' => 'On the way', 'delivered' => 'Delivered', 'expired' => 'No partner was free', 'cancelled' => 'Cancelled', _ => 'Finding a partner' },
      sub: '${plural(x.i('bottles'), 'bottle')} · ${x.s('address')}',
      onRefresh: _load,
      children: [
        if (st == 'requested' || st == 'broadcast') ...[
          const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())),
          P(x.s('stage') == 'own' ? 'Your partner has a few minutes to accept. Then partners near you can take it.' : 'Partners near you can see your order now. The first to accept brings it.', center: true),
          Btn('Cancel order', kind: BtnKind.danger, height: 48, onTap: () async {
            if (!await confirm(context, title: 'Cancel this order?', text: livePayments ? 'Your money comes back to you in 5–7 working days.' : 'No money is taken.', ok: 'Cancel order', danger: true)) return;
            if (await run(() => api.post('/bulk/live/${widget.id}/cancel'), done: 'Cancelled.') != null) await _load();
          }),
        ],
        if (st == 'accepted' && p != null) ...[
          Box(
            child: Row(children: [
              Avatar(initials(p.s('name'))),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Tr(p.s('name'), style: Tx.strong),
                Tr(x.iOrNull('etaMin') != null ? 'About ${x.i('etaMin')} min away (${(x.i('distanceM') / 1000).toStringAsFixed(1)} km)' : 'Coming soon', style: Tx.small),
              ])),
              RoundBtn(Icons.call_rounded, label: 'Call', filled: true, onTap: () => callPhone(p.s('phone'))),
            ]),
          ),
          if (plat != null && plng != null) StaticMap(point: LatLng(plat, plng), height: 160),
          Box(
            color: C.navy,
            border: false,
            child: Column(children: [
              const Tr('Give this code to the partner', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 6),
              Text(x.s('code'), style: Tx.d(44, color: Colors.white).copyWith(letterSpacing: 10)),
            ]),
          ),
          const Note('The partner can confirm only with this code, at your door.'),
        ],
        if (st == 'delivered') const Note('Delivered. Thank you for using JalLink.', tone: Tone.leaf),
        if (st == 'expired') Note('No partner was free this time. ${tr(moneyBack())}', tone: Tone.marigold),
      ],
    );
  }
}

/// Small card on Home while a live order is open.
class LiveOrderCard extends StatelessWidget {
  const LiveOrderCard({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context) => Note('Your live order is open. Tap to track it.', tone: Tone.marigold, action: LinkBtn(tr('Track order'), color: C.marigoldDeep, onTap: () => push(context, LiveTrack(id: id))));
}
