import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/app_state.dart';
import 'today_screens.dart';

const _card = Color(0xFF0C2445);
const _cardLine = Color(0xFF1B3D63);
const _soft = Color(0xFFC9D6E4);
const _green = Color(0xFF22C55E);
const _gold = Color(0xFFF5C451);

const _bonusPerReferral = 100000; // ₹1,000 — admin setting partner_referral_bonus
const _bonusDays = 15; // admin setting partner_referral_days

/// Bank details packed as 'name|last4|holder|ifsc'.
String _bank(AppState s, int i) {
  final p = s.bank.split('|');
  return i < p.length ? p[i] : '';
}

int _bonusReceived(AppState s) => s.partnerReferrals.where((r) => r.$4 == 'Bonus Received').length * _bonusPerReferral;

BoxDecoration _box({Color color = _card, Color border = _cardLine}) =>
    BoxDecoration(color: color, borderRadius: BorderRadius.circular(16), border: Border.all(color: border));

// =====================================================================
// P7 My Benefits (partner referrals + monthly targets)
// =====================================================================
class PartnerBenefitsScreen extends ConsumerWidget {
  const PartnerBenefitsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final refs = ref.watch(appProvider).partnerReferrals;
    int n(String st) => refs.where((r) => r.$4 == st).length;
    const done = 3060, gold = 5100;

    Widget step(IconData icon, Color col, String t, String s) => Expanded(
          child: Column(children: [
            Icon(icon, color: col, size: 36),
            const Gap(6),
            Text(t, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
            Text(s, textAlign: TextAlign.center, style: const TextStyle(color: _soft, fontSize: 11.5)),
          ]),
        );
    Widget medal(Color col, String name, String rule, bool current) => Expanded(
          child: Column(children: [
            Icon(Icons.workspace_premium_rounded, color: col, size: 40),
            Text(name, style: TextStyle(color: Colors.white, fontWeight: current ? FontWeight.w800 : FontWeight.w600)),
            Text(rule, textAlign: TextAlign.center, style: const TextStyle(color: _soft, fontSize: 11.5)),
          ]),
        );
    Widget link(IconData icon, String title, String sub, VoidCallback onTap) => Material(
          color: _card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: _cardLine)),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                CircleAvatar(radius: 24, backgroundColor: const Color(0xFF0F3D4F), child: Icon(icon, color: _gold, size: 26)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                    Text(sub, style: const TextStyle(color: _soft, fontSize: 12.5)),
                  ]),
                ),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ]),
            ),
          ),
        );

    return TabPage(onRefresh: ref.read(appProvider.notifier).refreshQuiet, children: [
      const PartnerHeader(),
      const Gap(10),
      const PartnerTitleCard(title: 'My Benefits', subtitle: 'Your Rewards & Referral Program', icon: Icons.redeem_rounded),
      const Gap(10),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: _box(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Refer a Delivery Partner & Get', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15)),
                Text(rs(_bonusPerReferral), style: sora(38, color: const Color(0xFF34E0A1), weight: FontWeight.w800)),
                Text('Joining Bonus', style: sora(19, color: Colors.white)),
                const Gap(4),
                const Text('When your referred partner completes $_bonusDays eligible working days and verification.', style: TextStyle(color: _soft, fontSize: 12.5, height: 1.35)),
              ]),
            ),
            const _HandshakeArt(size: 110),
          ]),
          const Gap(14),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            step(Icons.groups_rounded, const Color(0xFF60A5FA), 'Refer Partner', 'Share your code'),
            const Padding(padding: EdgeInsets.only(top: 10), child: Icon(Icons.chevron_right_rounded, color: _soft)),
            step(Icons.calendar_month_rounded, const Color(0xFF60A5FA), 'He works $_bonusDays days', 'Completes eligible delivery days'),
            const Padding(padding: EdgeInsets.only(top: 10), child: Icon(Icons.chevron_right_rounded, color: _soft)),
            step(Icons.redeem_rounded, _gold, 'You get ${rs(_bonusPerReferral)}', 'After verification'),
          ]),
          const Gap(14),
          GradButton(label: 'Refer a Delivery Partner', icon: Icons.share_rounded, trailingIcon: Icons.chevron_right_rounded, onTap: () => context.push('/p/refer')),
        ]),
      ),
      const Gap(10),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: _box(),
        child: Column(children: [
          Row(children: [
            Expanded(child: Text('My Referral Summary', style: sora(17, color: Colors.white))),
            GestureDetector(
              onTap: () => context.push('/p/referrals'),
              child: const Row(children: [Text('View All', style: TextStyle(color: Colors.white, fontSize: 13)), Icon(Icons.chevron_right_rounded, color: Colors.white, size: 18)]),
            ),
          ]),
          const Gap(10),
          Row(children: [
            Expanded(child: StatTile(color: const Color(0xFF2563EB), icon: Icons.groups_rounded, value: '${refs.length}', label: 'Total\nReferred', onTap: () => context.push('/p/referrals'))),
            const SizedBox(width: 6),
            Expanded(child: StatTile(color: const Color(0xFF16A34A), icon: Icons.check_circle_rounded, value: '${n('Bonus Received')}', label: 'Bonus\nReceived', onTap: () => context.push('/p/referrals?f=1'))),
            const SizedBox(width: 6),
            Expanded(child: StatTile(color: const Color(0xFFD97706), icon: Icons.schedule_rounded, value: '${n('In Progress')}', label: 'In Progress', onTap: () => context.push('/p/referrals?f=2'))),
            const SizedBox(width: 6),
            Expanded(child: StatTile(color: const Color(0xFFDC2626), icon: Icons.cancel_rounded, value: '${n('Not Eligible')}', label: 'Not Eligible', onTap: () => context.push('/p/referrals?f=3'))),
          ]),
        ]),
      ),
      const Gap(10),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: _box(),
        child: Column(children: [
          Row(children: [
            Expanded(child: Text('My Targets & Rewards', style: sora(17, color: Colors.white))),
            GestureDetector(
              onTap: () => _targetsSheet(context),
              child: const Row(children: [Text('View Details', style: TextStyle(color: Colors.white, fontSize: 13)), Icon(Icons.chevron_right_rounded, color: Colors.white, size: 18)]),
            ),
          ]),
          const Gap(12),
          Row(children: [
            Container(
              width: 62,
              height: 62,
              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFFE5E7EB), Color(0xFF9CA3AF)])),
              child: const Icon(Icons.star_rounded, color: Colors.white, size: 36),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text('Silver Partner', style: sora(18, color: Colors.white)),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: const Color(0xFF1D4ED8), borderRadius: BorderRadius.circular(8)),
                    child: const Text('Current Level', style: TextStyle(color: Colors.white, fontSize: 11)),
                  ),
                ]),
                const Text('Monthly Delivery Target Progress', style: TextStyle(color: _soft, fontSize: 12.5)),
                const Gap(8),
                const Bar(done / gold, height: 10, gradient: cyanGradient),
                const Gap(6),
                Row(children: [
                  const Text.rich(TextSpan(children: [
                    TextSpan(text: '3,060', style: TextStyle(color: JalColors.cyan, fontWeight: FontWeight.w700)),
                    TextSpan(text: ' / 5,100 bottles', style: TextStyle(color: Colors.white)),
                  ])),
                  const Spacer(),
                  Text('${(done / gold * 100).round()}%', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ]),
              ]),
            ),
          ]),
          const Divider(color: _cardLine, height: 24),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            medal(const Color(0xFFCBD5E1), 'Silver', 'Start Here', true),
            const Padding(padding: EdgeInsets.only(top: 12), child: Icon(Icons.chevron_right_rounded, color: _soft)),
            medal(_gold, 'Gold', '5,100 bottles\nin 1 month', false),
            const Padding(padding: EdgeInsets.only(top: 12), child: Icon(Icons.chevron_right_rounded, color: _soft)),
            medal(const Color(0xFFA78BFA), 'Platinum', '5,100 bottles\nfor 3 consecutive months', false),
          ]),
        ]),
      ),
      const Gap(10),
      link(Icons.redeem_rounded, 'Rewards & Gifts', 'Gifts and special rewards you get when you hit a target.', () => _targetsSheet(context)),
      const Gap(8),
      link(Icons.emoji_events_rounded, 'My Achievements', 'Your past months, levels reached and rewards history.', () => toast(context, 'Achievements open here')),
    ]);
  }
}

void _targetsSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => const Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Targets & rewards', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Color(0xFF0D2440))),
          SizedBox(height: 10),
          Text(
            '• Silver: every new partner starts here.\n'
            '• Gold: deliver 5,100 bottles in one month.\n'
            '• Platinum: 5,100 bottles for 3 months in a row.\n'
            '• Rewards for each level are set by JalLink and shown here when announced.',
            style: TextStyle(fontSize: 14.5, height: 1.55, color: Color(0xFF34495E)),
          ),
        ]),
      ),
    );

/// Two partners shaking hands (drawn until the designer's illustration arrives).
class _HandshakeArt extends StatelessWidget {
  const _HandshakeArt({this.size = 110});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFF7CC8F5), Color(0xFF2B7BD8)])),
        child: Stack(alignment: Alignment.center, children: [
          Icon(Icons.handshake_rounded, color: Colors.white, size: size * 0.55),
          Positioned(
            top: size * 0.12,
            right: size * 0.14,
            child: CircleAvatar(radius: size * 0.11, backgroundColor: const Color(0xFF1D4ED8), child: Icon(Icons.check_rounded, color: Colors.white, size: size * 0.14)),
          ),
        ]),
      );
}

// =====================================================================
// P8 Refer a delivery partner
// =====================================================================
class ReferPartnerScreen extends StatelessWidget {
  const ReferPartnerScreen({super.key});
  static const _code = 'JLDP0123';
  @override
  Widget build(BuildContext context) {
    Widget share(IconData icon, Color col, String label) => Expanded(
          child: Material(
            color: const Color(0xFF0E2A4C),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: _cardLine)),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => toast(context, 'Opens $label with your code'),
              child: SizedBox(
                height: 82,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  CircleAvatar(radius: 20, backgroundColor: col, child: Icon(icon, color: Colors.white, size: 22)),
                  const Gap(6),
                  Text(label, style: const TextStyle(color: Colors.white, fontSize: 13)),
                ]),
              ),
            ),
          ),
        );
    const steps = [
      ('Share Your Code', 'Share your referral code with a new delivery partner.'),
      ('Partner Joins JalLink', 'He registers and completes verification.'),
      ('He Completes $_bonusDays Eligible Days', 'New partner completes $_bonusDays eligible working days.'),
      ('You Get ₹1,000 Bonus', 'After verification, ₹1,000 will be credited to your wallet.'),
    ];
    return AppPage(
      dark: true,
      title: 'Refer a Delivery Partner',
      children: [
        Container(
          height: 150,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), gradient: const LinearGradient(colors: [Color(0xFFDDEFFC), Color(0xFFF4FAFF)])),
          child: Row(children: [
            const _HandshakeArt(size: 120),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('Grow Together\nEarn Together', style: sora(20, color: const Color(0xFF1D3B8F), height: 1.15)),
                const Gap(6),
                Text('Introduce a new delivery partner to JalLink and get ${rs(_bonusPerReferral)} joining bonus.',
                    style: const TextStyle(color: Color(0xFF0D2440), fontSize: 12.5, height: 1.3)),
              ]),
            ),
          ]),
        ),
        const Gap(12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: _box(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Your Referral Code', style: sora(16, color: Colors.white)),
            const Gap(10),
            Row(children: [
              Expanded(
                child: Container(
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A1C33),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: JalColors.cyan.withValues(alpha: 0.7), width: 1.4),
                  ),
                  child: Text(_code, style: sora(22, color: Colors.white).copyWith(letterSpacing: 2)),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 52),
                  side: const BorderSide(color: _cardLine),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () {
                  Clipboard.setData(const ClipboardData(text: _code));
                  toast(context, 'Code copied');
                },
                icon: const Icon(Icons.copy_rounded, size: 20),
                label: const Text('Copy'),
              ),
            ]),
            const Gap(14),
            const Text('Share via', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            const Gap(8),
            Row(children: [
              share(Icons.chat_rounded, const Color(0xFF25D366), 'WhatsApp'),
              const SizedBox(width: 8),
              share(Icons.share_rounded, const Color(0xFF2563EB), 'Share'),
              const SizedBox(width: 8),
              share(Icons.sms_rounded, const Color(0xFF16A34A), 'SMS'),
              const SizedBox(width: 8),
              share(Icons.more_horiz_rounded, const Color(0xFF7C3AED), 'More'),
            ]),
          ]),
        ),
        const Gap(12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: _box(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('How It Works?', style: sora(16, color: Colors.white)),
            const Gap(10),
            for (var i = 0; i < steps.length; i++)
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Column(children: [
                    CircleAvatar(radius: 15, backgroundColor: const Color(0xFF2563EB), child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
                    if (i < steps.length - 1) Expanded(child: Container(width: 2, color: const Color(0xFF2563EB))),
                  ]),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(steps[i].$1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                        Text(steps[i].$2, style: const TextStyle(color: _soft, fontSize: 13)),
                      ]),
                    ),
                  ),
                ]),
              ),
          ]),
        ),
        const Gap(12),
        OutlinedButton(
          style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: _cardLine), minimumSize: const Size.fromHeight(48)),
          onPressed: () => context.push('/p/referrals'),
          child: const Text('View Referral History'),
        ),
      ],
    );
  }
}

// =====================================================================
// P8b Referral history
// =====================================================================
class PartnerReferralHistoryScreen extends ConsumerStatefulWidget {
  const PartnerReferralHistoryScreen({super.key});
  @override
  ConsumerState<PartnerReferralHistoryScreen> createState() => _PartnerReferralHistoryScreenState();
}

class _PartnerReferralHistoryScreenState extends ConsumerState<PartnerReferralHistoryScreen> {
  int? _f;
  static const _states = ['All', 'Bonus Received', 'In Progress', 'Not Eligible'];

  @override
  Widget build(BuildContext context) {
    final f = _f ?? int.tryParse(GoRouterState.of(context).uri.queryParameters['f'] ?? '') ?? 0;
    final all = ref.watch(appProvider).partnerReferrals;
    final list = f == 0 ? all : all.where((r) => r.$4 == _states[f]).toList();
    return AppPage(
      dark: true,
      title: 'Referral History',
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (var i = 0; i < _states.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Material(
                  color: f == i ? JalColors.cyan : _card,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: f == i ? JalColors.cyan : _cardLine)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _f = i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Text('${_states[i]} (${i == 0 ? all.length : all.where((r) => r.$4 == _states[i]).length})',
                          style: TextStyle(color: f == i ? const Color(0xFF052033) : Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                    ),
                  ),
                ),
              ),
          ]),
        ),
        const Gap(12),
        for (final r in list) _ReferralRow(r),
      ],
    );
  }
}

class _ReferralRow extends StatelessWidget {
  const _ReferralRow(this.r);
  final (String, String, int, String, String) r;
  @override
  Widget build(BuildContext context) {
    final col = switch (r.$4) {
      'Bonus Received' => _green,
      'In Progress' => const Color(0xFFD97706),
      _ => const Color(0xFFDC2626),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: _box(),
      child: Row(children: [
        const PersonAvatar(size: 46, color: Color(0xFF64748B)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.$1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
            Text(r.$2, style: const TextStyle(color: _soft, fontSize: 12.5)),
            Text('${r.$3} / $_bonusDays Days', style: const TextStyle(color: _soft, fontSize: 12)),
            const Gap(4),
            Bar(r.$3 / _bonusDays, height: 6, color: col),
          ]),
        ),
        const SizedBox(width: 10),
        Column(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: col.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(10), border: Border.all(color: col)),
            child: Column(children: [
              Text(r.$4, style: TextStyle(color: Color.lerp(col, Colors.white, 0.5), fontSize: 12, fontWeight: FontWeight.w600)),
              if (r.$4 == 'Bonus Received') Text(rs(_bonusPerReferral), style: sora(17, color: Colors.white)),
            ]),
          ),
          const Gap(4),
          Text(r.$5, style: const TextStyle(color: _soft, fontSize: 11.5)),
        ]),
        const Icon(Icons.chevron_right_rounded, color: Colors.white),
      ]),
    );
  }
}

// =====================================================================
// P9 My Wallet
// =====================================================================
class WalletScreen extends ConsumerWidget {
  const WalletScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final rules = ref.watch(rulesProvider);
    final today = s.todayCredited + s.walletProcessing;

    Widget money({required List<Color> bg, required Color iconBg, required IconData icon, required String title, required String value, required String sub, required VoidCallback onTap}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: Colors.transparent,
            child: Ink(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), gradient: LinearGradient(colors: bg)),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    IconSquare(icon, color: iconBg, size: 52),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Flexible(child: Text(title, style: const TextStyle(color: Color(0xFF0D2440), fontWeight: FontWeight.w700, fontSize: 15.5))),
                          const SizedBox(width: 6),
                          const Icon(Icons.info_outline_rounded, size: 17, color: Color(0xFF0D2440)),
                        ]),
                        Text(value, style: sora(28, color: const Color(0xFF0D2440), weight: FontWeight.w800)),
                        Text(sub, style: const TextStyle(color: Color(0xFF0D2440), fontSize: 13, height: 1.3)),
                      ]),
                    ),
                    const Padding(padding: EdgeInsets.only(top: 20), child: Icon(Icons.chevron_right_rounded, color: Color(0xFF0D2440))),
                  ]),
                ),
              ),
            ),
          ),
        );

    return TabPage(onRefresh: ref.read(appProvider.notifier).refreshQuiet, children: [
      const PartnerHeader(),
      const Gap(10),
      const PartnerTitleCard(title: 'My Wallet', subtitle: 'Your Earnings, Bonus & Withdraw', icon: Icons.account_balance_wallet_rounded),
      const Gap(10),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1AA7E8), Color(0xFF0B5FC9)]),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [
                Text('Available Balance', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 16)),
                SizedBox(width: 6),
                Icon(Icons.info_outline_rounded, color: Colors.white, size: 18),
              ]),
              Text(rs(s.walletAvailable), style: sora(32, color: Colors.white, weight: FontWeight.w800)),
            ]),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF1652C8), minimumSize: const Size(0, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            onPressed: () => context.push('/p/withdraw'),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [Text('Withdraw', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)), SizedBox(width: 6), Icon(Icons.arrow_forward_rounded)]),
          ),
        ]),
      ),
      const Gap(10),
      money(
        bg: const [Color(0xFFDDF7E7), Color(0xFFF0FBF4)],
        iconBg: const Color(0xFF16A34A),
        icon: Icons.calendar_month_rounded,
        title: "Today's Total Earnings",
        value: rs(today),
        sub: '12:00 AM – 11:59 PM (24 Hours)\n${s.todayDeliveries} deliveries completed',
        onTap: () => context.push('/p/earnings'),
      ),
      money(
        bg: const [Color(0xFFFFF1D6), Color(0xFFFFF8EA)],
        iconBg: const Color(0xFFF59E0B),
        icon: Icons.pie_chart_rounded,
        title: 'Processing Amount',
        value: rs(s.walletProcessing),
        sub: 'Will be added to your balance\nafter ${rules.issueWindowHours} hours and verification.',
        onTap: () => context.push('/p/earnings'),
      ),
      money(
        bg: const [Color(0xFFEDE4FF), Color(0xFFF6F1FF)],
        iconBg: const Color(0xFF7C3AED),
        icon: Icons.redeem_rounded,
        title: 'Referral Joining Bonus',
        value: rs(_bonusReceived(s)),
        sub: 'Total Received',
        onTap: () => context.push('/p/bonus'),
      ),
      Container(
        decoration: _box(),
        child: Column(children: [
          for (final (i, icon, col, t, sub, route) in const [
            (0, Icons.format_list_bulleted_rounded, Color(0xFF2563EB), 'Transaction History', 'Daily earnings, bonus and withdrawals', '/p/transactions'),
            (1, Icons.account_balance_rounded, Color(0xFF2563EB), 'Bank Account', 'Manage your bank details', '/p/withdraw'),
            (2, Icons.schedule_rounded, Color(0xFF16A34A), 'Withdrawal History', 'Track your withdrawal requests', '/p/withdrawals'),
          ]) ...[
            if (i > 0) const Divider(height: 1, color: _cardLine, indent: 70),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              leading: IconSquare(icon, color: col, size: 46),
              title: Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              subtitle: Text(sub, style: const TextStyle(color: _soft, fontSize: 12.5)),
              trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white),
              onTap: () => context.push(route),
            ),
          ],
        ]),
      ),
    ]);
  }
}

// =====================================================================
// P9a Daily earnings
// =====================================================================
class DailyEarningsScreen extends ConsumerStatefulWidget {
  const DailyEarningsScreen({super.key});
  @override
  ConsumerState<DailyEarningsScreen> createState() => _DailyEarningsScreenState();
}

class _DailyEarningsScreenState extends ConsumerState<DailyEarningsScreen> {
  int _day = 0; // 0 = today, 1 = yesterday ...

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final rules = ref.watch(rulesProvider);
    final days = s.last7.isEmpty ? [('Today', 0)] : s.last7;
    final todayTotal = s.todayCredited + s.walletProcessing;
    final total = _day == 0 ? todayTotal : days[_day].$2;
    final processing = _day == 0 ? s.walletProcessing : 0;
    final date = DateTime.now().subtract(Duration(days: _day));
    return AppPage(
      title: 'Daily Earnings',
      trailing: IconButton(onPressed: () => setState(() => _day = 0), icon: const Icon(Icons.calendar_month_rounded, color: Colors.white)),
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Row(children: [
                IconButton(onPressed: _day < days.length - 1 ? () => setState(() => _day++) : null, icon: const Icon(Icons.chevron_left_rounded)),
                Expanded(
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.calendar_month_rounded, color: c.text),
                    const SizedBox(width: 10),
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(dateFull(date), style: TextStyle(fontWeight: FontWeight.w700, color: c.text, fontSize: 16)),
                      Text(_day == 0 ? 'Today' : (_day == 1 ? 'Yesterday' : '$_day days ago'), style: TextStyle(color: c.muted, fontSize: 13)),
                    ]),
                  ]),
                ),
                IconButton(onPressed: _day > 0 ? () => setState(() => _day--) : null, icon: const Icon(Icons.chevron_right_rounded)),
              ]),
            ),
            const Gap(10),
            AppCard(
              color: const Color(0xFFE3F8EA),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text.rich(TextSpan(children: [
                      TextSpan(text: 'Total Earnings ', style: TextStyle(fontWeight: FontWeight.w700, color: c.text, fontSize: 16)),
                      TextSpan(text: '(24 Hours)', style: TextStyle(color: c.text, fontSize: 14)),
                    ])),
                    Text(rs(total), style: sora(34, color: const Color(0xFF15803D), weight: FontWeight.w800)),
                    Text('12:00 AM – 11:59 PM', style: TextStyle(color: c.text)),
                    Text('${_day == 0 ? s.todayDeliveries : 28 + _day} deliveries completed', style: TextStyle(color: c.text)),
                  ]),
                ),
                const Icon(Icons.bar_chart_rounded, color: Color(0xFF15803D), size: 44),
              ]),
            ),
            const Gap(10),
            AppCard(
              child: Column(children: [
                KV('Available Balance Added', rs(total - processing), valueColor: const Color(0xFF15803D)),
                KV('Processing Amount', rs(processing), valueColor: const Color(0xFF15803D)),
                KV('Total Earnings', rs(total), total: true),
              ]),
            ),
            InfoBox('Amount will be moved to Available Balance after ${rules.issueWindowHours} hours and verification.'),
            const SectionTitle('Last 7 Days Earnings (Total)'),
            ListGroup(children: [
              for (var i = 0; i < days.length; i++)
                Material(
                  color: i == _day ? const Color(0xFFEAF2FE) : Colors.transparent,
                  child: RowTile(
                    title: i == 0 ? dateFull(DateTime.now()) : dateFull(DateTime.now().subtract(Duration(days: i))),
                    trailing: Text(rs(i == 0 ? todayTotal : days[i].$2), style: const TextStyle(color: Color(0xFF15803D), fontWeight: FontWeight.w700)),
                    onTap: () => setState(() => _day = i),
                  ),
                ),
            ]),
            const InfoBox('Daily earnings show total amount for 12:00 AM to 11:59 PM (24 hours).'),
          ]);
        }),
      ],
    );
  }
}

// =====================================================================
// P10 Withdraw amount
// =====================================================================
class WithdrawScreen extends ConsumerStatefulWidget {
  const WithdrawScreen({super.key});
  @override
  ConsumerState<WithdrawScreen> createState() => _WithdrawScreenState();
}

class _WithdrawScreenState extends ConsumerState<WithdrawScreen> {
  final _amount = TextEditingController(text: '4000');

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final rules = ref.watch(rulesProvider);
    final paise = (int.tryParse(_amount.text) ?? 0) * 100;
    final error = paise == 0
        ? null
        : paise < rules.withdrawMin
            ? 'Minimum withdrawal is ${rs(rules.withdrawMin)}'
            : paise > s.walletAvailable
                ? 'More than your available balance'
                : null;
    final ok = paise > 0 && error == null;

    return AppPage(
      title: 'Withdraw Amount',
      children: [
        Builder(builder: (context) {
          final c = context.c;
          Widget chip(String label, int rupees) {
            final sel = paise == rupees * 100;
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 44),
                    backgroundColor: sel ? c.primarySoft : Colors.white,
                    side: BorderSide(color: sel ? c.primary : c.line, width: sel ? 1.6 : 1),
                    foregroundColor: sel ? c.primary : c.text,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => setState(() => _amount.text = '$rupees'),
                  child: Text(label),
                ),
              ),
            );
          }

          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), gradient: const LinearGradient(colors: [Color(0xFF2F6BF0), Color(0xFF3B2FD0)])),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Available Balance ⓘ', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    Text(rs(s.walletAvailable), style: sora(30, color: Colors.white, weight: FontWeight.w800)),
                    const Text('You can withdraw this amount to your bank account.', style: TextStyle(color: Colors.white, fontSize: 13)),
                  ]),
                ),
                const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF7CC8F5), size: 50),
              ]),
            ),
            const FieldLabel('Enter Amount'),
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: sora(22, color: c.text),
              onChanged: (_) => setState(() {}),
              decoration: fieldDecoration(context, prefix: Padding(padding: const EdgeInsets.fromLTRB(14, 12, 6, 12), child: Text('₹', style: sora(22, color: c.text)))).copyWith(errorText: error),
            ),
            const Gap(10),
            Row(children: [
              chip('₹500', 500),
              chip('₹1,000', 1000),
              chip('₹2,000', 2000),
              chip('Max', s.walletAvailable ~/ 100),
            ]),
            const Gap(6),
            Row(children: [
              Expanded(child: Text('Bank Account', style: sora(16, color: c.text))),
              TextButton(onPressed: () => toast(context, 'Bank changes need JalLink verification (1–2 days)'), child: const Text('Change')),
            ]),
            AppCard(
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFDC2626), width: 3)),
                  child: const Icon(Icons.account_balance_rounded, color: Color(0xFF1E3A8A)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_bank(s, 0), style: TextStyle(fontWeight: FontWeight.w700, color: c.text, fontSize: 15)),
                    Text('XXXX XXXX ${_bank(s, 1)}', style: TextStyle(color: c.text)),
                    const Gap(4),
                    Text(_bank(s, 2), style: TextStyle(color: c.text)),
                    Text('IFSC: ${_bank(s, 3)}', style: TextStyle(color: c.text)),
                  ]),
                ),
                const Pill('Verified', tone: Tone.ok, icon: Icons.check_circle_rounded),
              ]),
            ),
            const Gap(14),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: c.primary, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(52)),
              onPressed: ok ? () => context.push('/p/withdraw/confirm?amount=$paise') : null,
              child: Text(paise == 0 ? 'Enter an amount' : 'Withdraw ${rs(paise)}'),
            ),
            const InfoBox('Withdrawal will be processed as per JalLink policy. You will get the amount in your bank account.'),
          ]);
        }),
      ],
    );
  }
}

// =====================================================================
// P10b Withdrawal confirmation
// =====================================================================
class WithdrawConfirmScreen extends ConsumerWidget {
  const WithdrawConfirmScreen({super.key, required this.amount});
  final int amount;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    return AppPage(
      title: 'Withdrawal Confirmation',
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(
              child: Container(
                width: 150,
                height: 150,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFE3EEFB)),
                child: Stack(alignment: Alignment.center, children: [
                  const Icon(Icons.phone_iphone_rounded, size: 96, color: Color(0xFF0D2440)),
                  const Positioned(bottom: 26, child: Icon(Icons.account_balance_wallet_rounded, size: 52, color: Color(0xFF1F63E6))),
                  Positioned(top: 22, right: 32, child: CircleAvatar(radius: 18, backgroundColor: const Color(0xFF16A34A), child: const Icon(Icons.check_rounded, color: Colors.white))),
                ]),
              ),
            ),
            const Gap(10),
            Text('Confirm Withdrawal', textAlign: TextAlign.center, style: sora(24, color: c.text)),
            const Gap(14),
            AppCard(
              child: Column(children: [
                KV('Withdrawal Amount', rs(amount), valueColor: c.text),
                KV('Bank Account', '${_bank(s, 0)}\nXXXX ${_bank(s, 1)}'),
                KV('Account Holder', _bank(s, 2)),
                KV('IFSC Code', _bank(s, 3)),
              ]),
            ),
            const Gap(12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFE3F8EA), borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                const Icon(Icons.verified_user_rounded, color: Color(0xFF16A34A), size: 30),
                const SizedBox(width: 10),
                Expanded(child: Text('Please confirm your bank account details. The amount will be transferred to this account.', style: TextStyle(color: c.text, fontSize: 13.5))),
              ]),
            ),
            const Gap(16),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: c.primary, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(52)),
              onPressed: () async {
                final done = await ref.read(appProvider.notifier).withdraw(amount);
                if (!context.mounted) return;
                if (done) {
                  toast(context, '${rs(amount)} withdrawal requested · usually reaches your bank within 24 hours');
                  context.go('/p/wallet');
                } else if (!isOnline) {
                  toast(context, 'Could not withdraw this amount');
                }
              },
              child: const Text('Confirm & Withdraw'),
            ),
            const Gap(10),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: c.surface2, foregroundColor: c.text, minimumSize: const Size.fromHeight(52)),
              onPressed: () => context.pop(),
              child: const Text('Cancel'),
            ),
          ]);
        }),
      ],
    );
  }
}

// =====================================================================
// P11 Transaction history
// =====================================================================
class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});
  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  int _tab = 0;
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    // (date, title, amount, kind)
    final rows = <(String, String, int, String)>[
      for (var i = 0; i < s.last7.length; i++)
        (isOnline ? s.last7[i].$1 : dateFull(DateTime.now().subtract(Duration(days: i))), 'Total earnings', s.last7[i].$2, 'earning'),
      for (final r in s.partnerReferrals.where((r) => r.$4 == 'Bonus Received')) (r.$2.replaceFirst('Joined: ', ''), 'Joining Bonus · ${r.$1}', _bonusPerReferral, 'bonus'),
      for (final w in s.withdrawals.where((w) => w.$3 != 'Failed')) (w.$2.split(',').first, 'Withdrawn to bank', -w.$1, 'withdrawal'),
    ];
    const kinds = [null, 'earning', 'bonus', 'withdrawal'];
    final shown = rows.where((r) => kinds[_tab] == null || r.$4 == kinds[_tab]).toList();
    return AppPage(
      title: 'Transaction History',
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (var i = 0; i < 4; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(const ['All', 'Earnings', 'Joining Bonus', 'Withdrawals'][i]),
                      selected: _tab == i,
                      showCheckmark: false,
                      selectedColor: c.primary,
                      labelStyle: TextStyle(color: _tab == i ? Colors.white : c.text, fontWeight: FontWeight.w600),
                      onSelected: (_) => setState(() => _tab = i),
                    ),
                  ),
              ]),
            ),
            const Gap(10),
            ListGroup(children: [
              for (final r in shown)
                RowTile(
                  leading: IconSquare(
                    r.$4 == 'withdrawal' ? Icons.arrow_forward_rounded : (r.$4 == 'bonus' ? Icons.redeem_rounded : Icons.account_balance_wallet_rounded),
                    color: r.$4 == 'withdrawal' ? const Color(0xFFDC2626) : (r.$4 == 'bonus' ? const Color(0xFF7C3AED) : const Color(0xFF16A34A)),
                    size: 40,
                  ),
                  title: r.$1,
                  subtitle: r.$2,
                  trailing: Text('${r.$3 < 0 ? '- ' : ''}${rs(r.$3.abs())}',
                      style: TextStyle(fontWeight: FontWeight.w700, color: r.$3 < 0 ? const Color(0xFFDC2626) : const Color(0xFF15803D))),
                  onTap: r.$4 == 'earning' ? () => context.push('/p/earnings') : null,
                ),
            ]),
          ]);
        }),
      ],
    );
  }
}

// =====================================================================
// P11b Referral joining bonus
// =====================================================================
class JoiningBonusScreen extends ConsumerWidget {
  const JoiningBonusScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    return AppPage(
      title: 'Referral Joining Bonus',
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppCard(
              color: const Color(0xFFF1EAFF),
              child: Row(children: [
                const IconSquare(Icons.redeem_rounded, color: Color(0xFF7C3AED), size: 52),
                const SizedBox(width: 14),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Total Bonus Received', style: TextStyle(color: Color(0xFF6D28D9), fontWeight: FontWeight.w600)),
                  Text(rs(_bonusReceived(s)), style: sora(28, color: const Color(0xFF4C1D95), weight: FontWeight.w800)),
                ]),
              ]),
            ),
            const SectionTitle('Bonus History'),
            ListGroup(children: [
              for (final r in s.partnerReferrals.where((r) => r.$4 != 'Not Eligible'))
                RowTile(
                  leading: const PersonAvatar(size: 40, color: Color(0xFF64748B)),
                  title: r.$1,
                  subtitle: 'Completed ${r.$3} / $_bonusDays working days\n${r.$2.replaceFirst('Joined: ', 'Joined ')}',
                  trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(r.$4 == 'Bonus Received' ? '+ ${rs(_bonusPerReferral)}' : '—', style: const TextStyle(color: Color(0xFF15803D), fontWeight: FontWeight.w700)),
                    const Gap(4),
                    Pill(r.$4 == 'Bonus Received' ? 'Received' : 'In Progress', tone: r.$4 == 'Bonus Received' ? Tone.ok : Tone.gold),
                  ]),
                ),
            ]),
            InfoBox('You get ${rs(_bonusPerReferral)} joining bonus when your referred delivery partner completes $_bonusDays eligible working days and verification.'),
            const Gap(10),
            OutlinedButton(onPressed: () => context.push('/p/refer'), child: Text('Refer a partner', style: TextStyle(color: c.primary))),
          ]);
        }),
      ],
    );
  }
}

// =====================================================================
// P11c Withdrawal history
// =====================================================================
class WithdrawalHistoryScreen extends ConsumerWidget {
  const WithdrawalHistoryScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final rows = s.withdrawals;
    return AppPage(
      title: 'Withdrawal History',
      children: [
        ListGroup(children: [
          for (final w in rows)
            RowTile(
              leading: const IconSquare(Icons.account_balance_rounded, color: Color(0xFF1F63E6), size: 40),
              title: rs(w.$1),
              subtitle: w.$2,
              trailing: Pill(w.$3, tone: switch (w.$3) { 'Transferred' => Tone.ok, 'Failed' => Tone.danger, _ => Tone.gold }),
            ),
        ]),
        const Hint('Failed withdrawals are returned to your available balance automatically.'),
      ],
    );
  }
}
