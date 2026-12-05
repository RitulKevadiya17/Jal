import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/app_state.dart';
import '../../data/models.dart';
import '../../data/sample_data.dart';

/// BEHIND when delivered is at least `behind_threshold_pct` below the expected pace.
/// Expected pace here: share of the morning round that should be done by now (sample: 70%).
bool isBehind(Rider r, {double expectedShare = 0.70, int thresholdPct = 15}) {
  final expected = r.assigned * expectedShare;
  return r.delivered < expected * (1 - thresholdPct / 100);
}

// =====================================================================
// P5 My Team — Team Members / Assign Delivery (fleet owner)
// =====================================================================
class MyTeamScreen extends ConsumerStatefulWidget {
  const MyTeamScreen({super.key, this.initialTab = 0});
  final int initialTab;
  @override
  ConsumerState<MyTeamScreen> createState() => _MyTeamScreenState();
}

class _MyTeamScreenState extends ConsumerState<MyTeamScreen> {
  late int _tab = widget.initialTab;

  // Assign tab
  static const _demoCustomers = [('Hetal Shah', 'B-12, Vidyanagar', 2, ''), ('Jignesh Rao', 'C-5, Vidyanagar', 1, ''), ('Pooja Desai', 'A-9, Kalanala', 3, ''), ('Kirit Joshi', 'D-2, Kalanala', 2, '')];
  late final Set<int> _picked = isOnline ? {} : {0, 1, 2};
  String? _to;

  /// Today's pending stops on my route: (name, address, bottles, deliveryId).
  List<(String, String, int, String)> _customersOf(AppState s) => isOnline
      ? [for (final x in s.stops.where((x) => x.status == StopStatus.pending)) (x.customer, x.address, x.cans, x.id ?? '')]
      : _demoCustomers;

  /// Team members: (name, detail, status).
  List<(String, String, String)> _membersOf(AppState s) => isOnline
      ? [for (final r in s.riders.where((r) => !r.isYou)) (r.name, '${r.route} · ${r.vehicle}', r.onDuty ? 'Online' : 'Offline')]
      : Sample.teamMembers;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final customers = _customersOf(s);
    final members = _membersOf(s);
    _picked.removeWhere((i) => i >= customers.length);
    final to = _to ?? members.where((m) => m.$3 != 'Offline').firstOrNull?.$1 ?? '';
    final cans = _picked.fold<int>(0, (a, i) => a + customers[i].$3);
    return AppPage(
      title: 'My Team',
      bottom: Builder(
        builder: (context) => FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: context.c.primary, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(54)),
          onPressed: _tab == 0
              ? () => setState(() => _tab = 1)
              : (_picked.isEmpty || to.isEmpty
                  ? null
                  : () async {
                      final n = _picked.length;
                      await ref.read(appProvider.notifier).moveToRider(cans, to, deliveryIds: [for (final i in _picked) customers[i].$4]);
                      if (!context.mounted) return;
                      toast(context, '$n customers ($cans bottles) assigned to ${to.split(' ').first}');
                      setState(() {
                        _tab = 0;
                        if (isOnline) _picked.clear();
                      });
                    }),
          icon: const Icon(Icons.group_add_rounded),
          label: Text(_tab == 0 ? 'Assign Delivery to Team Member' : 'Assign ${_picked.length} customers ($cans bottles) to ${to.split(' ').first}'),
        ),
      ),
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line)),
              child: Row(children: [
                for (var i = 0; i < 2; i++)
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _tab = i),
                      child: Container(
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _tab == i ? c.primary : Colors.transparent, width: 3))),
                        child: Text(const ['Team Members', 'Assign Delivery'][i], style: TextStyle(fontWeight: FontWeight.w600, color: _tab == i ? c.primary : c.text)),
                      ),
                    ),
                  ),
              ]),
            ),
            const Gap(12),
            if (_tab == 0) ..._members(c, s) else ..._assign(c, s),
          ]);
        }),
      ],
    );
  }

  List<Widget> _members(JalColors c, AppState s) {
    final assigned = s.riders.fold<int>(0, (a, r) => a + r.assigned);
    final done = s.riders.fold<int>(0, (a, r) => a + r.delivered);
    return [
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Team today', style: TextStyle(fontWeight: FontWeight.w700, color: c.text))),
            Text('$done of $assigned bottles', style: TextStyle(fontWeight: FontWeight.w700, color: c.primary)),
          ]),
          const Gap(8),
          Bar(done / assigned),
          const Gap(8),
          for (final r in s.riders)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                Expanded(child: Text(r.isYou ? '${r.name} (You)' : r.name, style: TextStyle(color: c.text, fontSize: 13))),
                Text('${r.delivered}/${r.assigned}', style: TextStyle(color: c.muted, fontSize: 13)),
                const SizedBox(width: 8),
                if (isBehind(r)) const Pill('Behind', tone: Tone.danger) else const Pill('On track', tone: Tone.ok),
              ]),
            ),
        ]),
      ),
      const Gap(10),
      ListGroup(children: [
        for (final m in _membersOf(s))
          RowTile(
            leading: const PersonAvatar(size: 48, color: Color(0xFF475569)),
            title: m.$1,
            subtitle: m.$2,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              _status(m.$3),
              const SizedBox(width: 6),
              IconButton.filledTonal(onPressed: () => toast(context, 'Calling ${m.$1}…'), icon: Icon(Icons.call_rounded, color: c.primary)),
            ]),
            onTap: () => toast(context, '${m.$1} · ${m.$2}'),
          ),
      ]),
      const Hint('BEHIND = at least 15% fewer bottles delivered than expected for this time of the morning. Recalculated every 15 minutes.'),
    ];
  }

  Widget _status(String st) {
    final col = switch (st) { 'Online' => const Color(0xFF16A34A), 'Busy' => const Color(0xFFD97706), _ => const Color(0xFF64748B) };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: col.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(st == 'Offline' ? Icons.remove_circle_outline_rounded : Icons.circle, size: 10, color: col),
        const SizedBox(width: 4),
        Text(st, style: TextStyle(color: col, fontSize: 11.5, fontWeight: FontWeight.w600)),
      ]),
    );
  }

  List<Widget> _assign(JalColors c, AppState s) => [
        const FieldLabel('Customers to assign (today only)'),
        ListGroup(children: [
          for (var i = 0; i < _customersOf(s).length; i++)
            RowTile(
              leading: Checkbox(value: _picked.contains(i), onChanged: (_) => setState(() => _picked.contains(i) ? _picked.remove(i) : _picked.add(i))),
              title: _customersOf(s)[i].$1,
              subtitle: '${_customersOf(s)[i].$2} · ${_customersOf(s)[i].$3} bottle${_customersOf(s)[i].$3 > 1 ? 's' : ''}',
              onTap: () => setState(() => _picked.contains(i) ? _picked.remove(i) : _picked.add(i)),
              chevron: false,
            ),
        ]),
        const FieldLabel('Assign to'),
        if (_customersOf(s).isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text('No pending deliveries on your route right now.', style: TextStyle(color: c.muted))),
        for (final m in _membersOf(s).where((m) => m.$3 != 'Offline'))
          OptionCard(
            leading: RadioDot(selected: (_to ?? _membersOf(s).where((m) => m.$3 != 'Offline').firstOrNull?.$1) == m.$1),
            title: m.$1,
            subtitle: '${m.$2} · ${m.$3}',
            selected: (_to ?? _membersOf(s).where((m) => m.$3 != 'Offline').firstOrNull?.$1) == m.$1,
            onTap: () => setState(() => _to = m.$1),
          ),
        const Hint('Customers get a notification with the new delivery partner\'s name. Their time slot stays the same.', icon: Icons.notifications_none_rounded),
        const Gap(4),
        Text('Only today\'s pending deliveries move. Permanent route changes are made in My Delivery Area.', style: TextStyle(fontSize: 13, color: c.muted)),
      ];
}
