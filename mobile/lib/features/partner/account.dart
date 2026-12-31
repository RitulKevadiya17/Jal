import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/links.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/session.dart';
import '../customer/account.dart' show MyManager, DeleteAccount, ChangePhone;
import '../common/help.dart';
import 'records.dart';
import '../start/start.dart';
import 'money.dart' show BankForm, Referrals;
import 'setup.dart';
import '../../core/i18n.dart';

class PartnerAccountTab extends StatelessWidget {
  const PartnerAccountTab({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final p = session.pme ?? {};
          final u = p.m('user') ?? {};
          final biz = p.m('partner') ?? {};
          final owner = p.s('role') == 'owner';
          final cfg = p.m('config') ?? {};
          return Screen(
            title: 'Account',
            back: false,
            gap: 0,
            onRefresh: session.refresh,
            children: [
              Box(
                child: Row(children: [
                  Avatar(initials(u.s('name')), size: 52),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Tr(u.s('name'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                      Tr('${biz.s('name')} · ${owner ? tr('Owner') : tr('Team')} · ${biz.s('code')}', style: Tx.small),
                      if (p.l('areas').isNotEmpty) Tr(p.l('areas').map((a) => a.sOrNull('name') ?? a.sOrNull('areaName') ?? a.s('pincode')).join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: Tx.small),
                      const SizedBox(height: 6),
                      switch (biz.s('status')) {
                        'approved' => const Tag('Approved', tone: Tone.leaf, icon: Icons.check_rounded),
                        'pending' => const Tag('Waiting for JalLink approval', tone: Tone.marigold),
                        'suspended' => const Tag('Paused by JalLink', tone: Tone.red),
                        _ => const SizedBox(),
                      },
                    ]),
                  ),
                  IconButton(tooltip: tr('Edit'), icon: const Icon(Icons.edit_outlined, color: C.teal), onPressed: () => push(context, const PartnerProfile())),
                ]),
              ),
              const SizedBox(height: 8),
              if (owner) ...[
                SwitchRow(
                  title: 'Taking new customers',
                  sub: 'Off: customers still see you but can’t send requests.',
                  value: biz.b('accepting'),
                  onChanged: (v) async {
                    if (await run(() => api.put('/partner/settings', {'accepting': v})) != null) await session.refresh();
                  },
                ),
                SwitchRow(
                  title: 'Available for extra deliveries',
                  sub: 'JalLink may give you another partner’s stops when they can’t deliver. You earn their price.',
                  value: biz.b('extraDeliveries'),
                  onChanged: (v) async {
                    if (await run(() => api.put('/partner/settings', {'extraDeliveries': v})) != null) await session.refresh();
                  },
                ),
                const SizedBox(height: 6),
                RowTile(icon: Icons.folder_shared_outlined, title: 'Documents', sub: '7 documents JalLink checks', onTap: () => push(context, const DocumentsPage())),
                RowTile(icon: Icons.local_shipping_outlined, title: 'Vehicle', sub: switch (p.s('vehicle')) { 'tempo' => 'Tempo', 'two_wheeler' => 'Two-wheeler', 'other' => 'Other', _ => 'Not set' }, onTap: () => _vehicle(context)),
                RowTile(icon: Icons.history_edu_outlined, title: 'Records', sub: 'Notices, leave, statements, agreement', onTap: () => push(context, const RecordsPage())),
                RowTile(icon: Icons.group_add_outlined, title: 'Invite a partner', sub: '₹2,500 for each tempo partner who does well', onTap: () => push(context, const Referrals())),
                RowTile(icon: Icons.groups_2_outlined, title: 'My customers', onTap: () => push(context, const Customers())),
                RowTile(icon: Icons.badge_outlined, title: 'My team', sub: plural(p.m('team')?.i('n') ?? 1, 'person', 'people'), onTap: () => push(context, const Team())),
                RowTile(icon: Icons.map_outlined, title: 'Areas, prices and times', sub: plural(p.l('areas').length, 'area'), onTap: () => push(context, const Areas())),
                RowTile(
                  icon: Icons.account_balance_outlined,
                  title: 'Bank and payouts',
                  sub: biz.m('bank') != null ? '${biz.m('bank')!.s('holder')} · ••${biz.m('bank')!.s('last4')} · change with OTP' : 'Asked at your first withdrawal, or add it now',
                  onTap: () => push(context, BankForm(onSaved: (_) {
                    session.refresh();
                    Navigator.of(context).pop();
                  })),
                ),
              ],
              RowTile(icon: Icons.support_agent_rounded, title: 'My JalLink manager', sub: p.m('manager')?.s('name') ?? 'Not linked', onTap: () => push(context, const MyManager())),
              RowTile(icon: Icons.phone_iphone_rounded, title: 'Mobile number', sub: '+91 ${showPhone(u.s('phone'))}', onTap: () => push(context, const ChangePhone())),
              RowTile(icon: Icons.translate_rounded, title: 'Language', sub: switch (lang.value) { 'gu' => 'ગુજરાતી', 'hi' => 'हिन्दी', _ => 'English' }, onTap: () => chooseLanguage(context)),
              RowTile(icon: Icons.help_outline_rounded, title: 'Help', sub: 'Call, WhatsApp or write to JalLink', onTap: () => push(context, HelpCenter(cfg: cfg))),
              RowTile(icon: Icons.policy_outlined, title: 'Partner rules and privacy', onTap: () => openWeb('$siteUrl/partner-rules')),
              RowTile(
                icon: Icons.logout_rounded,
                title: 'Sign out',
                onTap: () async {
                  if (!await confirm(context, title: 'Sign out?', text: 'You can sign in again with your mobile number.', ok: 'Sign out')) return;
                  await session.signOut();
                  goRoot(const Login(partner: true));
                },
              ),
              RowTile(icon: Icons.delete_outline_rounded, title: 'Delete my account', danger: true, divider: false, onTap: () => push(context, const DeleteAccount())),
            ],
          );
        },
      );
}

Future<void> _vehicle(BuildContext context) async {
  final v = await sheet<String>(context, (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Tr('Your delivery vehicle', style: Tx.d(24)),
        const SizedBox(height: 8),
        RowTile(icon: Icons.local_shipping_outlined, title: 'Tempo', onTap: () => Navigator.pop(ctx, 'tempo')),
        RowTile(icon: Icons.two_wheeler_rounded, title: 'Two-wheeler', onTap: () => Navigator.pop(ctx, 'two_wheeler')),
        RowTile(icon: Icons.more_horiz_rounded, title: 'Other', divider: false, onTap: () => Navigator.pop(ctx, 'other')),
      ]));
  if (v != null && await run(() => api.put('/partner/vehicle', {'vehicle': v}), done: 'Saved.') != null) await session.refresh();
}

class PartnerProfile extends StatefulWidget {
  const PartnerProfile({super.key});
  @override
  State<PartnerProfile> createState() => _PartnerProfileState();
}

class _PartnerProfileState extends State<PartnerProfile> {
  late final p = session.pme ?? {};
  late final owner = p.s('role') == 'owner';
  late final name = TextEditingController(text: p.m('user')?.s('name'));
  late final business = TextEditingController(text: p.m('partner')?.s('name'));
  late final source = TextEditingController(text: p.m('partner')?.s('waterSource'));
  late final emergency = TextEditingController(text: showPhone(p.m('user')?.s('emergencyPhone')).replaceAll(' ', ''));
  @override
  Widget build(BuildContext context) => Screen(
        title: 'Your details',
        children: [
          Field(label: 'Your name', controller: name, required: true, caps: TextCapitalization.words),
          if (owner) Field(label: 'Business name', controller: business, required: true, caps: TextCapitalization.words),
          if (owner) Field(label: 'Water source', controller: source, caps: TextCapitalization.sentences),
          PhoneField(controller: emergency, label: 'Emergency contact', help: 'Who JalLink calls if something happens to you on a delivery.'),
        ],
        bottom: Btn('Save', onTap: () async {
          if (!validPhone(emergency.text)) return toast('Enter a 10-digit emergency number.');
          final body = {'name': name.text.trim(), 'emergencyPhone': emergency.text.trim(), if (owner) 'businessName': business.text.trim(), if (owner) 'waterSource': source.text.trim()};
          if (await run(() => api.put('/partner/profile', body), done: 'Saved.') == null) return;
          await session.refresh();
          if (context.mounted) Navigator.pop(context);
        }),
      );
}

// ============================================================ areas

class Areas extends StatelessWidget {
  const Areas({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final p = session.pme ?? {};
          return Screen(
            title: 'Areas and prices',
            sub: 'Customers match by circle first, then pincode, then area name.',
            children: [
              AreaList(areas: p.l('areas')),
              Btn('Add an area', kind: BtnKind.ghost, icon: Icons.add_rounded, height: 48, onTap: () async => push(context, const AreaEditor())),
              const Label('Delivery times you offer'),
              SlotPicker(selected: {...?p.m('partner')?.strings('slots')}),
              const Note('Price changes apply to new plans and renewals. Running plans keep their price.'),
            ],
          );
        },
      );
}

// ============================================================ customers

class Customers extends StatefulWidget {
  const Customers({super.key});
  @override
  State<Customers> createState() => _CustomersState();
}

class _CustomersState extends State<Customers> {
  String tab = 'active';
  @override
  Widget build(BuildContext context) => Loader(
        title: 'My customers',
        load: () => api.get('/partner/customers'),
        builder: (context, d, reload) {
          final all = d.l('plans');
          final soon = all.where((p) => p.b('endingSoon')).length;
          final plans = tab == 'ending' ? all.where((p) => p.b('endingSoon')).toList() : all;
          final bulk = d.l('bulk');
          return Screen(
            title: 'My customers',
            sub: '${plural(all.length, 'customer')} with a plan${soon > 0 ? tr(' · $soon ending soon') : ''}',
            onRefresh: reload,
            gap: 0,
            children: [
              Seg<String>(options: [('active', 'Active ${all.length}'), ('ending', 'Ending $soon'), ('bulk', 'Bulk ${bulk.length}')], value: tab, onChanged: (v) => setState(() => tab = v)),
              const SizedBox(height: 8),
              if (tab != 'bulk' && plans.isEmpty) Empty(text: tab == 'ending' ? 'No plans ending in the next few days.' : 'No customers yet. When you accept a request, they show up here.', icon: Icons.groups_2_outlined),
              if (tab != 'bulk')
              for (final c in plans)
                InkWell(
                  onTap: () => _customerSheet(context, c, reload),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Tr(c.s('name', 'Customer'), style: Tx.strong),
                          Tr(c.s('address'), style: Tx.small),
                          Tr('${scheduleText(c.s('schedule'), c.strings('weekdays'))} · ${c.s('slot')}${c.sOrNull('member') != null ? ' · ${c.s('member')}' : ''}', style: const TextStyle(fontSize: 12.5, color: C.muted)),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Tr('${c.i('left')} left', style: TextStyle(fontWeight: FontWeight.w700, color: c.b('endingSoon') ? C.marigoldDeep : C.ink)),
                        Tr('till ${dayMonth(c.s('validTill'))}', style: const TextStyle(fontSize: 12.5, color: C.muted)),
                      ]),
                    ]),
                  ),
                ),
              if (tab == 'bulk' && bulk.isEmpty) const Empty(text: 'No bulk orders coming up.', icon: Icons.shopping_cart_outlined),
              if (tab == 'bulk')
                for (final b in bulk) KV('${relDay(b.s('date'))} · ${b.s('name')}', '${b.i('bottles')} bottles · ${b.s('slot')}'),
            ],
          );
        },
      );

  Future<void> _customerSheet(BuildContext context, Json c, Future<void> Function() reload) async {
    final team = session.pme?.m('team')?.i('n') ?? 1;
    await sheet<void>(context, (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Tr(c.s('name', 'Customer'), style: Tx.d(24)),
          Tr(c.s('address'), style: Tx.bodyMuted),
          const SizedBox(height: 10),
          KV('Plan', '${c.i('bottles')} bottles, ${c.i('left')} left'),
          KV('When', '${scheduleText(c.s('schedule'), c.strings('weekdays'))} · ${plural(c.i('perDelivery'), 'bottle')}'),
          KV('Price', '${rupee(c.i('price'))} a bottle'),
          KV('Valid till', dayShort(c.s('validTill'))),
          if (c.sOrNull('member') != null) KV('Delivered by', c.s('member')),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Btn('Call', kind: BtnKind.ghost, icon: Icons.call_rounded, height: 48, onTap: () => callPhone(c.s('phone')))),
            const SizedBox(width: 10),
            Expanded(child: Btn('WhatsApp', kind: BtnKind.ghost, icon: Icons.chat_outlined, height: 48, onTap: () => whatsApp(c.s('phone')))),
          ]),
          if (team > 1) ...[
            const SizedBox(height: 10),
            Btn('Change who delivers', kind: BtnKind.ghost, height: 48, onTap: () async {
              final t = await api.get('/partner/team');
              if (!ctx.mounted) return;
              final id = await sheet<String>(ctx, (c2) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Tr('Who delivers?', style: Tx.d(24)),
                    for (final m in t.l('team').where((m) => m.s('status') != 'removed'))
                      ListTile(contentPadding: EdgeInsets.zero, leading: Avatar(initials(m.s('name')), size: 38), title: Tr(m.s('name')), onTap: () => Navigator.pop(c2, m.s('id'))),
                  ]));
              if (id == null) return;
              if (await run(() => api.put('/partner/customers/${c.s('id')}/member', {'memberId': id}), done: 'Changed from tomorrow.') != null) {
                if (ctx.mounted) Navigator.pop(ctx);
                await reload();
              }
            }),
          ],
        ]));
  }
}

// ============================================================ team and leave

class Team extends StatelessWidget {
  const Team({super.key});
  @override
  Widget build(BuildContext context) => Loader(
        title: 'My team',
        load: () => api.get('/partner/team'),
        builder: (context, d, reload) {
          final team = d.l('team');
          return Screen(
            title: 'My team',
            sub: 'Team members only deliver. They see their stops and customers’ phone numbers, nothing about money.',
            onRefresh: reload,
            gap: 0,
            children: [
              for (final m in team)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
                  child: Row(children: [
                    Avatar(initials(m.s('name')), size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Tr('${m.s('name')}${m.s('role') == 'owner' ? tr(' (you)') : ''}', style: Tx.strong),
                        Tr(
                          m.s('status') == 'invited'
                              ? 'Added. They log in with “I deliver water”.'
                              : (m.m('leave') != null
                                  ? 'On leave ${dayMonth(m.m('leave')!.s('from_date'))}–${dayMonth(m.m('leave')!.s('to_date'))}${m.m('leave')!.sOrNull('cover') != null ? tr(', ${m.m('leave')!.s('cover')} covers') : ''}'
                                  : 'Route ${m.i('route')} · today ${m.m('today')?.i('done') ?? 0} of ${m.m('today')?.i('total') ?? 0}'),
                          style: Tx.small,
                        ),
                      ]),
                    ),
                    if (m.s('status') == 'active') Tag(m.b('onDuty') ? 'On duty' : 'Off', tone: m.b('onDuty') ? Tone.leaf : Tone.teal),
                    PopupMenuButton<String>(
                      tooltip: tr('More'),
                      onSelected: (v) async {
                        if (v == 'leave') {
                          await push(context, Leave(member: m, team: team));
                          await reload();
                        } else if (v == 'endleave') {
                          if (await run(() => api.delete('/partner/leave/${m.m('leave')!.s('id')}'), done: 'Leave removed. Their stops come back.') != null) await reload();
                        } else if (v == 'call') {
                          callPhone(m.s('phone'));
                        } else if (v == 'remove') {
                          if (!await confirm(context, title: 'Remove ${m.s('name')}?', text: 'Their customers move to you. You can add them again later.', ok: 'Remove', danger: true)) return;
                          if (await run(() => api.delete('/partner/team/${m.s('id')}'), done: 'Removed.') != null) await reload();
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'call', child: Tr('Call')),
                        if (m.m('leave') == null) const PopupMenuItem(value: 'leave', child: Tr('Mark leave')),
                        if (m.m('leave') != null) const PopupMenuItem(value: 'endleave', child: Tr('End leave')),
                        if (m.s('role') != 'owner') const PopupMenuItem(value: 'remove', child: Tr('Remove from team')),
                      ],
                    ),
                  ]),
                ),
              const SizedBox(height: 14),
              Btn('Add a team member', kind: BtnKind.ghost, icon: Icons.person_add_alt_rounded, height: 50, onTap: () async {
                await push(context, const AddMember());
                await reload();
              }),
            ],
          );
        },
      );
}

class AddMember extends StatefulWidget {
  const AddMember({super.key});
  @override
  State<AddMember> createState() => _AddMemberState();
}

class _AddMemberState extends State<AddMember> {
  final name = TextEditingController();
  final phone = TextEditingController();
  String? error;
  @override
  Widget build(BuildContext context) => Screen(
        title: 'Add a team member',
        children: [
          Field(label: 'Name', controller: name, required: true, caps: TextCapitalization.words),
          PhoneField(controller: phone, error: error, help: 'They install JalLink and log in with “I deliver water” using this number.'),
        ],
        bottom: Btn('Add', onTap: () async {
          if (name.text.trim().length < 2) return toast('Enter their name.');
          if (!validPhone(phone.text)) return setState(() => error = 'Enter a 10-digit mobile number.');
          try {
            await api.post('/partner/team', {'name': name.text.trim(), 'phone': phone.text.trim()});
            toast('Added. Ask ${firstName(name.text)} to log in.');
            if (context.mounted) Navigator.pop(context);
          } on ApiException catch (e) {
            setState(() => error = e.message);
          }
        }),
      );
}

class Leave extends StatefulWidget {
  const Leave({super.key, required this.member, required this.team});
  final Json member;
  final List<Json> team;
  @override
  State<Leave> createState() => _LeaveState();
}

class _LeaveState extends State<Leave> {
  late String from = todayIst();
  late String to = todayIst();
  String? cover;
  @override
  Widget build(BuildContext context) {
    final others = widget.team.where((m) => m.s('id') != widget.member.s('id') && m.s('status') != 'removed').toList();
    final dates = [for (var i = 0; i < 21; i++) addDaysYmd(todayIst(), i)];
    return Screen(
      title: '${firstName(widget.member.s('name'))} is on leave',
      sub: 'Their stops move for these days and come back after.',
      children: [
        const Label('From'),
        SizedBox(height: 44, child: ListView(scrollDirection: Axis.horizontal, children: [for (final d in dates) Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Tr(relDay(d)), selected: d == from, onSelected: (_) => setState(() { from = d; if (to.compareTo(from) < 0) to = from; })))])),
        const Label('Until'),
        SizedBox(height: 44, child: ListView(scrollDirection: Axis.horizontal, children: [for (final d in dates.where((d) => d.compareTo(from) >= 0)) Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Tr(relDay(d)), selected: d == to, onSelected: (_) => setState(() => to = d)))])),
        const Label('Who takes the stops'),
        Pills<String>(options: [for (final m in others) (m.s('id'), m.s('role') == 'owner' ? '${m.s('name')} (you)' : m.s('name'))], selected: {if (cover != null) cover!}, onTap: (v) => setState(() => cover = v)),
        KV('Back to ${firstName(widget.member.s('name'))}', dayShort(addDaysYmd(to, 1))),
        const P('Whoever delivers is shown in daily earnings. If you choose no one, the stops come to you.'),
      ],
      bottom: Btn('Save leave', onTap: () async {
        final r = await run(() => api.post('/partner/leave', {'memberId': widget.member.s('id'), 'from': from, 'to': to, if (cover != null) 'coverMemberId': cover}));
        if (r == null) return;
        toast('Saved. ${plural(r.i('moved'), 'stop')} moved.');
        if (context.mounted) Navigator.pop(context);
      }),
    );
  }
}
