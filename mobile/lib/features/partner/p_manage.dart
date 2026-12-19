import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/format.dart';
import '../../core/map.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/json.dart';
import '../../data/store.dart';
import 'zone_editor.dart';

class _OwnerOnly extends StatelessWidget {
  const _OwnerOnly(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => AppPage(title: title, showBack: false, children: const [
        Gap(40),
        Muted('Only the business owner can see this.', align: TextAlign.center, size: 15),
      ]);
}

// =====================================================================
// Customers: plans, jars at home, jars to collect
// =====================================================================
class CustomersTab extends ConsumerWidget {
  const CustomersTab({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ps = ref.watch(psProvider);
    if (!ps.b('isOwner')) return const _OwnerOnly('Customers');
    final list = ps.l('customers');
    final toCollect = list.where((c) => c.b('returnRequested') && c.i('jarsAtHome') > 0).toList();
    final active = list.where((c) => c.s('status') != 'ended').toList();
    return AppPage(title: 'Customers', showBack: false, children: [
      Builder(builder: (context) {
        final c = context.c;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: _Num('${active.length}', 'with a plan')),
            const SizedBox(width: 10),
            Expanded(child: _Num('${list.fold<int>(0, (a, x) => a + x.i('jarsAtHome'))}', 'your jars at homes')),
            const SizedBox(width: 10),
            Expanded(child: _Num('${toCollect.length}', 'to collect', warn: toCollect.isNotEmpty)),
          ]),
          if (toCollect.isNotEmpty) ...[
            const SectionTitle('Collect jars'),
            const Muted('These customers stopped. Pick up your jars and mark them returned; their deposit is refunded automatically.'),
            const Gap(8),
            for (final x in toCollect) _CustomerRow(x, collect: true),
          ],
          const SectionTitle('Customers'),
          if (active.isEmpty) const Muted('No customers yet. Accept requests on the Home tab.'),
          for (final x in active) _CustomerRow(x),
          if (list.isEmpty) Gap(c.isDark ? 0 : 1),
        ]);
      }),
    ]);
  }
}

class _Num extends StatelessWidget {
  const _Num(this.v, this.label, {this.warn = false});
  final String v, label;
  final bool warn;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AppCard(
      padding: const EdgeInsets.all(12),
      borderColor: warn ? c.gold : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(v, style: sora(22, color: warn ? c.gold : c.text)),
        Muted(label, size: 12),
      ]),
    );
  }
}

class _CustomerRow extends ConsumerWidget {
  const _CustomerRow(this.x, {this.collect = false});
  final Json x;
  final bool collect;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final kind = x.sOrNull('kind');
    return AppCard(
      margin: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Avatar(initialsOf(x.s('name'))),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(x.s('name'), style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
            Muted(
              [
                if (kind != null) planKindLabel(kind),
                if (x.iOrNull('jarsLeft') != null && kind != null) '${x.i('jarsLeft')} jars left',
                if (x.i('pricePerJar') > 0) '${rs(x.i('pricePerJar'))}/jar',
                if (x.b('autoRenew')) 'AutoPay',
                if (x.s('status') == 'queued') 'next plan paid',
              ].join(' · '),
              size: 12.5,
            ),
            Muted('${x.i('jarsAtHome')} jar(s) at home · deposit ${rs(x.i('depositPaid'))}', size: 12),
          ]),
        ),
        if (collect || x.i('jarsAtHome') > 0)
          TextButton(
            onPressed: () => _returned(context, ref, x),
            child: Text(collect ? 'Collected' : 'Jars back'),
          ),
      ]),
    );
  }
}

Future<void> _returned(BuildContext context, WidgetRef ref, Json x) async {
  var jars = x.i('jarsAtHome');
  var damaged = 0;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (ctx) => Theme(
      data: AppTheme.light,
      child: StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Jars returned by ${x.s('name')}', style: sora(18, color: ctx.c.text)),
              const FieldLabel('Jars collected'),
              Stepper2(value: jars, min: 1, max: x.i('jarsAtHome'), onChanged: (v) => set(() => jars = v)),
              const FieldLabel('Of these, damaged or missing'),
              Stepper2(value: damaged, min: 0, max: jars, onChanged: (v) => set(() => damaged = v)),
              const Hint('The deposit for good jars is refunded to the customer. You keep the deposit for damaged or missing jars.'),
              const Gap(14),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
            ]),
          ),
        ),
      ),
    ),
  );
  if (ok != true) return;
  final j = await ref.read(sessionProvider.notifier).act('POST', '/partner/jars-returned', {'customerId': x.s('id'), 'jars': jars, 'damaged': damaged});
  final r = j?.m('depositRefund');
  if (r != null && context.mounted) toast(context, 'Deposit refunded: ${rs(r.i('refunded'))}${r.i('kept') > 0 ? ', kept ${rs(r.i('kept'))}' : ''}');
}

// =====================================================================
// Zones on the map, with prices and where people are waiting
// =====================================================================
class ZonesScreen extends ConsumerStatefulWidget {
  const ZonesScreen({super.key});
  @override
  ConsumerState<ZonesScreen> createState() => _ZonesScreenState();
}

class _ZonesScreenState extends ConsumerState<ZonesScreen> {
  final _map = PinMapController();

  @override
  Widget build(BuildContext context) {
    final ps = ref.watch(psProvider);
    final ctl = ref.read(sessionProvider.notifier);
    final areas = ps.l('areas');
    final drafts = [for (final a in areas.where((a) => a.dOrNull('lat') != null)) ZoneDraft.fromServer(a)];
    final demand = [for (final d in ps.l('demand')) (LatLng(d.d('lat'), d.d('lng')), d.i('waiting'))];
    final first = drafts.isNotEmpty ? LatLng(drafts.first.lat, drafts.first.lng) : (demand.isNotEmpty ? demand.first.$1 : null);
    return AppPage(
      title: 'Delivery zones',
      subtitle: 'Orange dots: people waiting outside your zones',
      top: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: PinMap(
          controller: _map,
          initial: first,
          showPin: false,
          zones: [for (final z in drafts) ZoneCircle(LatLng(z.lat, z.lng), z.radiusKm * 1000, label: z.name)],
          dots: demand,
          height: 240,
        ),
      ),
      bottom: FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: () async {
          final z = await editZone(context, others: drafts);
          if (z != null) await ctl.act('POST', '/partner/areas', z.toJson());
        },
        icon: const Icon(Icons.add_location_alt_rounded),
        label: const Text('Add a zone'),
      ),
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (ps.b('needsZones')) const InfoBox('Your old pincode areas do not work any more. Add zones on the map, then remove the old ones.', tone: Tone.gold),
            for (final a in areas)
              AppCard(
                margin: const EdgeInsets.only(bottom: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(child: Text(a.s('name'), style: TextStyle(fontWeight: FontWeight.w700, color: c.text, fontSize: 15.5))),
                    if (a.dOrNull('lat') == null) const Pill('Old pincode area', tone: Tone.gold) else Pill('${a.d('radiusKm').toStringAsFixed(1)} km', tone: Tone.sky),
                  ]),
                  const Gap(4),
                  Muted('Normal ${rs(a.i('priceNormal'))} · upper floor ${rs(a.i('pricePremium'))} · ${a.i('customers')} customer(s)', size: 13),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    if (a.dOrNull('lat') != null)
                      TextButton(
                        onPressed: () async {
                          final z = await editZone(context, zone: ZoneDraft.fromServer(a), others: [for (final d in drafts) if (d.id != a.s('id')) d]);
                          if (z == null) return;
                          final j = await ctl.act('POST', '/partner/areas/${a.s('id')}/update', z.toJson());
                          if (j != null && context.mounted) toast(context, 'Saved. New prices apply to new plans and renewals.');
                        },
                        child: const Text('Edit'),
                      ),
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: c.danger),
                      onPressed: () async {
                        if (!await confirmSheet(context, title: 'Remove ${a.s('name')}?', body: 'New customers here cannot order. Waiting requests from this zone are declined. Running plans continue.', confirm: 'Remove', danger: true)) return;
                        await ctl.act('POST', '/partner/areas/${a.s('id')}/remove');
                      },
                      child: const Text('Remove'),
                    ),
                  ]),
                ]),
              ),
          ]);
        }),
      ],
    );
  }
}

// =====================================================================
// Offers (paid by the supplier)
// =====================================================================
class OffersScreen extends ConsumerStatefulWidget {
  const OffersScreen({super.key});
  @override
  ConsumerState<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends ConsumerState<OffersScreen> {
  String _kind = 'percent';
  final _value = TextEditingController(text: '5');
  final _min = TextEditingController(text: '0');
  bool _first = false;

  @override
  void dispose() {
    _value.dispose();
    _min.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ps = ref.watch(psProvider);
    final ctl = ref.read(sessionProvider.notifier);
    return AppPage(title: 'My offers', children: [
      const Muted('Offers are discounts you give. They are taken off the plan price before JalLink\'s commission.'),
      const Gap(10),
      for (final o in ps.l('offers'))
        AppCard(
          margin: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            const IconChip(Icons.local_offer_rounded, tone: Tone.ok),
            const SizedBox(width: 12),
            Expanded(child: Text(o.s('title'), style: const TextStyle(fontWeight: FontWeight.w700))),
            TextButton(onPressed: () => ctl.act('POST', '/partner/offers/${o.s('id')}/remove'), child: const Text('Remove')),
          ]),
        ),
      const SectionTitle('New offer'),
      Segmented<String>(options: const [('percent', '% off plan'), ('flat_per_jar', '₹ off per jar')], value: _kind, onChanged: (v) => setState(() => _kind = v)),
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FieldLabel(_kind == 'percent' ? 'Percent (1–50)' : 'Rupees off each jar'),
            TextField(controller: _value, keyboardType: TextInputType.number, decoration: fieldDecoration(context)),
          ]),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const FieldLabel('Only for plans of at least'),
            TextField(controller: _min, keyboardType: TextInputType.number, decoration: fieldDecoration(context, hint: '0 = any', suffix: const Padding(padding: EdgeInsets.all(14), child: Text('jars')))),
          ]),
        ),
      ]),
      CheckboxListTile(contentPadding: EdgeInsets.zero, value: _first, onChanged: (v) => setState(() => _first = v ?? false), title: const Text('Only on a customer\'s first plan with me')),
      FilledButton(
        onPressed: () async {
          if (await ctl.act('POST', '/partner/offers', {'kind': _kind, 'value': num.tryParse(_value.text.trim()) ?? 0, 'minJars': int.tryParse(_min.text.trim()) ?? 0, 'firstPlanOnly': _first}) != null && context.mounted) {
            toast(context, 'Offer added');
          }
        },
        child: const Text('Add offer'),
      ),
    ]);
  }
}

// =====================================================================
// Business settings
// =====================================================================
class BusinessSettingsScreen extends ConsumerStatefulWidget {
  const BusinessSettingsScreen({super.key});
  @override
  ConsumerState<BusinessSettingsScreen> createState() => _BusinessSettingsScreenState();
}

class _BusinessSettingsScreenState extends ConsumerState<BusinessSettingsScreen> {
  late final _deposit = TextEditingController(text: '${(ref.read(psProvider).m('partner')?.i('jarDeposit') ?? 0) ~/ 100}');

  @override
  void dispose() {
    _deposit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ref.watch(psProvider).m('partner') ?? const {};
    final ctl = ref.read(sessionProvider.notifier);
    return AppPage(title: 'Business settings', children: [
      Builder(builder: (context) {
        final c = context.c;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: p.b('acceptingNew'),
            onChanged: (v) => ctl.act('POST', '/partner/settings', {'acceptingNew': v}),
            title: Text('Taking new customers', style: TextStyle(color: c.text, fontWeight: FontWeight.w600)),
            subtitle: const Muted('Turn off when you are full. Existing customers are not affected.'),
          ),
          const FieldLabel('Jar deposit for new customers (₹ per jar)'),
          Row(children: [
            Expanded(child: TextField(controller: _deposit, keyboardType: TextInputType.number, decoration: fieldDecoration(context))),
            const SizedBox(width: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(90, 52)),
              onPressed: () async {
                if (await ctl.act('POST', '/partner/settings', {'jarDeposit': int.tryParse(_deposit.text.trim()) ?? 0}) != null && context.mounted) toast(context, 'Saved');
              },
              child: const Text('Save'),
            ),
          ]),
          const Hint('Customers who already paid a deposit keep their old rate.'),
          const Gap(10),
          InfoBox('JalLink commission: ${p.i('commissionPct', 3)}% of each plan (after your offer). Upper-floor price applies from floor ${p.i('premiumFromFloor', 2)} without a lift.', tone: Tone.sky),
          const Gap(10),
          OutlinedButton(onPressed: () => context.push('/p/offers'), child: const Text('My offers')),
        ]);
      }),
    ]);
  }
}
