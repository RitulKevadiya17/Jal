import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/json.dart';
import '../../data/remote.dart';
import '../../data/store.dart';

// =====================================================================
// Wallet: earnings after each confirmed delivery, withdrawals to bank
// =====================================================================
class WalletTab extends ConsumerWidget {
  const WalletTab({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ps = ref.watch(psProvider);
    if (!ps.b('isOwner')) {
      return const AppPage(title: 'Wallet', showBack: false, children: [Gap(40), Muted('Only the business owner can see the wallet.', align: TextAlign.center, size: 15)]);
    }
    final w = ps.m('wallet') ?? const {};
    final ctl = ref.read(sessionProvider.notifier);
    return AppPage(title: 'Wallet', showBack: false, children: [
      Builder(builder: (context) {
        final c = context.c;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          HeroCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Ready to withdraw', style: TextStyle(color: Color(0xFFB7C8DA))),
              Text(rs2(w.i('available')), style: sora(30, color: Colors.white)),
              const Gap(6),
              Text('Processing ${rs2(w.i('processing'))}  ·  On hold ${rs2(w.i('held'))}', style: const TextStyle(color: Color(0xFFD7E6F5), fontSize: 13)),
              const Gap(4),
              const Text('Each delivery is paid after the customer\'s 3-hour problem window.', style: TextStyle(color: Color(0xFFB7C8DA), fontSize: 12)),
              const Gap(12),
              GradButton(
                label: 'Withdraw to bank',
                icon: Icons.account_balance_rounded,
                onTap: () async {
                  final min = w.i('withdrawMin', 50000);
                  if (w.i('available') < min) {
                    toast(context, 'Minimum withdrawal is ${rs(min)}');
                    return;
                  }
                  if (!await confirmSheet(context, title: 'Withdraw ${rs2(w.i('available'))}?', body: 'Test app: no real transfer. It goes to the bank ending ${w.m('bank')?.s('last4') ?? '—'}.', confirm: 'Withdraw')) return;
                  await ctl.act('POST', '/partner/withdraw', {'amount': w.i('available')});
                },
              ),
            ]),
          ),
          const SectionTitle('Last 7 days'),
          if (w.l('last7').isEmpty) const Muted('No earnings yet.'),
          if (w.l('last7').isNotEmpty)
            ListGroup(children: [
              for (final d in w.l('last7'))
                RowTile(icon: Icons.calendar_today_rounded, title: DateTime.tryParse(d.s('date')) == null ? d.s('date') : dayShort(DateTime.parse(d.s('date'))), trailing: Text(rs2(d.i('amount')), style: TextStyle(fontWeight: FontWeight.w700, color: c.text)), chevron: false),
            ]),
          if (w.l('withdrawals').isNotEmpty) ...[
            const SectionTitle('Withdrawals'),
            ListGroup(children: [
              for (final x in w.l('withdrawals'))
                RowTile(icon: Icons.account_balance_rounded, title: rs2(x.i('amount')), subtitle: '${x.s('date')} · ${x.s('status')}', chevron: false),
            ]),
          ],
          const SectionTitle('Bank'),
          AppCard(
            child: w.m('bank') == null
                ? const Muted('No bank account added.')
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    KV('Bank', w.m('bank')!.s('name')),
                    KV('Account', '•••• ${w.m('bank')!.s('last4')}'),
                    KV('Holder', w.m('bank')!.s('holder')),
                    KV('IFSC', w.m('bank')!.s('ifsc')),
                  ]),
          ),
        ]);
      }),
    ]);
  }
}

// =====================================================================
// Team: riders (owner adds by phone, the rider logs in with that number)
// =====================================================================
class TeamScreen extends ConsumerWidget {
  const TeamScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ps = ref.watch(psProvider);
    final ctl = ref.read(sessionProvider.notifier);
    return AppPage(
      title: 'My team',
      bottom: ps.b('isOwner')
          ? FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: () => _addRider(context, ref),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Add a delivery person'),
            )
          : null,
      children: [
        ListGroup(children: [
          for (final r in ps.l('riders'))
            RowTile(
              leading: Avatar(r.s('initials')),
              title: '${r.s('name')}${r.b('isYou') ? ' (you)' : ''}',
              subtitle: '${r.s('route')} · ${r.b('onDuty') ? 'on duty' : 'off duty'} · ${r.i('delivered')}/${r.i('assigned')} jars today',
              chevron: false,
            ),
        ]),
        if (ps.l('invites').isNotEmpty) ...[
          const SectionTitle('Waiting to log in'),
          ListGroup(children: [
            for (final x in ps.l('invites'))
              RowTile(
                icon: Icons.hourglass_top_rounded,
                title: x.s('name'),
                subtitle: '${x.s('phone')} · added ${x.s('invitedOn')}',
                chevron: false,
                trailing: TextButton(onPressed: () => ctl.act('POST', '/partner/riders/invites/${x.s('id')}/cancel'), child: const Text('Cancel')),
              ),
          ]),
        ],
        const Hint('A delivery person installs JalLink, chooses "I deliver water" and logs in with the number you added.'),
      ],
    );
  }
}

Future<void> _addRider(BuildContext context, WidgetRef ref) async {
  final name = TextEditingController(), phone = TextEditingController(), vehicle = TextEditingController();
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (ctx) => Theme(
      data: AppTheme.light,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Add a delivery person', style: sora(19, color: ctx.c.text)),
          const FieldLabel('Name', required: true),
          TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(ctx)),
          const FieldLabel('Mobile number', required: true),
          TextField(controller: phone, keyboardType: TextInputType.phone, maxLength: 10, decoration: fieldDecoration(ctx, prefix: const Padding(padding: EdgeInsets.all(14), child: Text('+91'))).copyWith(counterText: '')),
          const FieldLabel('Vehicle number (optional)'),
          TextField(controller: vehicle, textCapitalization: TextCapitalization.characters, decoration: fieldDecoration(ctx)),
          const Gap(14),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ]),
      ),
    ),
  );
  if (ok == true) {
    await ref.read(sessionProvider.notifier).act('POST', '/partner/riders', {'name': name.text.trim(), 'phone': '+91${phone.text.trim()}', 'vehicleNo': vehicle.text.trim()});
  }
  name.dispose();
  phone.dispose();
  vehicle.dispose();
}

// =====================================================================
// Account
// =====================================================================
class PartnerAccountTab extends ConsumerWidget {
  const PartnerAccountTab({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ps = ref.watch(psProvider);
    final m = ps.m('member') ?? const {};
    final p = ps.m('partner') ?? const {};
    final owner = ps.b('isOwner');
    return AppPage(title: 'Account', showBack: false, children: [
      Builder(builder: (context) {
        final c = context.c;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AppCard(
            child: Row(children: [
              Avatar(initialsOf(m.s('name')), size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(m.s('name'), style: sora(18, color: c.text)),
                  Muted('${p.s('name')} · ${m.s('code')}'),
                  Muted('${m.s('phone')} · ${owner ? 'Owner' : 'Delivery person'}', size: 12.5),
                ]),
              ),
            ]),
          ),
          const Gap(14),
          if (owner)
            ListGroup(children: [
              RowTile(icon: Icons.map_rounded, title: 'Delivery zones and prices', subtitle: '${ps.l('areas').length} zone(s)', onTap: () => context.push('/p/zones')),
              RowTile(icon: Icons.local_offer_outlined, tone: Tone.ok, title: 'My offers', subtitle: '${ps.l('offers').length} active', onTap: () => context.push('/p/offers')),
              RowTile(icon: Icons.tune_rounded, title: 'Business settings', subtitle: 'Deposit, taking new customers', onTap: () => context.push('/p/settings')),
              RowTile(icon: Icons.groups_rounded, title: 'My team', subtitle: '${ps.l('riders').length} member(s)', onTap: () => context.push('/p/team')),
            ]),
          if (!owner) ListGroup(children: [RowTile(icon: Icons.groups_rounded, title: 'My team', onTap: () => context.push('/p/team'))]),
          const Gap(14),
          ListGroup(children: [
            RowTile(icon: Icons.privacy_tip_outlined, title: 'Privacy policy', onTap: () => openUrl(webPage('/privacy'))),
            RowTile(icon: Icons.description_outlined, title: 'Terms of use', onTap: () => openUrl(webPage('/terms'))),
            RowTile(icon: Icons.delete_outline_rounded, tone: Tone.danger, titleColor: c.danger, title: owner ? 'Close business and delete account' : 'Delete my account', onTap: () => context.push('/delete-account')),
          ]),
          const Gap(14),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: () async {
              if (!await confirmSheet(context, title: 'Log out?', body: 'You can log in again with your phone number.', confirm: 'Log out')) return;
              await ref.read(sessionProvider.notifier).logout();
              if (context.mounted) context.go('/login');
            },
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Log out'),
          ),
        ]);
      }),
    ]);
  }
}
