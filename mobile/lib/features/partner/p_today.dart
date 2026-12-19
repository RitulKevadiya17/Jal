import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import '../../core/format.dart';
import '../../core/map.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/json.dart';
import '../../data/remote.dart';
import '../../data/store.dart';

class PartnerToday extends ConsumerWidget {
  const PartnerToday({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ps = ref.watch(psProvider);
    final ctl = ref.read(sessionProvider.notifier);
    final m = ps.m('member') ?? const {};
    final owner = ps.b('isOwner');
    final stops = ps.l('stops');
    final pending = stops.where((s) => s.s('status') == 'pending').toList();
    final done = stops.where((s) => s.s('status') != 'pending').toList();
    final jarsToday = pending.fold<int>(0, (a, s) => a + s.i('cans'));
    final w = ps.m('wallet') ?? const {};
    return TabPage(
      onRefresh: ctl.refresh,
      children: [
        Row(children: [
          const JalLogo(size: 24),
          const Spacer(),
          Text(m.b('onDuty') ? 'On duty' : 'Off duty', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          Switch(value: m.b('onDuty'), onChanged: (v) => ctl.act('POST', '/partner/duty', {'on': v})),
        ]),
        const Gap(8),
        Text(ps.m('partner')?.s('name') ?? '', style: sora(22, color: Colors.white)),
        Text('${m.s('name')} · ${m.s('route', '—')}${owner ? ' · owner' : ''}', style: const TextStyle(color: Color(0xFFB7C8DA), fontSize: 13)),
        const Gap(14),
        if (ps.b('needsZones'))
          _Banner(
            icon: Icons.map_rounded,
            text: 'Draw your delivery zones on the map. Customers are now matched by distance, so without a zone nobody can find you.',
            button: 'Set zones',
            onTap: () => context.push('/p/zones'),
          ),
        Row(children: [
          Expanded(child: StatTile(color: JalColors.cyan, icon: Icons.water_drop_rounded, value: '$jarsToday', label: 'Jars to deliver')),
          const SizedBox(width: 10),
          Expanded(child: StatTile(color: const Color(0xFF22C55E), icon: Icons.check_circle_rounded, value: '${done.length}', label: 'Stops done')),
          if (owner) ...[
            const SizedBox(width: 10),
            Expanded(child: StatTile(color: const Color(0xFFF5A524), icon: Icons.currency_rupee_rounded, value: rs(w.i('todayCredited') + w.i('todayProcessing')), label: 'Earned today')),
          ],
        ]),
        if (owner && ps.l('requests').isNotEmpty) ...[
          SectionTitle('New customers (${ps.l('requests').length})'),
          for (final r in ps.l('requests')) _RequestCard(r),
        ],
        if (ps.l('starting').isNotEmpty) ...[
          const SectionTitle('Starting soon'),
          LightZone(
            child: ListGroup(children: [
              for (final s in ps.l('starting'))
                RowTile(icon: Icons.event_available_rounded, title: s.s('customer'), subtitle: '${s.s('address')} · first delivery ${s.s('firstDelivery')} · ${s.s('rider')}', chevron: false),
            ]),
          ),
        ],
        SectionTitle('Today\'s stops (${pending.length})'),
        if (stops.isEmpty) const Text('No deliveries today.', style: TextStyle(color: Color(0xFFB7C8DA))),
        for (final s in [...pending, ...done]) _StopCard(s),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, required this.button, required this.onTap});
  final IconData icon;
  final String text, button;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFF3B2A06), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFF5A524))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: const Color(0xFFF5A524)),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: const TextStyle(color: Colors.white, height: 1.35))),
          ]),
          const Gap(8),
          Align(alignment: Alignment.centerRight, child: FilledButton(onPressed: onTap, child: Text(button))),
        ]),
      );
}

class _RequestCard extends ConsumerWidget {
  const _RequestCard(this.r);
  final Json r;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ps = ref.watch(psProvider);
    final riders = ps.l('riders');
    final by = r.date('respondBy');
    final kind = r.s('kind');
    return LightZone(
      child: Builder(builder: (context) {
        final c = context.c;
        return AppCard(
          margin: const EdgeInsets.only(bottom: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Avatar(initialsOf(r.s('customer'))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.s('customer'), style: TextStyle(fontWeight: FontWeight.w700, color: c.text, fontSize: 15.5)),
                  Muted('${r.s('zone')} · ${r.i('floor') == 0 ? 'ground floor' : 'floor ${r.i('floor')}${r.b('hasLift') ? ', lift' : ', no lift'}'}', size: 12.5),
                ]),
              ),
              Pill(r.s('tier') == 'premium' ? 'Upper floor' : 'Normal', tone: r.s('tier') == 'premium' ? Tone.gold : Tone.sky),
            ]),
            const Gap(8),
            Muted(r.s('address')),
            if (r.sOrNull('landmark') != null) Muted('Landmark: ${r.s('landmark')}', size: 12.5),
            const Gap(8),
            KV('Plan', kind == 'monthly_bill' ? 'Monthly bill · ${r.i('jarsPerDelivery')} jar a day' : '${planKindLabel(kind)} · ${r.i('planJars')} jars'),
            KV('Price a jar', rs(r.i('pricePerJar'))),
            if (kind != 'monthly_bill') KV('Plan value (after your offer)', rs(r.i('planValue'))),
            if (by != null) Muted('Answer by ${clock(by)}, ${dateOnly(by)} or the request expires.', size: 12.5),
            const Gap(10),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: c.danger, minimumSize: const Size.fromHeight(46)),
                  onPressed: () async {
                    final reason = await showModalBottomSheet<String>(
                      context: context,
                      showDragHandle: true,
                      backgroundColor: Colors.white,
                      builder: (ctx) => SafeArea(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          for (final x in const ['Capacity full', 'Outside my area', 'Floor not served']) ListTile(title: Text(x), onTap: () => Navigator.pop(ctx, x)),
                        ]),
                      ),
                    );
                    if (reason != null) await ref.read(sessionProvider.notifier).act('POST', '/partner/requests/${r.s('id')}/decline', {'reason': reason});
                  },
                  child: const Text('Decline'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                  onPressed: () async {
                    String? memberId = riders.isEmpty ? null : riders.first.s('id');
                    if (riders.length > 1) {
                      memberId = await showModalBottomSheet<String>(
                        context: context,
                        showDragHandle: true,
                        backgroundColor: Colors.white,
                        builder: (ctx) => SafeArea(
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            const Padding(padding: EdgeInsets.all(8), child: Text('Who delivers to this customer?', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                            for (final x in riders)
                              ListTile(title: Text(x.s('name')), subtitle: Text('${x.s('route')} · ${x.i('assigned')} jars today'), onTap: () => Navigator.pop(ctx, x.s('id'))),
                          ]),
                        ),
                      );
                      if (memberId == null) return;
                    }
                    if (await ref.read(sessionProvider.notifier).act('POST', '/partner/requests/${r.s('id')}/accept', {if (memberId != null) 'memberId': memberId}) != null && context.mounted) {
                      toast(context, 'Accepted. Payment captured; first delivery is scheduled.');
                    }
                  },
                  child: const Text('Accept'),
                ),
              ),
            ]),
          ]),
        );
      }),
    );
  }
}

class _StopCard extends StatelessWidget {
  const _StopCard(this.s);
  final Json s;
  @override
  Widget build(BuildContext context) {
    final st = s.s('status');
    final pending = st == 'pending';
    return LightZone(
      child: Builder(builder: (context) {
        final c = context.c;
        return AppCard(
          margin: const EdgeInsets.only(bottom: 8),
          onTap: pending ? () => context.push('/p/stop/${s.s('id')}') : null,
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: pending ? c.primarySoft : c.okSoft, shape: BoxShape.circle),
              child: pending ? Text('${s.i('no')}', style: TextStyle(fontWeight: FontWeight.w800, color: c.primary)) : Icon(Icons.check_rounded, color: c.ok, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(s.s('customer'), style: TextStyle(fontWeight: FontWeight.w700, color: c.text))),
                  if (s.b('isNew')) ...[const SizedBox(width: 6), const Pill('NEW', tone: Tone.purple)],
                  if (s.b('leaveAtDoor')) ...[const SizedBox(width: 6), const Pill('Door', tone: Tone.gold, icon: Icons.door_front_door_outlined)],
                ]),
                Muted(s.s('address'), size: 12.5),
                if (!pending) Muted('${_stopStatus(st)}${s.sOrNull('time') != null ? ' · ${s.s('time')}' : ''}', size: 12),
              ]),
            ),
            Column(children: [
              Text('${s.i('cans')}', style: sora(20, color: c.text)),
              Muted(s.i('cans') == 1 ? 'jar' : 'jars', size: 11),
            ]),
          ]),
        );
      }),
    );
  }
}

String _stopStatus(String s) => switch (s) {
      'processing' => 'Delivered',
      'done' => 'Delivered',
      'issue' => 'Problem reported',
      'skipped' => 'Skipped',
      _ => s,
    };

/// One stop: map, notes, hand over with the customer's code, or leave at door with a photo.
class StopScreen extends ConsumerStatefulWidget {
  const StopScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<StopScreen> createState() => _StopScreenState();
}

class _StopScreenState extends ConsumerState<StopScreen> {
  final _code = TextEditingController();
  late int _empties = (_stop?.i('emptiesExpected')) ?? 0;
  String? _error;

  Json? get _stop => ref.read(psProvider).l('stops').where((s) => s.s('id') == widget.id).firstOrNull;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _deliver(Json body) async {
    setState(() => _error = null);
    final (j, err) = await ref.read(sessionProvider.notifier).tryCall('POST', '/partner/deliveries/${widget.id}/deliver', {...body, 'empties': _empties});
    if (!mounted) return;
    if (err != null) return setState(() => _error = err.message);
    if (j != null) {
      toast(context, 'Delivered');
      context.pop();
    }
  }

  Future<void> _photo() async {
    final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1024, maxHeight: 1024, imageQuality: 60);
    if (x == null) return;
    final bytes = await x.readAsBytes();
    if (bytes.length > 390000) return setState(() => _error = 'Photo too large. Try again a little further away.');
    await _deliver({'photo': 'data:image/jpeg;base64,${base64Encode(bytes)}'});
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(psProvider);
    final s = _stop;
    if (s == null) return const AppPage(title: 'Stop', children: [Muted('This stop is done or moved.')]);
    final lat = s.dOrNull('lat'), lng = s.dOrNull('lng');
    final busy = ref.watch(sessionProvider).busy;
    return AppPage(
      title: s.s('customer'),
      subtitle: '${s.i('cans')} jar${s.i('cans') > 1 ? 's' : ''} · ${planKindLabel(s.sOrNull('kind'))}',
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (lat != null && lng != null) ...[
              StaticMap(point: LatLng(lat, lng)),
              TextButton.icon(
                onPressed: () => openUrl('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng'),
                icon: const Icon(Icons.directions_rounded),
                label: const Text('Directions'),
              ),
            ],
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.s('address'), style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
                const Gap(4),
                Muted(s.s('note')),
                if (s.iOrNull('jarsLeft') != null) Muted('${s.i('jarsLeft')} jars left in plan', size: 12.5),
              ]),
            ),
            const FieldLabel('Empty jars collected'),
            Row(children: [
              Stepper2(value: _empties, min: 0, max: s.i('cans'), onChanged: (v) => setState(() => _empties = v)),
              const SizedBox(width: 12),
              const Expanded(child: Muted('Take back empties so the customer keeps the same number of jars.', size: 12.5)),
            ]),
            const SectionTitle('Hand over'),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 4,
              textAlign: TextAlign.center,
              style: sora(26, color: c.text).copyWith(letterSpacing: 10),
              decoration: fieldDecoration(context, hint: '4-digit code').copyWith(counterText: ''),
            ),
            const Gap(8),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: busy ? null : () => _deliver({'code': _code.text.trim()}),
              child: const Text('Confirm with code'),
            ),
            if (s.b('leaveAtDoor')) ...[
              const Gap(14),
              const InfoBox('This customer allows "leave at door". If nobody opens, leave the jar and take a clear photo of it at the door.', tone: Tone.gold, icon: Icons.door_front_door_outlined),
              const Gap(8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: busy ? null : _photo,
                icon: const Icon(Icons.photo_camera_rounded),
                label: const Text('Left at door: take photo'),
              ),
            ],
            if (_error != null) InfoBox(_error!, tone: Tone.danger, icon: Icons.error_outline_rounded),
          ]);
        }),
      ],
    );
  }
}
