import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/links.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/session.dart';
import '../start/start.dart';
import 'onboarding.dart';
import 'plan_tab.dart';
import '../../core/i18n.dart';

class AccountTab extends StatelessWidget {
  const AccountTab({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final me = session.me ?? {};
          final u = me.m('user') ?? {};
          final cfg = me.m('config') ?? {};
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
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Tr(u.s('name'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)), Tr('+91 ${showPhone(u.s('phone'))}', style: Tx.small)])),
                  IconButton(tooltip: tr('Edit name'), icon: const Icon(Icons.edit_outlined, color: C.teal), onPressed: () => push(context, const EditProfile())),
                ]),
              ),
              const SizedBox(height: 8),
              RowTile(icon: Icons.home_outlined, title: 'My address', sub: addressLine(me.m('address')), onTap: () => push(context, const MyAddress())),
              RowTile(icon: Icons.support_agent_rounded, title: 'My JalLink manager', sub: me.m('manager')?.s('name') ?? 'Not linked', onTap: () => push(context, const MyManager())),
              RowTile(icon: Icons.history_rounded, title: 'Deliveries and payments', onTap: () => push(context, const History())),
              RowTile(icon: Icons.notifications_none_rounded, title: 'Notifications', onTap: () => push(context, const NotifySettings())),
              RowTile(icon: Icons.translate_rounded, title: 'Language', sub: isGu ? 'ગુજરાતી' : 'English', onTap: () => chooseLanguage(context)),
              RowTile(icon: Icons.help_outline_rounded, title: 'Help', sub: 'Call, WhatsApp or write to JalLink', onTap: () => push(context, Help(cfg: cfg))),
              RowTile(icon: Icons.policy_outlined, title: 'Privacy policy and terms', onTap: () => openWeb('$siteUrl/privacy')),
              RowTile(
                icon: Icons.logout_rounded,
                title: 'Sign out',
                onTap: () async {
                  if (!await confirm(context, title: 'Sign out?', text: 'You can sign in again with your mobile number.', ok: 'Sign out')) return;
                  await session.signOut();
                  goRoot(const Login());
                },
              ),
              RowTile(icon: Icons.delete_outline_rounded, title: 'Delete my account', danger: true, divider: false, onTap: () => push(context, const DeleteAccount())),
            ],
          );
        },
      );
}

class EditProfile extends StatefulWidget {
  const EditProfile({super.key});
  @override
  State<EditProfile> createState() => _EditProfileState();
}

class _EditProfileState extends State<EditProfile> {
  late final u = session.me?.m('user') ?? {};
  late final name = TextEditingController(text: u.s('name'));
  late final email = TextEditingController(text: u.s('email'));
  @override
  Widget build(BuildContext context) => Screen(
        title: 'Your details',
        children: [
          Field(label: 'Name', controller: name, required: true, caps: TextCapitalization.words),
          Field(label: 'Email', controller: email, keyboard: TextInputType.emailAddress, help: 'Optional. For receipts.'),
          P('Mobile number: +91 ${showPhone(u.s('phone'))}. To change it, write to JalLink.'),
        ],
        bottom: Btn('Save', onTap: () async {
          if (await run(() => api.put('/me/profile', {'name': name.text.trim(), 'email': email.text.trim()}), done: 'Saved.') == null) return;
          await session.refresh();
          if (context.mounted) Navigator.pop(context);
        }),
      );
}

class MyAddress extends StatelessWidget {
  const MyAddress({super.key});
  @override
  Widget build(BuildContext context) {
    final me = session.me ?? {};
    final a = me.m('address') ?? {};
    final busy = me.m('plan') != null || me.m('request') != null;
    return Screen(
      title: 'My address',
      children: [
        Box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Tr([a.sOrNull('flat'), a.sOrNull('society')].whereType<String>().join(', '), style: Tx.title),
            Tr([a.sOrNull('road'), a.sOrNull('area'), [a.sOrNull('city'), a.sOrNull('pincode')].whereType<String>().join(' ')].whereType<String>().where((x) => x.isNotEmpty).join(', '), style: Tx.bodyMuted),
            if (a.sOrNull('landmark') != null) Tr(a.s('landmark'), style: Tx.bodyMuted),
            const SizedBox(height: 6),
            Tr('${a.i('floor') == 0 ? tr('Ground floor') : tr('Floor ${a.i('floor')}')} · ${a.b('hasLift') ? tr('lift') : tr('no lift')}', style: Tx.small),
            if (a.sOrNull('deliveryNote') != null) Tr('${tr('Note for the partner')}: ${a.s('deliveryNote')}', style: Tx.small),
          ]),
        ),
        Btn(busy ? 'Edit flat, landmark or floor' : 'Edit address details', kind: BtnKind.ghost, height: 50, onTap: () async => push(context, const AddressDetails(editing: true))),
        if (busy) ...[
          const Note('You have a plan running, so the map position can’t be moved here. Moving home? JalLink moves your plan to a partner who delivers to your new address.'),
          Btn('Tell JalLink I’m moving', kind: BtnKind.ghost, height: 50, onTap: () async => push(context, const SupportForm(kind: 'move_address'))),
        ] else
          Btn('Move the pin on the map', kind: BtnKind.ghost, height: 50, onTap: () async => push(context, const SetHome(editing: true))),
      ],
    );
  }
}

class MyManager extends StatefulWidget {
  const MyManager({super.key});
  @override
  State<MyManager> createState() => _MyManagerState();
}

class _MyManagerState extends State<MyManager> {
  final phone = TextEditingController();
  String? error;
  @override
  Widget build(BuildContext context) {
    final m = session.me?.m('manager') ?? session.pme?.m('manager');
    if (m != null) {
      return Screen(
        title: 'My JalLink manager',
        children: [
          Box(
            child: Row(children: [
              Avatar(initials(m.s('name')), size: 52),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Tr(m.s('name'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)), Tr('${m.s('city')} · ${m.s('hours')}', style: Tx.small)])),
            ]),
          ),
          Row(children: [
            Expanded(child: Btn('Call', kind: BtnKind.ghost, icon: Icons.call_rounded, height: 50, onTap: () => callPhone(m.s('phone')))),
            const SizedBox(width: 10),
            Expanded(child: Btn('WhatsApp', kind: BtnKind.ghost, icon: Icons.chat_outlined, height: 50, onTap: () => whatsApp(m.s('phone')))),
          ]),
          const P('Your manager is your person at JalLink: ask them about plans, partners or anything else.'),
        ],
      );
    }
    return Screen(
      title: 'My JalLink manager',
      sub: 'Did someone from JalLink help you join?',
      children: [
        const P('Enter their mobile number to link them. You can do this once.'),
        PhoneField(controller: phone, label: 'Manager’s mobile number', error: error),
      ],
      bottom: Btn('Link manager', onTap: () async {
        if (!validPhone(phone.text)) return setState(() => error = 'Enter a 10-digit mobile number.');
        try {
          final r = await api.post('/me/manager', {'phone': phone.text.trim()});
          toast('${r.s('name')} is now your manager.');
          await session.refresh();
          if (mounted) setState(() {});
        } on ApiException catch (e) {
          setState(() => error = e.message);
        }
      }),
    );
  }
}

class NotifySettings extends StatefulWidget {
  const NotifySettings({super.key});
  @override
  State<NotifySettings> createState() => _NotifySettingsState();
}

class _NotifySettingsState extends State<NotifySettings> {
  late Map<String, bool> n = {
    for (final k in ['reminder', 'plan', 'levels', 'news']) k: (session.me?.m('notify') ?? const {})[k] != false,
  };
  Future<void> _set(String k, bool v) async {
    setState(() => n[k] = v);
    if (await run(() => api.put('/me/notify', {k: v})) == null) {
      setState(() => n[k] = !v);
    } else {
      session.refresh().ignore();
    }
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Notifications',
        children: [
          const Note('Delivery messages are always on: they are your proof of each delivery.'),
          SwitchRow(title: 'Evening reminder', sub: 'Around 7 PM: what comes tomorrow, so you can change it before the cut-off.', value: n['reminder']!, onChanged: (v) => _set('reminder', v)),
          SwitchRow(title: 'Plan messages', sub: 'Renewal reminders and plan updates.', value: n['plan']!, onChanged: (v) => _set('plan', v)),
          SwitchRow(title: 'Levels', sub: 'Level requests and credit.', value: n['levels']!, onChanged: (v) => _set('levels', v)),
          SwitchRow(title: 'News from JalLink', value: n['news']!, onChanged: (v) => _set('news', v)),
        ],
      );
}

class Help extends StatelessWidget {
  const Help({super.key, required this.cfg});
  final Json cfg;
  @override
  Widget build(BuildContext context) {
    final phone = cfg.sOrNull('supportPhone');
    final wa = cfg.sOrNull('supportWhatsapp') ?? phone;
    return Screen(
      title: 'Help',
      gap: 0,
      children: [
        if (phone != null) RowTile(icon: Icons.call_outlined, title: 'Call JalLink', sub: showPhone(phone), onTap: () => callPhone(phone)),
        if (wa != null) RowTile(icon: Icons.chat_outlined, title: 'WhatsApp JalLink', sub: showPhone(wa), onTap: () => whatsApp(wa)),
        RowTile(icon: Icons.edit_note_rounded, title: 'Write to us', sub: 'We reply the same day', onTap: () => push(context, const SupportForm())),
        RowTile(icon: Icons.flag_outlined, title: 'Report my partner', sub: 'We call you back and sort it out', onTap: () => push(context, const SupportForm(kind: 'report_partner'))),
        RowTile(icon: Icons.receipt_long_outlined, title: 'How refunds work', sub: 'Plans are not refundable', onTap: () => openWeb('$siteUrl/refunds')),
        const SizedBox(height: 16),
        const Label('Good to know'),
        const SizedBox(height: 6),
        _Faq('Change or skip a day', 'Tap the day on Home before ${hourText(cfg.i('cutoffHour', 20))} the evening before. Skipped bottles stay in your plan.'),
        _Faq('Going away', 'Pause from Home or My plan. Your plan gets the days back, up to ${cfg.i('pauseDays', 15)} days a plan.'),
        _Faq('Bottle didn’t come', 'Tap “Not received?” on Home within ${plural(cfg.i('reportHours', 3), 'hour')} of the delivery message. The partner brings it the same day, or the bottle goes back to your plan.'),
        const _Faq('Refunds', 'Plans are not refunded. You can pause, skip days or stop after the plan.'),
      ],
    );
  }
}

class _Faq extends StatelessWidget {
  const _Faq(this.q, this.a);
  final String q, a;
  @override
  Widget build(BuildContext context) => ExpansionTile(
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        title: Tr(q, style: Tx.strong),
        children: [Padding(padding: const EdgeInsets.only(bottom: 12), child: P(a))],
      );
}

class History extends StatefulWidget {
  const History({super.key});
  @override
  State<History> createState() => _HistoryState();
}

class _HistoryState extends State<History> {
  String tab = 'deliveries';
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Head('History'),
            Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 8), child: Seg<String>(options: const [('deliveries', 'Deliveries'), ('payments', 'Payments')], value: tab, onChanged: (v) => setState(() => tab = v))),
            Expanded(
              child: tab == 'deliveries'
                  ? Loader(
                      key: const ValueKey('d'),
                      load: () => api.get('/deliveries'),
                      builder: (context, d, reload) {
                        final list = d.l('deliveries');
                        return RefreshIndicator(
                          onRefresh: reload,
                          child: ListView(padding: const EdgeInsets.symmetric(horizontal: 20), children: [
                            if (list.isEmpty) const Empty(text: 'No deliveries yet.'),
                            for (final x in list)
                              _HistRow(
                                title: '${relDay(x.s('date'))} · ${plural(x.i('bottles'), 'bottle')}${x.b('bulk') ? tr(' (bulk)') : ''}',
                                sub: '${x.s('partner')}${x.time('delivered_at') != null ? ' · ${clock(x.time('delivered_at')!)}' : ''}',
                                tag: switch (x.s('status')) {
                                  'delivered' => const Tag('Delivered', tone: Tone.leaf),
                                  'disputed' => const Tag('Reported', tone: Tone.red),
                                  'missed' => const Tag('Not delivered', tone: Tone.marigold),
                                  _ => const Tag('Planned'),
                                },
                              ),
                          ]),
                        );
                      },
                    )
                  : Loader(
                      key: const ValueKey('p'),
                      load: () => api.get('/payments'),
                      builder: (context, d, reload) {
                        final list = d.l('payments');
                        return RefreshIndicator(
                          onRefresh: reload,
                          child: ListView(padding: const EdgeInsets.symmetric(horizontal: 20), children: [
                            if (list.isEmpty) const Empty(text: 'No payments yet.'),
                            for (final x in list)
                              _HistRow(
                                title: '${rupee(x.i('amount'))} · ${x['plan_bottles'] != null ? tr('${x.i('plan_bottles')}-bottle plan') : tr('${x.i('bulk_bottles')}-bottle bulk order')}',
                                sub: '${when(x.time('created_at'))}${x.i('credit_used') > 0 ? tr(' · ${rupee(x.i('credit_used'))} credit used') : ''}',
                                tag: switch (x.s('status')) {
                                  'captured' => const Tag('Paid', tone: Tone.leaf),
                                  'held' => const Tag('Held', tone: Tone.marigold),
                                  'released' => const Tag('Not charged'),
                                  _ => Tag(x.s('status')),
                                },
                              ),
                          ]),
                        );
                      },
                    ),
            ),
          ]),
        ),
      );
}

class _HistRow extends StatelessWidget {
  const _HistRow({required this.title, required this.sub, required this.tag});
  final String title, sub;
  final Widget tag;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Tr(title, style: Tx.strong), Tr(sub, style: Tx.small)])),
          tag,
        ]),
      );
}

class DeleteAccount extends StatefulWidget {
  const DeleteAccount({super.key});
  @override
  State<DeleteAccount> createState() => _DeleteAccountState();
}

class _DeleteAccountState extends State<DeleteAccount> {
  final word = TextEditingController();
  @override
  Widget build(BuildContext context) => Screen(
        title: 'Delete my account',
        children: [
          const P('This deletes your JalLink account:', color: C.ink, size: 15.5),
          const P('• Any running plan ends now. Bottles left are lost; plans are not refunded.\n• Your levels and credit end.\n• Your name, address and email are removed. Payment records are kept as the law requires.', size: 15),
          const Note('Want a break instead? You can pause deliveries or stop after this plan.', tone: Tone.teal),
          Field(label: 'Type DELETE to confirm', controller: word, caps: TextCapitalization.characters, onChanged: (_) => setState(() {})),
        ],
        bottom: Btn('Delete my account', kind: BtnKind.danger, onTap: word.text.trim().toUpperCase() == 'DELETE'
            ? () async {
                if (await run(() => api.post('/me/delete', {'confirm': 'DELETE'})) == null) return;
                await session.signOut();
                toast('Your account was deleted.');
                goRoot(const Login());
              }
            : null),
      );
}
