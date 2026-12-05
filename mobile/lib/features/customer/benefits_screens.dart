import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_state.dart';
import '../../data/models.dart';
import '../../data/sample_data.dart';

// Shared dark-card look for the Benefits flow.
const _card = Color(0xFF0C2445);
const _cardLine = Color(0xFF1B3D63);
const _green = Color(0xFF22C55E);
const _gold = Color(0xFFF5C451);

BoxDecoration _darkBox({Color border = _cardLine, Color color = _card, double width = 1}) =>
    BoxDecoration(color: color, borderRadius: BorderRadius.circular(16), border: Border.all(color: border, width: width));

int _receivedTotal(AppState s) => s.credits.where((e) => e.amount > 0).fold(0, (a, e) => a + e.amount);
int _usedTotal(AppState s) => s.credits.where((e) => e.amount < 0).fold(0, (a, e) => a - e.amount);
int _givenCount(AppState s) => s.giveSlots.where((x) => x.status != 'open').length;

Color _avatarColor(String name) {
  const palette = [Color(0xFFF0506E), Color(0xFF2F6BF0), Color(0xFF8B5CF6), Color(0xFFF5A524), Color(0xFFD946EF), Color(0xFF14B8A6)];
  return palette[name.codeUnits.fold(0, (a, b) => a + b) % palette.length];
}

String _initialsOf(String name) {
  final p = name.trim().split(RegExp(r'\s+'));
  return (p.first[0] + (p.length > 1 ? p.last[0] : '')).toUpperCase();
}

// =====================================================================
// 1  My Benefits (Overview / Levels / Rewards / History)
// =====================================================================
class BenefitsScreen extends ConsumerStatefulWidget {
  const BenefitsScreen({super.key});
  @override
  ConsumerState<BenefitsScreen> createState() => _BenefitsScreenState();
}

class _BenefitsScreenState extends ConsumerState<BenefitsScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    return TabPage(
      onRefresh: ref.read(appProvider.notifier).refreshQuiet,
      children: [
        Row(children: [
          const JalLogo(size: 20),
          const Spacer(),
          NotifBell(count: s.pendingRequests.length, onTap: () => context.push('/c/notifications')),
        ]),
        const Gap(10),
        Text('My Benefits', style: sora(26, color: Colors.white)),
        const Text('Manage your referral levels, benefits and rewards.', style: TextStyle(color: Color(0xFFC9D6E4), fontSize: 13.5)),
        const Gap(12),
        TabPills(labels: const ['Overview', 'Levels', 'Rewards', 'History'], selected: _tab, onTap: (i) => setState(() => _tab = i)),
        const Gap(12),
        if (!s.jallinkBenefits) ...[
          _DirectNotice(onSwitch: () => ref.read(appProvider.notifier).setJallinkBenefits(true)),
          const Gap(12),
        ],
        ...switch (_tab) {
          0 => _overview(s),
          1 => _levels(s),
          2 => _rewards(s),
          _ => _history(s),
        },
      ],
    );
  }

  List<Widget> _overview(AppState s) => [
        _TotalBenefitCard(available: s.creditAvailable, received: _receivedTotal(s), used: _usedTotal(s)),
        const Gap(12),
        _LevelsSummaryCard(given: _givenCount(s), received: s.takeUsed),
        if (s.pendingRequests.isNotEmpty) ...[
          const Gap(12),
          _PendingRequestBanner(from: s.pendingRequests.first.$2, level: s.pendingRequests.first.$3, onTap: () => context.push('/c/invite/received')),
        ],
        const Gap(14),
        Text('Quick Actions', style: sora(18, color: Colors.white)),
        const Gap(10),
        Row(children: [
          Expanded(
            child: _QuickAction(
              icon: Icons.send_rounded,
              title: 'Give a Level',
              sub: '(Send Request)',
              highlight: true,
              onTap: s.jallinkBenefits ? () => context.push('/c/invite') : null,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _QuickAction(
              icon: Icons.person_add_alt_1_rounded,
              title: 'Request a Level',
              sub: '(Ask from Others)',
              onTap: s.jallinkBenefits ? () => context.push('/c/levels/recipient?ask=1') : null,
            ),
          ),
        ]),
      ];

  List<Widget> _levels(AppState s) => [
        _LevelsSummaryCard(given: _givenCount(s), received: s.takeUsed),
        const Gap(12),
        _NavRow(icon: Icons.groups_rounded, title: 'Levels Given to Others', sub: '${_givenCount(s)} of 3 used', onTap: () => context.push('/c/slots')),
        const Gap(10),
        _NavRow(icon: Icons.download_rounded, title: 'Levels Received from Others', sub: '${s.takeUsed} of 10 received', onTap: () => context.push('/c/slots?tab=received')),
        const Gap(10),
        _NavRow(icon: Icons.info_outline_rounded, title: 'How levels work', sub: 'Give up to 3 · receive up to 10 · 5% each', onTap: () => _howItWorks(context)),
      ];

  List<Widget> _rewards(AppState s) => [
        _TotalBenefitCard(available: s.creditAvailable, received: _receivedTotal(s), used: _usedTotal(s)),
        const Gap(12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: _darkBox(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('How your credit is used', style: sora(16, color: Colors.white)),
            const Gap(8),
            const _Check('Credit comes off your next plan automatically.'),
            const _Check('You can turn it off at checkout.'),
            const _Check('Credit never expires while your plan is active.'),
          ]),
        ),
        const Gap(12),
        GradButton(label: 'View Credit History', icon: Icons.receipt_long_rounded, onTap: () => context.push('/c/credit')),
      ];

  List<Widget> _history(AppState s) => [
        Container(
          decoration: _darkBox(),
          child: Column(children: [
            for (var i = 0; i < s.credits.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: _cardLine),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: (s.credits[i].amount > 0 ? _green : const Color(0xFFF05252)).withValues(alpha: 0.18),
                  child: Icon(s.credits[i].amount > 0 ? Icons.south_west_rounded : Icons.north_east_rounded,
                      color: s.credits[i].amount > 0 ? _green : const Color(0xFFF05252), size: 20),
                ),
                title: Text(s.credits[i].title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14.5)),
                subtitle: Text(s.credits[i].detail, style: const TextStyle(color: Color(0xFFB7C8DA), fontSize: 12.5)),
                trailing: Text('${s.credits[i].amount > 0 ? '+' : '−'}${rs(s.credits[i].amount.abs())}',
                    style: TextStyle(fontWeight: FontWeight.w700, color: s.credits[i].amount > 0 ? _green : const Color(0xFFF05252))),
              ),
            ],
          ]),
        ),
      ];
}

void _howItWorks(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => Theme(
        data: AppTheme.light,
        child: const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('How referral levels work', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Color(0xFF0D2440))),
            SizedBox(height: 10),
            Text(
              '• You can give up to 3 levels. Each level gives the receiver 5% off their plan.\n'
              '• You can receive up to 10 levels from others.\n'
              '• A level stays active while the giver\'s paid plan is active.\n'
              '• Credit comes off your next plan automatically.',
              style: TextStyle(fontSize: 14.5, height: 1.55, color: Color(0xFF34495E)),
            ),
          ]),
        ),
      ),
    );

class _DirectNotice extends StatelessWidget {
  const _DirectNotice({required this.onSwitch});
  final VoidCallback onSwitch;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: _darkBox(border: _gold),
        child: Row(children: [
          const Icon(Icons.info_rounded, color: _gold),
          const SizedBox(width: 10),
          const Expanded(child: Text('You chose Direct Delivery. Switch to JalLink Benefits to give and receive levels.', style: TextStyle(color: Colors.white, fontSize: 13))),
          TextButton(onPressed: onSwitch, child: const Text('Switch', style: TextStyle(color: JalColors.cyan, fontWeight: FontWeight.w700))),
        ]),
      );
}

class _TotalBenefitCard extends StatelessWidget {
  const _TotalBenefitCard({required this.available, required this.received, required this.used});
  final int available, received, used;
  @override
  Widget build(BuildContext context) {
    Widget cell(String label, int v) => Expanded(
          child: Column(children: [
            Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF3A2A05), fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(rs(v), style: sora(26, color: const Color(0xFF1652C8), weight: FontWeight.w800)),
          ]),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFF4C9), Color(0xFFFFE9A6), Color(0xFFFFF7DD)]),
      ),
      child: Column(children: [
        Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: const Color(0xFF3A2A05), borderRadius: BorderRadius.circular(10)),
            child: const Icon(Icons.redeem_rounded, color: _gold, size: 22),
          ),
          const SizedBox(width: 10),
          Text('Total Referral Benefit', style: sora(17, color: const Color(0xFF1B1405))),
          const SizedBox(width: 6),
          GestureDetector(onTap: () => _howItWorks(context), child: const Icon(Icons.info_outline_rounded, size: 18, color: Color(0xFF1652C8))),
        ]),
        const Gap(10),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(12)),
          child: IntrinsicHeight(
            child: Row(children: [
              cell('Available', available),
              const VerticalDivider(color: Color(0xFFE2D5A8), width: 1),
              cell('Total Received', received),
              const VerticalDivider(color: Color(0xFFE2D5A8), width: 1),
              cell('Used in Plans', used),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _LevelsSummaryCard extends StatelessWidget {
  const _LevelsSummaryCard({required this.given, required this.received});
  final int given, received;
  @override
  Widget build(BuildContext context) {
    Widget tile({required Color bg, required Color iconBg, required IconData icon, required String title, required String value, required String sub, required VoidCallback onTap}) => Expanded(
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  CircleAvatar(radius: 14, backgroundColor: iconBg, child: Icon(icon, size: 16, color: Colors.white)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(children: [
                      Text(title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF0D2440))),
                      Text(value, style: sora(24, color: const Color(0xFF0D2440), weight: FontWeight.w800)),
                      Text(sub, style: const TextStyle(fontSize: 12, color: Color(0xFF0D2440))),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _darkBox(),
      child: Column(children: [
        Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: const Color(0xFF123A5C), borderRadius: BorderRadius.circular(10)),
            child: const Icon(Icons.link_rounded, color: JalColors.cyan),
          ),
          const SizedBox(width: 10),
          Text('My Referral Levels', style: sora(17, color: Colors.white)),
          const SizedBox(width: 6),
          GestureDetector(onTap: () => _howItWorks(context), child: const Icon(Icons.info_outline_rounded, size: 18, color: JalColors.cyan)),
        ]),
        const Gap(10),
        Row(children: [
          tile(
            bg: const Color(0xFFE3F8EA),
            iconBg: const Color(0xFF16A34A),
            icon: Icons.north_east_rounded,
            title: 'Levels Given',
            value: '$given / 3',
            sub: '(5% each)',
            onTap: () => context.push('/c/slots'),
          ),
          const SizedBox(width: 10),
          tile(
            bg: const Color(0xFFDDEEFE),
            iconBg: const Color(0xFF1F63E6),
            icon: Icons.south_rounded,
            title: 'Levels Received',
            value: '$received / 10',
            sub: '(Max 10)',
            onTap: () => context.push('/c/slots?tab=received'),
          ),
        ]),
      ]),
    );
  }
}

class _PendingRequestBanner extends StatelessWidget {
  const _PendingRequestBanner({required this.onTap, required this.from, required this.level});
  final VoidCallback onTap;
  final String from;
  final int level;
  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xFF2A1F5C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFF8B5CF6))),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              const Icon(Icons.redeem_rounded, color: Color(0xFFC4B5FD), size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('New Level Request', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  Text('$from wants to give you Level $level', style: const TextStyle(color: Color(0xFFD9D2FF), fontSize: 12.5)),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: Colors.white),
            ]),
          ),
        ),
      );
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.title, required this.sub, this.onTap, this.highlight = false});
  final IconData icon;
  final String title, sub;
  final VoidCallback? onTap;
  final bool highlight;
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onTap == null ? 0.5 : 1,
        child: Material(
          color: _card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: highlight ? _gold : _cardLine, width: highlight ? 2 : 1)),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox(
              height: 104,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, color: JalColors.cyan, size: 34),
                const Gap(6),
                Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14)),
                Text(sub, style: const TextStyle(color: Color(0xFFC9D6E4), fontSize: 12.5)),
              ]),
            ),
          ),
        ),
      );
}

class _NavRow extends StatelessWidget {
  const _NavRow({required this.icon, required this.title, required this.sub, required this.onTap});
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: _card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: _cardLine)),
        child: ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          onTap: onTap,
          leading: CircleAvatar(backgroundColor: const Color(0xFF123A5C), child: Icon(icon, color: JalColors.cyan)),
          title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          subtitle: Text(sub, style: const TextStyle(color: Color(0xFFB7C8DA))),
          trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white),
        ),
      );
}

class _Check extends StatelessWidget {
  const _Check(this.text, {this.dark = true});
  final String text;
  final bool dark;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.check_circle_rounded, color: _green, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(color: dark ? Colors.white : const Color(0xFF0D2440), fontSize: 13.5, height: 1.35))),
        ]),
      );
}

// =====================================================================
// 2  Give a Referral Level — select level
// =====================================================================
class GiveLevelScreen extends ConsumerStatefulWidget {
  const GiveLevelScreen({super.key});
  @override
  ConsumerState<GiveLevelScreen> createState() => _GiveLevelScreenState();
}

class _GiveLevelScreenState extends ConsumerState<GiveLevelScreen> {
  int? _pick;

  @override
  Widget build(BuildContext context) {
    final slots = ref.watch(appProvider.select((s) => s.giveSlots));
    final firstOpen = slots.indexWhere((x) => x.status == 'open');
    final pick = _pick ?? (firstOpen < 0 ? null : firstOpen);
    return AppPage(
      dark: true,
      title: 'Give a Referral Level',
      bottom: GradButton(label: 'Continue', onTap: pick == null ? null : () => context.push('/c/levels/recipient?level=${pick + 1}')),
      children: [
        Text('Select a Level to Give', textAlign: TextAlign.center, style: sora(20, color: Colors.white)),
        const Gap(6),
        const Text('You can give up to 3 levels. Each level gives 5% benefit to the receiver.',
            textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFC9D6E4), fontSize: 13.5, height: 1.4)),
        const Gap(16),
        for (var i = 0; i < slots.length; i++) _levelCard(i, slots[i], pick == i),
        if (firstOpen < 0)
          const InfoBox('You have given all 3 levels. A level opens again when its receiver\'s plan ends.', tone: Tone.gold),
      ],
    );
  }

  Widget _levelCard(int i, SlotUse slot, bool selected) {
    final open = slot.status == 'open';
    final waiting = slot.status == 'waiting';
    final border = open ? const Color(0xFFA78BFA) : (waiting ? _gold : _green);
    final bg = open ? const Color(0xFF241D5C) : (waiting ? const Color(0xFF3A2E0D) : const Color(0xFF0E3A2C));
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: border, width: open && selected ? 2.4 : 1.4)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: open ? () => setState(() => _pick = i) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    TextSpan(text: 'Level ${i + 1}   ', style: sora(18, color: Colors.white)),
                    const TextSpan(text: '(5% Benefit)', style: TextStyle(color: Colors.white, fontSize: 15)),
                  ])),
                  const Gap(8),
                  Text(
                    open ? 'Available to Give' : (waiting ? 'Request sent to: ${slot.name}\n(${slot.detail})' : 'Given to: ${slot.name}\n(${slot.detail})'),
                    style: const TextStyle(color: Color(0xFFD5E3F1), fontSize: 14, height: 1.4),
                  ),
                ]),
              ),
              if (open)
                Icon(selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: const Color(0xFFC4B5FD), size: 28)
              else if (waiting)
                const Pill('Pending', tone: Tone.gold)
              else
                const Icon(Icons.check_circle_rounded, color: _green, size: 28),
            ]),
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// 3  Select recipient (contacts or number)
// =====================================================================
class SelectRecipientScreen extends StatefulWidget {
  const SelectRecipientScreen({super.key});
  @override
  State<SelectRecipientScreen> createState() => _SelectRecipientScreenState();
}

class _SelectRecipientScreenState extends State<SelectRecipientScreen> {
  int _mode = 0;
  int _picked = 1;
  final _search = TextEditingController();
  final _number = TextEditingController();
  final _name = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    _number.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = GoRouterState.of(context).uri.queryParameters;
    final ask = q['ask'] == '1';
    final level = q['level'] ?? '3';
    final list = Sample.contacts.where((c) => c.$1.toLowerCase().contains(_search.text.toLowerCase())).toList();
    final validNumber = RegExp(r'^[6-9][0-9]{9}$').hasMatch(_number.text);
    final canSend = _mode == 0 ? list.isNotEmpty && _picked < list.length : validNumber;

    InputDecoration dec(String hint, {Widget? prefix}) => InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: Color(0xFF8FA6BD)),
          prefixIcon: prefix,
          filled: true,
          fillColor: _card,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _cardLine)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: JalColors.cyan, width: 1.5)),
        );

    return AppPage(
      dark: true,
      title: ask ? 'Request a Level' : 'Select Recipient',
      bottom: GradButton(
        label: 'Send Request',
        onTap: !canSend
            ? null
            : () {
                final name = _mode == 0 ? list[_picked].$1 : (_name.text.trim().isEmpty ? '+91 ${_number.text}' : _name.text.trim());
                final phone = _mode == 0 ? list[_picked].$2 : '+91 ${_number.text}';
                context.push(Uri(path: '/c/levels/send', queryParameters: {'to': name, 'phone': phone, 'level': level, if (ask) 'ask': '1'}).toString());
              },
      ),
      children: [
        TabPills(labels: const ['From Contacts', 'Enter Number'], selected: _mode, onTap: (i) => setState(() => _mode = i)),
        const Gap(12),
        if (_mode == 0) ...[
          TextField(
            controller: _search,
            style: const TextStyle(color: Colors.white),
            onChanged: (_) => setState(() => _picked = 0),
            decoration: dec('Search your contacts...', prefix: const Icon(Icons.search_rounded, color: Color(0xFFC9D6E4))),
          ),
          const Gap(10),
          for (var i = 0; i < list.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: i == _picked ? const Color(0xFF123A66) : _card,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: i == _picked ? JalColors.cyan : _cardLine)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _picked = i),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(children: [
                      CircleAvatar(radius: 22, backgroundColor: Color(list[i].$3), child: Text(_initialsOf(list[i].$1), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(list[i].$1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15)),
                          Text(list[i].$2, style: const TextStyle(color: Color(0xFFC9D6E4), fontSize: 13.5)),
                        ]),
                      ),
                      RadioDot(selected: i == _picked, color: JalColors.cyan),
                    ]),
                  ),
                ),
              ),
            ),
          if (list.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('No contacts match.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFC9D6E4)))),
        ] else ...[
          const Text('Mobile number', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          const Gap(8),
          TextField(
            controller: _number,
            keyboardType: TextInputType.phone,
            maxLength: 10,
            style: const TextStyle(color: Colors.white, fontSize: 17, letterSpacing: 1),
            onChanged: (_) => setState(() {}),
            decoration: dec('10-digit number', prefix: const Padding(padding: EdgeInsets.fromLTRB(14, 14, 8, 14), child: Text('+91', style: TextStyle(color: Colors.white, fontSize: 17)))),
          ),
          const Text('Name (optional)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          const Gap(8),
          TextField(controller: _name, style: const TextStyle(color: Colors.white), textCapitalization: TextCapitalization.words, decoration: dec('Their name')),
        ],
      ],
    );
  }
}

// =====================================================================
// 4  Send referral request — choose platform
// =====================================================================
class SendLevelScreen extends ConsumerStatefulWidget {
  const SendLevelScreen({super.key, required this.name});
  final String name;
  @override
  ConsumerState<SendLevelScreen> createState() => _SendLevelScreenState();
}

class _SendLevelScreenState extends ConsumerState<SendLevelScreen> {
  int _via = 0;
  static const _ways = [
    ('WhatsApp', Icons.chat_rounded, Color(0xFF25D366), null),
    ('Instagram', Icons.camera_alt_rounded, Color(0xFFE1306C), null),
    ('Facebook', Icons.facebook_rounded, Color(0xFF1877F2), null),
    ('JalLink App', Icons.water_drop_rounded, JalColors.cyan, '(In-App)'),
  ];

  @override
  Widget build(BuildContext context) {
    final q = GoRouterState.of(context).uri.queryParameters;
    final ask = q['ask'] == '1';
    final level = q['level'] ?? '3';
    final phone = q['phone'] ?? '';
    return AppPage(
      dark: true,
      title: ask ? 'Send Level Request' : 'Send Referral Request',
      bottom: GradButton(
        label: 'Send Request',
        onTap: () async {
          if (!ask && !await ref.read(appProvider.notifier).sendInvite(widget.name, phone: phone, channel: _ways[_via].$1)) return;
          if (!context.mounted) return;
          toast(context, 'Request sent to ${widget.name} via ${_ways[_via].$1}');
          context.go('/c/benefits');
        },
      ),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: _darkBox(color: const Color(0xFF0E2A4F)),
          child: Row(children: [
            CircleAvatar(radius: 26, backgroundColor: _avatarColor(widget.name), child: Text(_initialsOf(widget.name), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 18))),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.name, style: sora(18, color: Colors.white)),
                if (phone.isNotEmpty) Text(phone, style: const TextStyle(color: Color(0xFFC9D6E4), fontSize: 14.5)),
              ]),
            ),
          ]),
        ),
        const Gap(12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: const Color(0xFFE3F6FD)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const CircleAvatar(radius: 22, backgroundColor: Color(0xFF16A34A), child: Icon(Icons.link_rounded, color: Colors.white)),
              const SizedBox(width: 12),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(ask ? 'You are asking for' : 'You are sending', style: const TextStyle(color: Color(0xFF0D2440), fontSize: 13)),
                Text.rich(TextSpan(children: [
                  TextSpan(text: ask ? 'A Referral Level  ' : 'Level $level  ', style: sora(19, color: const Color(0xFF0D2440))),
                  const TextSpan(text: '(5% Benefit)', style: TextStyle(color: Color(0xFF0D2440), fontSize: 15)),
                ])),
              ]),
            ]),
            const Gap(8),
            Text(
              ask ? 'They can give you a level from their 3 slots. You get 5% referral benefit while their plan is active.' : 'This will give the receiver 5% referral benefit on their active paid plan.',
              style: const TextStyle(color: Color(0xFF34495E), fontSize: 13, height: 1.4),
            ),
          ]),
        ),
        const Gap(16),
        Text('Send Request Through', style: sora(17, color: Colors.white)),
        const Gap(10),
        GridView.count(
          padding: EdgeInsets.zero,
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.45,
          children: [
            for (var i = 0; i < _ways.length; i++)
              Material(
                color: i == _via ? const Color(0xFF123A66) : _card,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: i == _via ? JalColors.cyan : _cardLine, width: i == _via ? 2 : 1)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(() => _via = i),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(_ways[i].$2, color: _ways[i].$3, size: 40),
                    const Gap(6),
                    Text(_ways[i].$1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15)),
                    if (_ways[i].$4 != null) Text(_ways[i].$4!, style: const TextStyle(color: Color(0xFFC9D6E4), fontSize: 12)),
                  ]),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

// =====================================================================
// 5  Received a level request (receiver side)
// =====================================================================
class LevelRequestScreen extends ConsumerWidget {
  const LevelRequestScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctrl = ref.read(appProvider.notifier);
    final req = ref.watch(appProvider.select((s) => s.pendingRequests.firstOrNull));
    final from = req?.$2 ?? '';
    final level = req?.$3 ?? 3;
    Widget action(String label, IconData icon, Color bg, VoidCallback onTap, {String? sub, bool outline = false}) => Expanded(
          child: Material(
            color: outline ? _card : bg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: outline ? const Color(0xFF8FA6BD) : Colors.white24, width: 1.4)),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: SizedBox(
                height: 74,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(icon, color: Colors.white, size: 28),
                  Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                  if (sub != null) Text(sub, style: const TextStyle(color: Colors.white70, fontSize: 11)),
                ]),
              ),
            ),
          ),
        );
    return AppPage(
      dark: true,
      title: '',
      children: [
        const Center(child: JalLogo(size: 24)),
        const Gap(14),
        Text('You have a\nReferral Level Request!', textAlign: TextAlign.center, style: sora(23, color: Colors.white, height: 1.25)),
        const Gap(14),
        const Center(child: _GiftArt()),
        const Gap(12),
        Text(from, textAlign: TextAlign.center, style: sora(20, color: Colors.white)),
        const Text('wants to give you', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 17)),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: 'Level $level   ', style: sora(24, color: _gold)),
            const TextSpan(text: '(5% Benefit)', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w600)),
          ]),
          textAlign: TextAlign.center,
        ),
        const Gap(14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFFE3F6FD), borderRadius: BorderRadius.circular(14)),
          child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Benefit Details', style: TextStyle(color: Color(0xFF0D2440), fontWeight: FontWeight.w700, fontSize: 16)),
            _Check('You will get 5% plan cost reduction.', dark: false),
            _Check("Active while giver's paid plan is active.", dark: false),
            _Check('This will be counted in your received levels (up to 10).', dark: false),
          ]),
        ),
        const Gap(14),
        Row(children: [
          action('Accept', Icons.check_rounded, const Color(0xFF16A34A), () async {
            if (!await ctrl.acceptInvite() || !context.mounted) return;
            context.pushReplacement(Uri(path: '/c/levels/saved', queryParameters: {'from': from, 'level': '$level'}).toString());
          }),
          const SizedBox(width: 10),
          action('Decline', Icons.close_rounded, const Color(0xFFDC2626), () async {
            final ok = await confirmSheet(context, title: 'Decline this level?', body: '${from.split(' ').first} will be told you declined. They can give the level to someone else.', confirm: 'Decline', danger: true);
            if (!ok) return;
            if (!await ctrl.declineInvite()) return;
            if (context.mounted) {
              toast(context, 'Request declined');
              context.go('/c/benefits');
            }
          }),
          const SizedBox(width: 10),
          action('Save', Icons.bookmark_add_rounded, _card, () {
            ctrl.saveInviteForLater();
            toast(context, 'Saved. Find it in My Benefits.');
            context.go('/c/benefits');
          }, sub: '(for later)', outline: true),
        ]),
      ],
    );
  }
}

class _GiftArt extends StatelessWidget {
  const _GiftArt();
  @override
  Widget build(BuildContext context) {
    const confetti = [
      (-0.9, -0.7, Color(0xFFF5C451)), (0.85, -0.8, Color(0xFFF472B6)), (-0.75, 0.6, Color(0xFF60A5FA)),
      (0.9, 0.4, Color(0xFFF5C451)), (-0.3, -1.0, Color(0xFFA78BFA)), (0.35, -1.0, Color(0xFFF5C451)),
    ];
    return SizedBox(
      width: 180,
      height: 130,
      child: Stack(alignment: Alignment.center, children: [
        for (final (x, y, col) in confetti)
          Align(alignment: Alignment(x, y), child: Transform.rotate(angle: x * 2, child: Container(width: 6, height: 14, decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(3))))),
        Container(
          width: 110,
          height: 100,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFA78BFA), Color(0xFF6D28D9)]),
            boxShadow: [BoxShadow(color: const Color(0xFF8B5CF6).withValues(alpha: 0.5), blurRadius: 24)],
          ),
          child: Stack(alignment: Alignment.center, children: [
            Container(width: 16, color: const Color(0xFFDDD6FE)),
            Container(height: 16, color: const Color(0xFFDDD6FE)),
            const CircleAvatar(radius: 22, backgroundColor: Colors.white, child: Icon(Icons.water_drop_rounded, color: Color(0xFF1F8FE6), size: 28)),
          ]),
        ),
      ]),
    );
  }
}

// =====================================================================
// 6  Level saved
// =====================================================================
class LevelSavedScreen extends ConsumerWidget {
  const LevelSavedScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(appProvider.select((s) => s.name));
    final q = GoRouterState.of(context).uri.queryParameters;
    final from = q['from'] ?? 'Hardik Vaghasiya';
    Widget person(String name, String role, Color col) => Column(children: [
          CircleAvatar(radius: 26, backgroundColor: col, child: Text(_initialsOf(name), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 18))),
          const Gap(6),
          Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          Text('($role)', style: const TextStyle(color: Color(0xFFC9D6E4), fontSize: 12.5)),
        ]);
    return AppPage(
      dark: true,
      title: '',
      bottom: GradButton(label: 'Done', onTap: () => context.go('/c/benefits')),
      children: [
        const Gap(10),
        Center(
          child: SizedBox(
            width: 170,
            height: 150,
            child: Stack(alignment: Alignment.center, children: [
              for (var i = 0; i < 12; i++)
                Transform.rotate(
                  angle: i * 0.5236,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Container(width: 4, height: 14, decoration: BoxDecoration(color: [_gold, const Color(0xFFF472B6), const Color(0xFF60A5FA)][i % 3], borderRadius: BorderRadius.circular(2))),
                  ),
                ),
              Container(
                width: 104,
                height: 104,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(colors: [Color(0xFF4ADE80), Color(0xFF16A34A)]),
                  border: Border.all(color: Colors.white, width: 4),
                ),
                child: const Icon(Icons.check_rounded, color: Colors.white, size: 66),
              ),
            ]),
          ),
        ),
        const Gap(12),
        Text('Referral Level Saved!', textAlign: TextAlign.center, style: sora(24, color: Colors.white)),
        const Gap(10),
        const Text('You have accepted', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFD5E3F1), fontSize: 16)),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: 'Level ${q['level'] ?? '3'}   ', style: sora(19, color: Colors.white)),
            const TextSpan(text: '(5% Benefit)', style: TextStyle(color: Colors.white, fontSize: 16)),
          ]),
          textAlign: TextAlign.center,
        ),
        const Gap(16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: _darkBox(),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            person(from, 'Giver', const Color(0xFFF5A524)),
            const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 30),
            person(me, 'Receiver', const Color(0xFF2F6BF0)),
          ]),
        ),
        const Gap(14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(14)),
          child: const Row(children: [
            Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 30),
            SizedBox(width: 10),
            Expanded(child: Text('The level has been successfully saved and is now active.', style: TextStyle(color: Color(0xFF0D2440), fontSize: 14))),
          ]),
        ),
      ],
    );
  }
}

// =====================================================================
// 7 / 8  My Referral Levels (Given / Received)
// =====================================================================
class MyLevelsScreen extends ConsumerStatefulWidget {
  const MyLevelsScreen({super.key, this.received = false});
  final bool received;
  @override
  ConsumerState<MyLevelsScreen> createState() => _MyLevelsScreenState();
}

class _MyLevelsScreenState extends ConsumerState<MyLevelsScreen> {
  late int _tab = widget.received ? 1 : 0;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final given = s.giveSlots.where((x) => x.status != 'open').toList();
    final received = s.levelsReceived;
    final left = 3 - given.length;

    return AppPage(
      dark: true,
      title: 'My Referral Levels',
      bottom: _tab == 0
          ? Material(
              color: left > 0 ? null : const Color(0xFFBFD3E6),
              borderRadius: BorderRadius.circular(14),
              child: left > 0
                  ? GradButton(label: 'Give a Level  ($left left)', onTap: () => context.push('/c/invite'))
                  : const SizedBox(
                      height: 54,
                      child: Center(
                        child: Text.rich(TextSpan(children: [
                          TextSpan(text: 'Give a Level   ', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: Color(0xFF34495E))),
                          TextSpan(text: '(No levels left)', style: TextStyle(fontSize: 14, color: Color(0xFF34495E))),
                        ])),
                      ),
                    ),
            )
          : null,
      children: [
        TabPills(labels: ['Levels Given (3)', 'Levels Received (10)'], selected: _tab, onTap: (i) => setState(() => _tab = i)),
        const Gap(12),
        Container(
          decoration: BoxDecoration(color: const Color(0xFFE6F6FD), borderRadius: BorderRadius.circular(16)),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: _tab == 0 ? const Color(0xFF0E3A2C) : const Color(0xFF1F63E6),
                  child: Icon(_tab == 0 ? Icons.groups_rounded : Icons.person_pin_rounded, color: _tab == 0 ? _green : Colors.white, size: 28),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_tab == 0 ? 'Levels Given to Others' : 'Levels Received from Others', style: sora(16.5, color: const Color(0xFF0D2440))),
                    Text(_tab == 0 ? '(${given.length} / 3)' : '(${s.takeUsed} / 10)', style: sora(22, color: const Color(0xFF0D2440))),
                    Text(
                      _tab == 0
                          ? (left == 0 ? 'You have given all 3 levels.' : 'You can give $left more level${left == 1 ? '' : 's'}.')
                          : 'You can receive up to 10 referral benefits.',
                      style: const TextStyle(color: Color(0xFF34495E), fontSize: 13),
                    ),
                  ]),
                ),
              ]),
            ),
            Container(
              color: Colors.white,
              child: Column(children: [
                if (_tab == 0)
                  for (var i = 0; i < given.length; i++) ...[
                    if (i > 0) const Divider(height: 1, color: Color(0xFFDCE5EF)),
                    _levelRow(
                      title: 'Level ${s.giveSlots.indexOf(given[i]) + 1}   (5%)',
                      line2: 'To: ${given[i].name}',
                      line3: given[i].detail,
                      trailing: given[i].status == 'waiting' ? const Pill('Pending', tone: Tone.gold, solid: true) : const _ActivePill(),
                    ),
                  ]
                else
                  for (var i = 0; i < (_all ? received.length : received.length.clamp(0, 4)); i++) ...[
                    if (i > 0) const Divider(height: 1, color: Color(0xFFDCE5EF)),
                    _levelRow(
                      title: 'From: ${received[i].$1}',
                      line2: '${received[i].$2}   (5%)',
                      line3: received[i].$3,
                      trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text.rich(TextSpan(children: [
                          TextSpan(text: rs(received[i].$4), style: sora(17, color: const Color(0xFF0D2440))),
                          const TextSpan(text: ' /month', style: TextStyle(color: Color(0xFF0D2440), fontSize: 12)),
                        ])),
                        const SizedBox(height: 4),
                        const _ActivePill(),
                      ]),
                    ),
                  ],
                if (_tab == 0 && given.isEmpty)
                  const Padding(padding: EdgeInsets.all(20), child: Text('You have not given any levels yet.', style: TextStyle(color: Color(0xFF5E7085)))),
              ]),
            ),
          ]),
        ),
        if (_tab == 1 && received.length > 4) ...[
          const Gap(12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Color(0xFFBFD3E6)),
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () => setState(() => _all = !_all),
            icon: const Icon(Icons.format_list_bulleted_rounded),
            label: Text(_all ? 'Show less' : 'View All (${received.length})'),
          ),
        ],
      ],
    );
  }

  Widget _levelRow({required String title, required String line2, required String line3, required Widget trailing}) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(color: Color(0xFF0D2440), fontWeight: FontWeight.w700, fontSize: 15)),
              Text(line2, style: const TextStyle(color: Color(0xFF0D2440), fontSize: 13.5)),
              Text(line3, style: const TextStyle(color: Color(0xFF34495E), fontSize: 12.5)),
            ]),
          ),
          trailing,
        ]),
      );
}

class _ActivePill extends StatelessWidget {
  const _ActivePill();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(color: const Color(0xFF16A34A), borderRadius: BorderRadius.circular(20)),
        child: const Text('Active', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
      );
}

// =====================================================================
// Credit history (light)
// =====================================================================
class CreditHistoryScreen extends ConsumerWidget {
  const CreditHistoryScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    return AppPage(
      title: 'Credit History',
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return AppCard(
            child: Row(children: [
              IconSquare(Icons.account_balance_wallet_rounded, color: c.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Muted('Available credit'),
                  Text(rs(s.creditAvailable), style: sora(24, color: c.text)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Muted('Received ${rs(_receivedTotal(s))}'),
                Muted('Used ${rs(_usedTotal(s))}'),
              ]),
            ]),
          );
        }),
        const SectionTitle('All entries'),
        ListGroup(children: [
          for (final e in s.credits)
            RowTile(
              icon: e.amount > 0 ? Icons.south_west_rounded : Icons.north_east_rounded,
              tone: e.amount > 0 ? Tone.ok : Tone.danger,
              title: e.title,
              subtitle: e.detail,
              trailing: Text('${e.amount > 0 ? '+' : '−'}${rs(e.amount.abs())}',
                  style: TextStyle(fontWeight: FontWeight.w700, color: e.amount > 0 ? context.c.ok : context.c.danger)),
            ),
        ]),
      ],
    );
  }
}
