import 'dart:async';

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
import 'c_home.dart';

/// All suppliers whose zone covers my pin.
class SuppliersScreen extends ConsumerWidget {
  const SuppliersScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(suppliersProvider);
    return AppPage(title: 'Suppliers near you', children: [
      if (!async.hasValue)
        Padding(
          padding: const EdgeInsets.only(top: 60),
          child: async.hasError ? Muted('${async.error}', align: TextAlign.center) : const Center(child: CircularProgressIndicator()),
        )
      else if (async.requireValue.l('partners').isEmpty)
        const Padding(padding: EdgeInsets.only(top: 40), child: Muted('No supplier delivers to your pin yet. Join the waiting list from Home.', align: TextAlign.center))
      else
        for (final p in async.requireValue.l('partners')) SupplierCard(p),
    ]);
  }
}

/// Supplier details + choose a plan + checkout. Every amount comes from the server quote.
class SupplierScreen extends ConsumerStatefulWidget {
  const SupplierScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<SupplierScreen> createState() => _SupplierScreenState();
}

class _SupplierScreenState extends ConsumerState<SupplierScreen> {
  String _kind = 'daily';
  int _jpd = 1;
  int _pack = 20;
  String? _slotId;
  final _coupon = TextEditingController();
  String _appliedCoupon = '';
  bool _useCredit = true;
  bool _autopay = true;
  late final _max = TextEditingController(text: '${(ref.read(meProvider).m('autopay')?.i('max', 200000) ?? 200000) ~/ 100}');
  Json? _quote;
  String? _quoteError;
  bool _quoting = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _requote());
  }

  @override
  void dispose() {
    _coupon.dispose();
    _max.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Json get _body => {
        'partnerId': widget.id,
        'kind': _kind,
        'jarsPerDelivery': _jpd,
        if (_kind == 'pack') 'packSize': _pack,
        if (_appliedCoupon.isNotEmpty) 'coupon': _appliedCoupon,
        'useCredit': _useCredit,
      };

  void _requote() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      setState(() => _quoting = true);
      try {
        final j = (await Api.instance.post('/checkout/quote', _body) as Map).cast<String, dynamic>();
        if (!mounted) return;
        setState(() {
          _quote = j;
          _quoteError = null;
        });
      } on ApiException catch (e) {
        if (!mounted) return;
        setState(() {
          _quoteError = e.message;
          if (e.code == 'coupon') _appliedCoupon = '';
        });
      } finally {
        if (mounted) setState(() => _quoting = false);
      }
    });
  }

  void _set(VoidCallback f) {
    setState(f);
    _requote();
  }

  Future<void> _pay(Json partner) async {
    final q = _quote;
    if (q == null) return;
    final ok = await confirmSheet(
      context,
      title: 'Pay ${rs(q.i('total'))}?',
      body: 'Test app: no real money moves. In the real app this opens UPI or card.\n\n'
          'The money is only held until ${partner.s('name')} accepts. If they do not accept, the hold is released.'
          '${_autopay ? '\n\nAutoPay: you approve up to ₹${_max.text} per charge. You get a notice 24 hours before every charge and can cancel any time.' : ''}',
      confirm: 'Pay ${rs(q.i('total'))}',
    );
    if (!ok || !mounted) return;
    final res = await ref.read(sessionProvider.notifier).act('POST', '/orders', {
      ..._body,
      'expectTotal': q.i('total'),
      if (_slotId != null) 'slotId': _slotId,
      'autopay': _autopay,
      if (_autopay) 'autopayMax': int.tryParse(_max.text.trim()) ?? 2000,
    });
    if (res == null || !mounted) {
      _requote();
      return;
    }
    ref.invalidate(deliveryCodeProvider);
    final live = ref.read(meProvider).m('connection')?.s('status') == 'requested';
    toast(context, live ? 'Request sent. ${partner.s('name')} will answer soon.' : 'Paid. Your next jars are booked.');
    context.go('/c/home');
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(supplierProvider(widget.id));
    final me = ref.watch(meProvider);
    if (!async.hasValue) {
      return AppPage(title: 'Supplier', children: [
        Padding(
          padding: const EdgeInsets.only(top: 60),
          child: async.hasError ? Muted('${async.error}', align: TextAlign.center) : const Center(child: CircularProgressIndicator()),
        ),
      ]);
    }
    final j = async.requireValue;
    final p = j.m('partner') ?? const {};
    final slots = p.l('slots');
    _slotId ??= slots.isEmpty ? null : slots.first.s('id');
    final packSizes = [for (final x in (j['packSizes'] as List? ?? const [10, 20, 50])) (x as num).toInt()];
    if (!packSizes.contains(_pack) && packSizes.isNotEmpty) _pack = packSizes[packSizes.length ~/ 2];
    final sameSupplier = me.m('subscription')?.s('partnerId') == widget.id;
    final credit = me.m('credit')?.i('available') ?? 0;
    final q = _quote;

    return AppPage(
      title: p.s('name'),
      subtitle: [if (p.sOrNull('zone') != null) p.s('zone'), if (p.dOrNull('km') != null) '${p.d('km')} km away'].join(' · '),
      bottom: !j.b('servesYou')
          ? const Muted('This supplier does not deliver to your pin.', align: TextAlign.center)
          : FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              onPressed: q == null || _quoting || _quoteError != null || (!p.b('acceptingNew') && !sameSupplier) ? null : () => _pay(p),
              child: Text(q == null ? 'Checking price…' : (_kind == 'monthly_bill' && q.i('total') == 0 ? 'Start monthly bill' : 'Pay ${rs(q.i('total'))}')),
            ),
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // ---------------- supplier facts
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Your price', style: TextStyle(color: c.muted, fontSize: 13)),
                      Text('${rs(p.i('price'))} a jar', style: sora(22, color: c.text)),
                      Muted(p.s('tier') == 'premium' ? 'Upper-floor price (no lift)' : 'Normal price', size: 12.5),
                    ]),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Muted('Normal ${rs(p.i('priceNormal'))}', size: 12.5),
                    Muted('Upper floor ${rs(p.i('pricePremium'))}', size: 12.5),
                    Muted(p.sOrNull('ratingText') ?? '★ ${p.d('rating').toStringAsFixed(1)} (${p.i('ratingCount')})', size: 12.5),
                  ]),
                ]),
                if (p.sOrNull('waterSource') != null) ...[const Gap(8), KV('Water source', p.s('waterSource'))],
                if (p.i('deposit') > 0) KV('Jar deposit', '${rs(p.i('deposit'))} a jar, refundable'),
                KV('With JalLink since', p.s('since')),
                if (p.l('offers').isNotEmpty) ...[
                  const Gap(8),
                  Wrap(spacing: 6, runSpacing: 6, children: [for (final o in p.l('offers')) Pill(o.s('title'), tone: Tone.ok, icon: Icons.local_offer_rounded)]),
                ],
              ]),
            ),
            if (!p.b('acceptingNew') && !sameSupplier) const InfoBox('This supplier is not taking new customers right now.', tone: Tone.danger),
            if (sameSupplier) const InfoBox('You already have a plan with this supplier. Buying now books your next plan; it starts when the current one ends.', tone: Tone.sky),

            // ---------------- plan kind
            const SectionTitle('Choose how you buy'),
            for (final (k, title, sub) in [
              ('daily', 'Every day', '30 deliveries. Use within ${j.i('validityDays', 60)} days.'),
              ('alternate', 'Every other day', '15 deliveries. Use within ${j.i('validityDays', 60)} days.'),
              ('pack', 'Jar pack', 'Buy jars in advance, tap "Send a jar" when you need one.'),
              ('monthly_bill', 'Monthly bill', 'Pay after the month for the jars you got. Needs AutoPay.'),
            ])
              OptionCard(
                title: title,
                subtitle: sub,
                selected: _kind == k,
                onTap: () => _set(() {
                  _kind = k;
                  if (k == 'monthly_bill') _autopay = true;
                }),
              ),
            if (_kind == 'daily' || _kind == 'alternate' || _kind == 'monthly_bill') ...[
              const FieldLabel('Jars each delivery'),
              Row(children: [
                Stepper2(value: _jpd, min: 1, max: 5, onChanged: (v) => _set(() => _jpd = v)),
                const SizedBox(width: 12),
                Expanded(child: Muted(_jpd == 1 ? '1 jar each time' : '$_jpd jars each time')),
              ]),
            ],
            if (_kind == 'pack') ...[
              const FieldLabel('Pack size'),
              Wrap(spacing: 8, children: [
                for (final n in packSizes)
                  ChoiceChip(label: Text('$n jars'), selected: _pack == n, onSelected: (_) => _set(() => _pack = n)),
              ]),
            ],
            if (_kind != 'pack' && slots.isNotEmpty) ...[
              const FieldLabel('Delivery time'),
              Wrap(spacing: 8, children: [
                for (final s in slots) ChoiceChip(label: Text(s.s('label')), selected: _slotId == s.s('id'), onSelected: (_) => setState(() => _slotId = s.s('id'))),
              ]),
            ],

            // ---------------- discounts
            const SectionTitle('Discount'),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _coupon,
                  textCapitalization: TextCapitalization.characters,
                  decoration: fieldDecoration(context, hint: 'Coupon code', prefix: const Icon(Icons.confirmation_number_outlined)),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(90, 52)),
                onPressed: () => _set(() => _appliedCoupon = _coupon.text.trim().toUpperCase()),
                child: const Text('Apply'),
              ),
            ]),
            if (credit > 0)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _useCredit,
                onChanged: (v) => _set(() => _useCredit = v),
                title: Text('Use my JalLink credit (${rs(credit)})', style: TextStyle(color: c.text, fontWeight: FontWeight.w600)),
              ),
            const Hint('One JalLink discount per plan: the biggest of coupon, welcome offer or credit (up to half the plan price). Supplier offers are added on top.'),

            // ---------------- autopay
            const SectionTitle('AutoPay'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _autopay,
              onChanged: _kind == 'monthly_bill' ? null : (v) => setState(() => _autopay = v),
              title: Text(_kind == 'monthly_bill' ? 'AutoPay pays the monthly bill' : 'Renew automatically', style: TextStyle(color: c.text, fontWeight: FontWeight.w600)),
              subtitle: const Muted('UPI AutoPay. The amount can change (credit is taken off first). You get a notice 24 hours before each charge.'),
            ),
            if (_autopay)
              TextField(
                controller: _max,
                keyboardType: TextInputType.number,
                decoration: fieldDecoration(context, hint: 'Maximum per charge', prefix: const Padding(padding: EdgeInsets.all(14), child: Text('₹ max'))),
              ),

            // ---------------- bill
            const SectionTitle('Bill'),
            AppCard(
              child: q == null
                  ? (_quoteError != null ? Muted(_quoteError!) : const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())))
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (final l in q.l('lines')) KV(l.s('label'), l.i('amount') < 0 ? '− ${rs2(-l.i('amount'))}' : rs2(l.i('amount')), positive: l.i('amount') < 0),
                      if (q.l('lines').isEmpty) const Muted('Nothing to pay now.'),
                      KV(_kind == 'monthly_bill' ? 'Pay now' : 'Total', rs2(q.i('total')), total: true),
                      if (_kind == 'monthly_bill') const Hint('Each month: jars delivered × price, paid by AutoPay after a 24-hour notice.'),
                      if (_quoteError != null) InfoBox(_quoteError!, tone: Tone.danger, icon: Icons.error_outline_rounded),
                    ]),
            ),
            const Hint('The jar deposit comes back when you return the jars. Cancel any time: unused jars are refunded.'),
          ]);
        }),
      ],
    );
  }
}
