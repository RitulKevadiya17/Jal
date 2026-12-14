import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/app_state.dart';
import '../../data/models.dart';
import '../../data/connection.dart';

const _card = Color(0xFF0C2445);
const _cardLine = Color(0xFF1B3D63);
const _soft = Color(0xFFC9D6E4);
const _green = Color(0xFF22C55E);

/// Header shared by the partner tabs: logo, notifications, On / Off duty.
class PartnerHeader extends ConsumerWidget {
  const PartnerHeader({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onDuty = ref.watch(appProvider.select((s) => s.onDuty));
    final col = onDuty ? _green : const Color(0xFF8FA6BD);
    return Row(children: [
      const JalLogo(size: 22),
      const Spacer(),
      NotifBell(count: 3, onTap: () => context.push('/p/settings')),
      const SizedBox(width: 8),
      Material(
        color: onDuty ? const Color(0xFF0E3A2C) : _card,
        shape: StadiumBorder(side: BorderSide(color: col, width: 1.6)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () async {
            if (onDuty) {
              final ok = await confirmSheet(context,
                  title: 'Go off duty?',
                  body: "You won't get new assignments, and your location stops being shared. Pending stops stay on your list.",
                  confirm: 'Go off duty',
                  cancel: 'Stay on duty');
              if (!ok) return;
            }
            ref.read(appProvider.notifier).toggleDuty();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 12, height: 12, decoration: BoxDecoration(color: col, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Text(onDuty ? 'On Duty' : 'Off Duty', style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white, fontSize: 14)),
              const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 20),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// Big title card under the header on partner tabs ("My Wallet", "My Benefits").
class PartnerTitleCard extends StatelessWidget {
  const PartnerTitleCard({super.key, required this.title, required this.subtitle, required this.icon});
  final String title, subtitle;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _cardLine),
          gradient: const LinearGradient(colors: [Color(0xFF0C2A4D), Color(0xFF0A2140)]),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: sora(26, color: Colors.white)),
              Text(subtitle, style: const TextStyle(color: _soft, fontSize: 14)),
            ]),
          ),
          Icon(icon, color: JalColors.cyan, size: 48),
        ]),
      );
}

(String, Tone) stopPill(Stop s) => switch (s.status) {
      StopStatus.pending => ('Pending', Tone.gold),
      StopStatus.processing => ('Processing · ${s.time}', Tone.primary),
      StopStatus.done => ('Completed · ${s.time}', Tone.ok),
      StopStatus.issue => ('Issue reported', Tone.danger),
      StopStatus.skipped => ('Skipped', Tone.muted),
    };

String _todayLabel() {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final d = DateTime.now();
  return '${days[d.weekday - 1]}, ${d.day} ${months[d.month - 1]} ${d.year}';
}

// =====================================================================
// P1 Today
// =====================================================================
enum _Filter { all, today, pending, processing, completed }

class PartnerTodayScreen extends ConsumerStatefulWidget {
  const PartnerTodayScreen({super.key});
  @override
  ConsumerState<PartnerTodayScreen> createState() => _PartnerTodayScreenState();
}

class _PartnerTodayScreenState extends ConsumerState<PartnerTodayScreen> {
  _Filter _filter = _Filter.today;
  bool _search = false;
  bool _sortByStatus = false;
  String _q = '';

  bool _match(Stop x) => switch (_filter) {
        _Filter.all || _Filter.today => true,
        _Filter.pending => x.status == StopStatus.pending,
        _Filter.processing => x.status == StopStatus.processing,
        _Filter.completed => x.status == StopStatus.done,
      };

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final rules = ref.watch(rulesProvider);
    final ctrl = ref.read(appProvider.notifier);
    final owner = s.isOwner;

    int count(StopStatus st) => s.stops.where((x) => x.status == st).length;
    int bottles(StopStatus st) => s.stops.where((x) => x.status == st).fold(0, (a, x) => a + x.cans);
    final allBottles = s.stops.fold(0, (a, x) => a + x.cans);

    var stops = s.stops.where(_match).where((x) => _q.isEmpty || x.customer.toLowerCase().contains(_q.toLowerCase())).toList();
    if (_sortByStatus) stops = [...stops]..sort((a, b) => a.status.index.compareTo(b.status.index));

    // Earnings: owner sees the whole team's day, a rider sees their own round.
    final credited = isOnline || owner ? s.todayCredited : bottles(StopStatus.done) * rules.payPerCanStandard + 22000;
    final processing = isOnline || owner ? s.walletProcessing : s.stops.where((x) => x.status == StopStatus.processing).fold(0, (a, x) => a + x.cans * rules.payPerCan(x.tier));
    final total = credited + processing;
    final deliveredBottles = (total / rules.payPerCanStandard).round();

    final conn = ref.watch(connectionProvider);
    final forMe = !isOnline && conn.partnerId == 'p1'; // offline demo: this app is Ramesh Patel's fleet

    return TabPage(onRefresh: ref.read(appProvider.notifier).refreshQuiet, children: [
      const PartnerHeader(),
      const Gap(10),
      if (forMe && conn.status == ConnStatus.requested && owner) ...[const _NewCustomerRequest(), const Gap(10)],
      if (forMe && conn.status == ConnStatus.accepted) ...[const _StartingTomorrow(), const Gap(10)],
      if (isOnline)
        for (final r in s.partnerRequests) ...[_NewCustomerRequest(request: r), const Gap(10)],
      if (isOnline)
        for (final x in s.starting) ...[_StartingTomorrow(item: x), const Gap(10)],
      // ---------------- who / vehicle / route ----------------
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(16), border: Border.all(color: _cardLine)),
        child: Row(children: [
          Container(
            width: 58,
            height: 58,
            alignment: Alignment.center,
            decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFF6FDCFF), Color(0xFF27B5EE)])),
            child: Text(owner ? 'RP' : 'SP', style: sora(20, color: const Color(0xFF0A2A4A))),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${_greet()},', style: const TextStyle(color: _soft, fontSize: 13.5)),
              Text(isOnline ? s.memberName : (owner ? 'Ramesh Patel' : 'Suresh Patil'), style: sora(20, color: Colors.white)),
              Text(isOnline ? '${owner ? 'Delivery Partner' : 'Rider'} • ID: ${s.memberCode}' : (owner ? 'Delivery Partner • ID: JLDP0123' : 'Rider • Ramesh Patel\'s team'),
                  style: const TextStyle(color: _soft, fontSize: 12.5)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const Icon(Icons.calendar_month_rounded, color: JalColors.cyan, size: 22),
            Text(_todayLabel(), style: const TextStyle(color: Colors.white, fontSize: 12)),
            const Text('Today', style: TextStyle(color: _soft, fontSize: 12)),
          ]),
        ]),
      ),
      const Gap(8),
      Row(children: [
        Expanded(child: _InfoTile(icon: Icons.local_shipping_rounded, label: 'Vehicle', value: isOnline ? s.vehicle : (owner ? 'Tata Ace' : 'Two Wheeler'), sub: isOnline ? s.vehicleNo : (owner ? 'GJ-04 HJ 2210' : 'GJ-04 MN 8871'))),
        const SizedBox(width: 8),
        Expanded(
          child: _InfoTile(
            icon: Icons.location_on_rounded,
            label: 'Route',
            value: isOnline ? s.routeName : (owner ? 'Route 12' : 'Route 7'),
            sub: isOnline ? (s.serviceArea ?? '') : 'Bhavnagar West',
            onTap: () => context.push('/p/area'),
          ),
        ),
      ]),
      const Gap(10),
      // ---------------- earnings ----------------
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: JalColors.cyan.withValues(alpha: 0.7), width: 1.4),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0B2E4A), Color(0xFF082238)]),
        ),
        child: Column(children: [
          Row(children: [
            Container(
              width: 74,
              height: 74,
              decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF0F3D4F), border: Border.all(color: const Color(0xFF1C6B70), width: 2)),
              child: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF34E0A1), size: 40),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text.rich(TextSpan(children: [
                  TextSpan(text: "Today's Earnings ", style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                  TextSpan(text: '(Estimate)', style: TextStyle(color: _soft, fontSize: 13.5)),
                ])),
                Text(rs(total), style: sora(36, color: const Color(0xFF34E0A1), weight: FontWeight.w800)),
                Text('From $deliveredBottles delivered bottles\n@ ₹${rules.payPerCanStandard ~/ 100}/bottle avg.', style: const TextStyle(color: _soft, fontSize: 13, height: 1.3)),
              ]),
            ),
          ]),
          const Gap(12),
          Row(children: [
            Expanded(
              child: _MoneyBox(
                icon: Icons.check_circle_rounded,
                iconColor: _green,
                label: 'Credited to Wallet',
                value: rs(credited),
                valueColor: const Color(0xFF34E0A1),
                sub: '(${credited ~/ rules.payPerCanStandard} Bottles)',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MoneyBox(
                icon: Icons.hourglass_bottom_rounded,
                iconColor: const Color(0xFFF5C451),
                label: 'Processing',
                value: rs(processing),
                valueColor: const Color(0xFFF5C451),
                sub: '(${processing ~/ rules.payPerCanStandard} Bottles)\nWill be added after ${rules.issueWindowHours} hours',
              ),
            ),
          ]),
        ]),
      ),
      // ---------------- team (fleet owner) ----------------
      if (owner) ...[
        const Gap(10),
        _TeamStrip(riders: s.riders),
      ],
      const Gap(10),
      // ---------------- orders summary ----------------
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(16), border: Border.all(color: _cardLine)),
        child: Column(children: [
          Row(children: [
            Expanded(child: Text("Today's Orders Summary", style: sora(16.5, color: Colors.white))),
            GestureDetector(
              onTap: () => setState(() => _filter = _Filter.today),
              child: const Row(children: [
                Text('View Details', style: TextStyle(color: Colors.white, fontSize: 13)),
                Icon(Icons.chevron_right_rounded, color: Colors.white, size: 18),
              ]),
            ),
          ]),
          const Gap(10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final t in [
                (const Color(0xFF2563EB), Icons.description_rounded, '${s.stops.length}', "Today's Orders", '($allBottles Bottles)', _Filter.today),
                (const Color(0xFF16A34A), Icons.check_circle_rounded, '${count(StopStatus.done)}', 'Completed', '(${bottles(StopStatus.done)} Bottles)', _Filter.completed),
                (const Color(0xFFD97706), Icons.hourglass_bottom_rounded, '${count(StopStatus.processing)}', 'Processing', '(${bottles(StopStatus.processing)} Bottles)\n${rules.issueWindowHours} hours verification', _Filter.processing),
                (const Color(0xFFDC2626), Icons.schedule_rounded, '${count(StopStatus.pending)}', 'Pending', '(${bottles(StopStatus.pending)} Bottles)', _Filter.pending),
                (const Color(0xFF9333EA), Icons.warning_rounded, '${count(StopStatus.issue)}', 'Issues', '(${bottles(StopStatus.issue)} Bottles)', null),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: StatTile(
                    width: 104,
                    color: t.$1,
                    icon: t.$2,
                    value: t.$3,
                    label: t.$4,
                    sub: t.$5,
                    selected: t.$6 != null && _filter == t.$6,
                    onTap: t.$6 == null ? () => context.push('/p/issue') : () => setState(() => _filter = t.$6!),
                  ),
                ),
            ]),
          ),
        ]),
      ),
      const Gap(10),
      // ---------------- my customers ----------------
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(16), border: Border.all(color: _cardLine)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.groups_rounded, color: JalColors.cyan, size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('My Customers', style: sora(18, color: Colors.white)),
                const Text("All assigned customers and today's order status", style: TextStyle(color: _soft, fontSize: 12)),
              ]),
            ),
            _SmallBtn(icon: Icons.search_rounded, onTap: () => setState(() => _search = !_search)),
            const SizedBox(width: 6),
            _SmallBtn(icon: Icons.swap_vert_rounded, label: 'Sort', selected: _sortByStatus, onTap: () => setState(() => _sortByStatus = !_sortByStatus)),
          ]),
          if (_search) ...[
            const Gap(10),
            TextField(
              autofocus: true,
              style: const TextStyle(color: Colors.white),
              onChanged: (v) => setState(() => _q = v),
              decoration: InputDecoration(
                hintText: 'Search customer name',
                hintStyle: const TextStyle(color: Color(0xFF8FA6BD)),
                prefixIcon: const Icon(Icons.search_rounded, color: _soft),
                filled: true,
                fillColor: const Color(0xFF0A1C33),
                isDense: true,
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _cardLine)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: JalColors.cyan)),
              ),
            ),
          ],
          const Gap(10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final f in [
                (_Filter.all, Icons.person_rounded, 'All Customers', s.allCustomers, const Color(0xFF8FA6BD)),
                (_Filter.today, Icons.calendar_month_rounded, "Today's Orders", s.stops.length, JalColors.cyan),
                (_Filter.pending, Icons.schedule_rounded, 'Pending', count(StopStatus.pending), const Color(0xFFDC2626)),
                (_Filter.processing, Icons.hourglass_bottom_rounded, 'Processing', count(StopStatus.processing), const Color(0xFFD97706)),
                (_Filter.completed, Icons.check_circle_rounded, 'Completed', count(StopStatus.done), const Color(0xFF16A34A)),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _FilterChip(icon: f.$2, label: f.$3, count: f.$4, color: f.$5, selected: _filter == f.$1, onTap: () => setState(() => _filter = f.$1)),
                ),
            ]),
          ),
        ]),
      ),
      const Gap(10),
      // ---------------- order rows ----------------
      Container(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
        decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(16), border: Border.all(color: _cardLine)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text.rich(TextSpan(children: [
              TextSpan(text: _filter == _Filter.all ? 'My Customers ' : "Today's Orders ", style: sora(17, color: Colors.white)),
              TextSpan(text: '(${stops.length} Customers)', style: sora(17, color: const Color(0xFF8FB8E8), weight: FontWeight.w600)),
            ])),
          ),
          for (final st in stops) _StopRow(st),
          if (stops.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('Nothing here.', style: TextStyle(color: _soft)))),
        ]),
      ),
      const Gap(14),
      // Demo switch: see the app as a fleet owner or as a rider in the team.
      if (!isOnline)
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Text('Demo view:', style: TextStyle(color: _soft, fontSize: 12.5)),
        TextButton(onPressed: () => ctrl.setOwner(true), child: Text('Fleet owner', style: TextStyle(color: owner ? JalColors.cyan : _soft, fontWeight: owner ? FontWeight.w700 : FontWeight.w400))),
        TextButton(onPressed: () => ctrl.setOwner(false), child: Text('Rider', style: TextStyle(color: !owner ? JalColors.cyan : _soft, fontWeight: !owner ? FontWeight.w700 : FontWeight.w400))),
      ]),
      Center(child: TextButton(onPressed: () => context.push('/p/connect'), child: const Text('How this links to the customer app ›', style: TextStyle(color: _soft)))),
    ]);
  }

  String _greet() {
    final h = DateTime.now().hour;
    return h < 12 ? 'Good Morning' : (h < 17 ? 'Good Afternoon' : 'Good Evening');
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.icon, required this.label, required this.value, required this.sub, this.onTap});
  final IconData icon;
  final String label, value, sub;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: _card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: _cardLine)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              Icon(icon, color: Colors.white, size: 34),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: const TextStyle(color: _soft, fontSize: 12)),
                  Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14.5)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 12)),
                ]),
              ),
            ]),
          ),
        ),
      );
}

class _MoneyBox extends StatelessWidget {
  const _MoneyBox({required this.icon, required this.iconColor, required this.label, required this.value, required this.valueColor, required this.sub});
  final IconData icon;
  final Color iconColor, valueColor;
  final String label, value, sub;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: const Color(0xFF0A2236), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFF16405A))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: iconColor, size: 26),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 12.5)),
              Text(value, style: sora(21, color: valueColor)),
              Text(sub, style: const TextStyle(color: _soft, fontSize: 11, height: 1.3)),
            ]),
          ),
        ]),
      );
}

class _TeamStrip extends StatelessWidget {
  const _TeamStrip({required this.riders});
  final List<Rider> riders;
  @override
  Widget build(BuildContext context) {
    final assigned = riders.fold<int>(0, (a, r) => a + r.assigned);
    final done = riders.fold<int>(0, (a, r) => a + r.delivered);
    return Material(
      color: const Color(0xFF2A2207),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFF7A5A12))),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push('/p/team'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            Row(children: [
              const Icon(Icons.groups_rounded, color: Color(0xFFF5C451)),
              const SizedBox(width: 8),
              Expanded(child: Text('My Team today · ${riders.length} riders', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
              Text('$done of $assigned bottles', style: const TextStyle(color: Color(0xFFF5C451), fontWeight: FontWeight.w700)),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFFF5C451)),
            ]),
            const Gap(8),
            Bar(done / assigned, color: const Color(0xFFF5C451)),
          ]),
        ),
      ),
    );
  }
}

class _SmallBtn extends StatelessWidget {
  const _SmallBtn({required this.icon, this.label, required this.onTap, this.selected = false});
  final IconData icon;
  final String? label;
  final VoidCallback onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) => Material(
        color: selected ? const Color(0xFF123A5C) : const Color(0xFF0A1C33),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: selected ? JalColors.cyan : _cardLine)),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: Colors.white, size: 20),
              if (label != null) ...[const SizedBox(width: 6), Text(label!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))],
            ]),
          ),
        ),
      );
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.icon, required this.label, required this.count, required this.color, required this.selected, required this.onTap});
  final IconData icon;
  final String label;
  final int count;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final cyan = color == JalColors.cyan;
    final bg = selected ? (cyan ? JalColors.cyan : color.withValues(alpha: 0.45)) : color.withValues(alpha: 0.16);
    final fg = selected && cyan ? const Color(0xFF052033) : Colors.white;
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: selected ? Colors.white70 : color.withValues(alpha: 0.6))),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
          child: Row(children: [
            Icon(icon, color: selected && cyan ? fg : color == const Color(0xFF8FA6BD) ? Colors.white : color, size: 26),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w600)),
              Text('$count', style: sora(18, color: fg)),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// One order row: number · customer · plan pill · bottles & amount · status · QR / Call / Map.
class _StopRow extends ConsumerWidget {
  const _StopRow(this.s);
  final Stop s;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(rulesProvider);
    final rate = rules.payPerCan(s.tier);
    final premium = s.tier == Tier.premium;
    final pending = s.status == StopStatus.pending;

    final (statusLabel, statusColor) = switch (s.status) {
      StopStatus.pending => ('Pending', const Color(0xFFD97706)),
      StopStatus.processing => ('Processing\n${s.time}', const Color(0xFFD97706)),
      StopStatus.done => ('Completed\n${s.time}', _green),
      StopStatus.issue => ('Issue', const Color(0xFFDC2626)),
      StopStatus.skipped => ('Skipped', const Color(0xFF8FA6BD)),
    };

    Widget act(IconData icon, String label, Color color, VoidCallback? onTap) => Material(
          color: const Color(0xFF0A1C33),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: _cardLine)),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: SizedBox(
              width: 58,
              height: 52,
              child: Opacity(
                opacity: onTap == null ? 0.45 : 1,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(icon, color: color, size: 22),
                  Text(label, style: const TextStyle(color: Colors.white, fontSize: 11)),
                ]),
              ),
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: const Color(0xFF0E2A4C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: _cardLine)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: s.status == StopStatus.issue ? () => context.push('/p/issue') : () => context.push('/p/stop/${s.no}'),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: const Color(0xFF1E3D5F),
                  child: Text(s.no.toString().padLeft(2, '0'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.customer, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                    Text(s.address.replaceAll(' · ', '\n'), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 12.5, height: 1.3)),
                  ]),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: premium ? const Color(0xFF6D28D9) : const Color(0xFF1D4ED8), borderRadius: BorderRadius.circular(8)),
                  child: Text(premium ? 'Premium' : 'Standard', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ]),
              const Gap(8),
              Row(children: [
                const SizedBox(width: 50),
                const Icon(Icons.water_drop_rounded, color: Color(0xFF52A8F0), size: 22),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${s.cans} Bottle${s.cans > 1 ? 's' : ''}', style: const TextStyle(color: Colors.white, fontSize: 13.5)),
                    Text('${rs(s.cans * rate)} (${rs(rate)})', style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
                  ]),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: statusColor, width: 1.2),
                  ),
                  child: Text(statusLabel, textAlign: TextAlign.center, style: TextStyle(color: Color.lerp(statusColor, Colors.white, 0.55), fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.25)),
                ),
              ]),
              const Gap(8),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                act(Icons.qr_code_2_rounded, pending ? 'QR' : (s.status == StopStatus.done ? 'Done' : 'Processing'), Colors.white, pending ? () => context.push('/p/confirm/${s.no}') : null),
                const SizedBox(width: 6),
                act(Icons.call_rounded, 'Call', _green, () => toast(context, 'Masked call to ${s.customer}')),
                const SizedBox(width: 6),
                act(Icons.map_rounded, 'Map', const Color(0xFF60A5FA), () => toast(context, 'Opens directions')),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// P2 Order details
// =====================================================================
class StopDetailScreen extends ConsumerWidget {
  const StopDetailScreen({super.key, required this.no});
  final int no;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final rules = ref.watch(rulesProvider);
    final c = context.c;
    final st = s.stops.firstWhere((x) => x.no == no);
    final (label, tone) = stopPill(st);
    return AppPage(
      title: 'Order #JL-3012$no',
      subtitle: 'Today · 9–11 AM slot',
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        FilledButton(onPressed: st.status == StopStatus.pending ? () => context.push('/p/confirm/$no') : null, child: const Text('Confirm delivery')),
        TextButton(onPressed: st.status == StopStatus.pending ? () => context.push('/p/confirm/$no?away=1') : null, child: const Text('Customer not available?')),
      ]),
      children: [
        AppCard(
          child: Row(children: [
            Avatar(st.initials, size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(st.customer, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: c.text)),
                Muted('${st.tier == Tier.premium ? 'Premium' : 'Standard'} plan · ${st.jarsLeft} of ${st.planJars} jars left'),
              ]),
            ),
            Pill(label, tone: tone),
          ]),
        ),
        const Gap(12),
        ListGroup(children: [RowTile(icon: Icons.location_on_outlined, tone: Tone.sky, title: st.address.split(' · ').first, subtitle: 'Bhavnagar · ${st.address.split(' · ').last}')]),
        if (st.note != null) ...[
          const Gap(12),
          AppCard(
            color: c.goldSoft,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Muted('Customer note'),
              const Gap(2),
              Text('"${st.note}"', style: TextStyle(color: c.text)),
            ]),
          ),
        ],
        const Gap(12),
        AppCard(
          child: Column(children: [
            KV('Cans to deliver', '${st.cans}'),
            KV('Empty cans to collect', '${st.cans}'),
            KV('Rate', st.tier == Tier.premium ? 'Premium · 2nd floor+' : 'Standard · ground & 1st'),
            KV('You earn', rs(st.cans * rules.payPerCan(st.tier)), total: true),
          ]),
        ),
        const Gap(12),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: () => toast(context, 'Masked call'), icon: const Icon(Icons.call_outlined), label: const Text('Call'))),
          const SizedBox(width: 10),
          Expanded(child: OutlinedButton.icon(onPressed: () => toast(context, 'Opens Google Maps'), icon: const Icon(Icons.navigation_outlined), label: const Text('Navigate'))),
        ]),
        const SectionTitle('Last deliveries here'),
        const AppCard(
          child: Column(children: [
            KV('Sun, 29 Nov', '1 can · QR'),
            KV('Fri, 27 Nov', '1 can · code'),
            KV('Wed, 25 Nov', 'Skipped by customer'),
          ]),
        ),
      ],
    );
  }
}

// =====================================================================
// P3 Confirm delivery (QR / code / not at home)
// =====================================================================
class ConfirmDeliveryScreen extends ConsumerStatefulWidget {
  const ConfirmDeliveryScreen({super.key, required this.no, this.away = false});
  final int no;
  final bool away;
  @override
  ConsumerState<ConfirmDeliveryScreen> createState() => _ConfirmDeliveryScreenState();
}

class _ConfirmDeliveryScreenState extends ConsumerState<ConfirmDeliveryScreen> {
  late int _method = widget.away ? 2 : 0;
  late int _cans = ref.read(appProvider).stops.firstWhere((x) => x.no == widget.no).cans;
  late int _empties = _cans;
  bool _scanned = false, _photo = false;
  String _code = '';

  bool get _ready => switch (_method) { 0 => _scanned, 1 => _code.length == 4, _ => _photo };

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final rules = ref.watch(rulesProvider);
    final c = context.c;
    final st = s.stops.firstWhere((x) => x.no == widget.no);
    final first = st.customer.split(' ').first;
    return AppPage(
      title: 'Confirm delivery',
      subtitle: '${st.customer} · ${st.cans} can${st.cans > 1 ? 's' : ''}',
      bottom: FilledButton(
        onPressed: !_ready
            ? null
            : () async {
                // Code method: the server checks it against the customer's code.
                final ok = await ref.read(appProvider.notifier).markDelivered(widget.no, code: _method == 1 ? _code : null);
                if (!ok || !context.mounted) return;
                toast(context, 'Delivered. ${rs(_cans * rules.payPerCan(st.tier))} is in Processing');
                context.go('/p/today');
              },
        child: const Text('Mark delivered'),
      ),
      children: [
        Segmented<int>(options: const [(0, 'Scan QR'), (1, 'Enter code'), (2, 'Not at home')], value: _method, onChanged: (v) => setState(() => _method = v)),
        const Gap(16),
        if (_method == 0)
          GestureDetector(
            onTap: () => setState(() => _scanned = true),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              height: 230,
              decoration: BoxDecoration(
                color: _scanned ? c.okSoft : c.surface2,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: _scanned ? c.ok : c.primary, width: 2),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(_scanned ? Icons.check_circle_rounded : Icons.qr_code_scanner_rounded, size: 58, color: _scanned ? c.ok : c.primary),
                const Gap(10),
                Text(_scanned ? 'QR matched · $first, order #JL-3012${widget.no}' : "Point at the QR in $first's app (tap to simulate)",
                    textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
              ]),
            ),
          )
        else if (_method == 1) ...[
          FieldLabel("4-digit handover code from $first"),
          TextField(
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 4,
            textAlign: TextAlign.center,
            style: sora(28, color: c.text).copyWith(letterSpacing: 16),
            onChanged: (v) => setState(() => _code = v),
            decoration: fieldDecoration(context, hint: '••••'),
          ),
        ] else ...[
          AppCard(
            onTap: () => setState(() => _photo = !_photo),
            child: SizedBox(
              height: 130,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(_photo ? Icons.check_circle_rounded : Icons.photo_camera_outlined, size: 34, color: _photo ? c.ok : c.muted),
                const Gap(8),
                Text(_photo ? 'Photo added' : 'Photo of the can at the door (required)', style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
              ]),
            ),
          ),
          Hint('Your GPS location is saved with the photo. $first is told the can was left at the door.', icon: Icons.location_on_outlined),
        ],
        const Gap(14),
        AppCard(
          child: Column(children: [
            Row(children: [Expanded(child: Text('Cans delivered', style: TextStyle(fontWeight: FontWeight.w500, color: c.text))), Stepper2(value: _cans, min: 1, max: 9, onChanged: (v) => setState(() => _cans = v))]),
            const Gap(10),
            Row(children: [Expanded(child: Text('Empty cans collected', style: TextStyle(fontWeight: FontWeight.w500, color: c.text))), Stepper2(value: _empties, min: 0, max: 9, onChanged: (v) => setState(() => _empties = v))]),
            if (_empties < _cans) const Hint("Fewer empties than cans: the customer's jar balance will be flagged.", icon: Icons.flag_outlined),
          ]),
        ),
        Hint('$first gets a notification and ${rules.issueWindowHours} hours to report a problem. Your pay sits in Processing for the same ${rules.issueWindowHours} hours.', icon: Icons.schedule_rounded),
      ],
    );
  }
}

// =====================================================================
// P4 Customer issue
// =====================================================================
class PartnerIssueScreen extends StatefulWidget {
  const PartnerIssueScreen({super.key});
  @override
  State<PartnerIssueScreen> createState() => _PartnerIssueScreenState();
}

class _PartnerIssueScreenState extends State<PartnerIssueScreen> {
  int _fix = 0;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AppPage(
      title: 'Issue reported',
      subtitle: 'Ticket #JL-2058',
      bottom: FilledButton(
        onPressed: () {
          toast(context, 'Response sent to Vikram');
          context.pop();
        },
        child: const Text('Send response'),
      ),
      children: [
        const AppCard(child: RowTile(leading: Avatar('VD'), title: 'Vikram Desai', subtitle: 'Delivered 9:12 AM · reported 10:40 AM', trailing: Pill('Leaking jar', tone: Tone.danger))),
        const Gap(12),
        Container(
          height: 150,
          decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(16)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.image_outlined, color: c.muted, size: 30), const Muted("Customer's photo")]),
        ),
        const Gap(10),
        Text('"The jar was leaking from the bottom when I lifted it."', style: TextStyle(fontSize: 15, color: c.text, height: 1.4)),
        const Gap(12),
        AppCard(color: c.goldSoft, child: const RowTile(icon: Icons.schedule_rounded, tone: Tone.gold, title: '₹66 on hold', subtitle: 'Released when the issue is resolved')),
        const FieldLabel('How will you fix it?'),
        for (final (i, t, sub) in const [
          (0, 'Replace on next delivery', 'Tomorrow, no extra trip'),
          (1, 'Replace today', 'Extra trip, before 6 PM'),
          (2, 'I disagree', 'Send a photo; JalLink support decides'),
        ])
          OptionCard(title: t, subtitle: sub, selected: _fix == i, onTap: () => setState(() => _fix = i)),
        const Hint('No response in 2 hours sends this to JalLink support automatically.'),
      ],
    );
  }
}

// =====================================================================
// New customer request (fleet owner accepts or declines)
// =====================================================================
class _NewCustomerRequest extends ConsumerWidget {
  const _NewCustomerRequest({this.request});
  /// Online: the server's request. Offline demo: read from the local connection.
  final PartnerRequest? request;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conn = ref.watch(connectionProvider);
    final riders = ref.watch(appProvider.select((s) => s.riders));
    final r = request;
    final customer = r?.customer ?? conn.customerName;
    final addressText = r?.address ?? (conn.address == null ? '' : '${conn.address!.line1}, ${conn.address!.area}');
    final floor = r?.floor ?? conn.address?.floor ?? 0;
    final left = (r?.respondBy ?? conn.respondBy!).difference(DateTime.now());
    final floorText = floor == 0 ? 'Ground floor' : 'Floor $floor';
    final premium = (r?.tier ?? conn.tier) == Tier.premium;
    final planJars = r?.planJars ?? conn.planJars;
    final amountHeld = r?.amountHeld ?? conn.amountHeld;

    Future<void> accept() async {
      final rider = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        backgroundColor: Colors.white,
        builder: (ctx) => Theme(data: AppTheme.light, child: SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Who delivers to this customer?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF0D2440))),
            ),
            for (final r in riders)
              ListTile(
                leading: const CircleAvatar(child: Icon(Icons.two_wheeler_rounded)),
                title: Text(r.isYou ? '${r.name} (You)' : r.name),
                subtitle: Text('${r.route} · ${r.assigned} bottles today'),
                onTap: () => Navigator.pop(ctx, r.name),
              ),
            const SizedBox(height: 12),
          ]),
        )),
      );
      if (rider == null) return;
      if (r != null) {
        final memberId = riders.firstWhere((x) => x.name == rider).id;
        final ok = await ref.read(appProvider.notifier).acceptCustomer(r.id, memberId ?? '');
        if (ok && context.mounted) toast(context, '$customer added · first delivery tomorrow by ${rider.split(' ').first}');
        return;
      }
      ref.read(connectionProvider.notifier).accept(rider);
      if (context.mounted) toast(context, '$customer added · first delivery tomorrow by ${rider.split(' ').first}');
    }

    Future<void> decline() async {
      const reasons = ['Capacity full', 'Outside my area', 'Floor not served', 'Other'];
      final reason = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        backgroundColor: Colors.white,
        builder: (ctx) => Theme(data: AppTheme.light, child: SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Why are you declining?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF0D2440))),
            ),
            for (final x in reasons) ListTile(title: Text(x), onTap: () => Navigator.pop(ctx, x)),
            const SizedBox(height: 12),
          ]),
        )),
      );
      if (reason == null) return;
      if (r != null) {
        final ok = await ref.read(appProvider.notifier).declineCustomer(r.id, reason);
        if (ok && context.mounted) toast(context, 'Declined. The customer\'s payment hold is released.');
        return;
      }
      ref.read(connectionProvider.notifier).decline(reason);
      if (context.mounted) toast(context, 'Declined. The customer\'s payment hold is released.');
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: JalColors.cyan, width: 1.6),
        gradient: const LinearGradient(colors: [Color(0xFF0B3350), Color(0xFF0A2540)]),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.person_add_alt_1_rounded, color: JalColors.cyan, size: 28),
          const SizedBox(width: 10),
          Expanded(child: Text('New customer request', style: sora(17, color: Colors.white))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: const Color(0xFF3A2E0D), borderRadius: BorderRadius.circular(8)),
            child: Text(left.isNegative ? 'Expiring' : '${left.inHours}h ${left.inMinutes % 60}m left',
                style: const TextStyle(color: Color(0xFFF5C451), fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ]),
        const Gap(10),
        Text(customer, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
        Text(addressText, style: const TextStyle(color: _soft, fontSize: 13)),
        const Gap(8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _chip(Icons.stairs_rounded, floorText),
          _chip(Icons.water_drop_rounded, '$planJars bottles · ${premium ? 'Premium' : 'Standard'}'),
          _chip(Icons.near_me_rounded, 'Inside your service area'),
          _chip(Icons.payments_rounded, '${rs(amountHeld)} paid (held)'),
        ]),
        const Gap(12),
        Row(children: [
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Color(0xFF8FA6BD)), minimumSize: const Size.fromHeight(46)),
              onPressed: decline,
              child: const Text('Decline'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: GradButton(label: 'Accept & assign', height: 46, onTap: accept)),
        ]),
        const Gap(6),
        const Text('If you don\'t answer in time, the request expires and the customer can choose another partner.',
            style: TextStyle(color: _soft, fontSize: 11.5)),
      ]),
    );
  }

  Widget _chip(IconData i, String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(color: const Color(0xFF0A1C33), borderRadius: BorderRadius.circular(8), border: Border.all(color: _cardLine)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(i, color: JalColors.cyan, size: 14),
          const SizedBox(width: 5),
          Text(t, style: const TextStyle(color: Colors.white, fontSize: 12)),
        ]),
      );
}

class _StartingTomorrow extends ConsumerWidget {
  const _StartingTomorrow({this.item});
  /// Online: (customer, address, floor, rider, firstDelivery).
  final (String, String, int, String, String)? item;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conn = ref.watch(connectionProvider);
    final x = item;
    final a = conn.address;
    final who = x?.$1 ?? conn.customerName;
    final when = x != null ? dayShort(DateTime.parse(x.$5)) : (conn.firstDelivery == null ? 'soon' : dayShort(conn.firstDelivery!));
    final line = x != null
        ? '${x.$2} · ${x.$3 == 0 ? 'Ground floor' : 'Floor ${x.$3}'} · rider ${x.$4}'
        : '${a?.line1 ?? ''} · ${a == null ? '' : (a.floor == 0 ? 'Ground floor' : 'Floor ${a.floor}')} · rider ${conn.rider ?? ''}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFF0E3A2C), borderRadius: BorderRadius.circular(16), border: Border.all(color: _green)),
      child: Row(children: [
        const Icon(Icons.fiber_new_rounded, color: _green, size: 34),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Starting $when: $who', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            Text(line, style: const TextStyle(color: _soft, fontSize: 12.5)),
            const Text('First visit: confirm the pin and landmark, then scan the customer\'s QR.', style: TextStyle(color: _soft, fontSize: 11.5)),
          ]),
        ),
      ]),
    );
  }
}
