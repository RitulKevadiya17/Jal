import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/links.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/session.dart';
import 'account.dart' show History;
import 'buy.dart';
import 'home.dart';
import 'invite.dart' show FreeBottleHistory;
import '../common/help.dart';
import '../../core/i18n.dart';

/// Wallet: the plan, renew (with free bottles), Autopay, deliveries and payments with GST bills,
/// free-bottle history, the partner, and stop / end.
class PlanTab extends StatelessWidget {
  const PlanTab({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final me = session.me ?? {};
          final plan = me.m('plan');
          if (plan == null) {
            return Screen(
              title: 'Wallet',
              back: false,
              onRefresh: session.refresh,
              children: [
                const Center(child: Jar(fill: 0, width: 110, label: 'No plan')),
                P(me.m('request') != null ? 'Your request is waiting for the partner. It shows here once they accept.' : 'No plan yet. Find a partner near you to start.', center: true, color: C.ink, size: 16),
                if (me.m('request') == null) Btn('Find a partner', onTap: () async => push(context, const FindPartner())),
              ],
            );
          }
          final partner = plan.m('partner') ?? {};
          final queued = me.m('queued') != null;
          return Screen(
            title: 'Wallet',
            back: false,
            onRefresh: session.refresh,
            children: [
              Box(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Tr('${plan.i('bottles')} bottles', style: Tx.d(26))),
                    Tag('${plan.i('left')} left', tone: Tone.leaf),
                  ]),
                  const SizedBox(height: 6),
                  KV('Used', '${plan.i('used')} of ${plan.i('bottles')}'),
                  KV('When', '${scheduleText(plan.s('schedule'), plan.strings('weekdays'))} · ${plural(plan.i('perDelivery'), 'bottle')} each time'),
                  KV('Time', plan.m('slot')?.s('label') ?? ''),
                  KV('Price', '${rupee(plan.i('price'))} a bottle'),
                  KV('Started', dayShort(plan.s('startDate'))),
                  KV('Valid till', dayShort(plan.s('validTill'))),
                  if (plan.sOrNull('projectedEnd') != null) KV('Bottles last till about', dayShort(plan.s('projectedEnd'))),
                  KV('Pause days left', '${plan.i('pauseDaysLeft')}'),
                ]),
              ),
              const Label('Next two weeks · tap a day to change it'),
              Box(child: WeekStrip(week: plan.l('week'), plan: plan, all: true)),
              Row(children: [
                Expanded(child: Btn('Pause', kind: BtnKind.ghost, icon: Icons.pause_rounded, height: 50, onTap: () => pauseSheet(context, plan))),
                const SizedBox(width: 10),
                Expanded(child: Btn(queued ? 'Renewed' : 'Renew', kind: BtnKind.ghost, icon: Icons.autorenew_rounded, height: 50, onTap: queued ? null : () => renewPlan(context, plan))),
              ]),
              RowTile(icon: Icons.tune_rounded, title: 'Change plan', sub: 'Bottles, days or time, from your next plan', onTap: queued ? null : () => push(context, ChoosePlan(offer: renewOffer(plan), renew: true, current: plan))),
              RowTile(icon: Icons.card_giftcard_rounded, title: 'Free bottles: ${me.i('freeBottles')}', sub: 'Used at renewal, ${rupee(me.m('config')?.i('freeValue', 2500) ?? 2500)} each', onTap: () => push(context, const FreeBottleHistory())),
              const _Autopay(),
              RowTile(icon: Icons.receipt_long_outlined, title: 'Deliveries and payments', sub: 'GST bill for each payment', onTap: () => push(context, const History()), divider: false),
              const Label('Your partner'),
              Box(
                child: Row(children: [
                  Avatar(initials(partner.s('name'))),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Tr(partner.s('name'), style: Tx.strong), Tr('${partner.s('owner')} · ${showPhone(partner.s('phone'))}', style: Tx.small)])),
                  RoundBtn(Icons.call_rounded, label: 'Call', onTap: () => callPhone(partner.s('phone'))),
                  const SizedBox(width: 8),
                  RoundBtn(Icons.chat_outlined, label: 'WhatsApp', onTap: () => whatsApp(partner.s('phone'))),
                ]),
              ),
              LinkBtn('Complaint about your partner', icon: Icons.flag_outlined, onTap: () => push(context, const NewTicket(category: 'Partner'))),
              const SizedBox(height: 4),
              if (plan.b('renews'))
                Btn('Stop after this plan', kind: BtnKind.ghost, height: 50, onTap: () async {
                  if (!await confirm(context, title: 'Stop after this plan?', text: 'Deliveries continue until this plan ends. We won’t remind you to renew.', ok: 'Stop after this plan')) return;
                  if (await run(() => api.post('/plan/stop', {}), done: 'Okay. This is your last plan for now.') != null) await session.refresh();
                })
              else
                const Note('This is your last plan. You can renew any time.'),
              LinkBtn('End the plan now', color: C.redText, onTap: () async {
                final left = plan.i('left');
                if (!await confirm(context, title: 'End the plan now?', text: 'Deliveries stop from tomorrow. The $left ${left == 1 ? 'bottle' : 'bottles'} left are lost and there is no refund. You could pause instead.', ok: 'End plan', danger: true)) return;
                if (await run(() => api.post('/plan/stop', {'now': true, 'confirm': 'END'}), done: 'Plan ended.') != null) await session.refresh();
              }),
            ],
          );
        },
      );
}

class _Autopay extends StatefulWidget {
  const _Autopay();
  @override
  State<_Autopay> createState() => _AutopayState();
}

class _AutopayState extends State<_Autopay> {
  @override
  Widget build(BuildContext context) {
    final a = session.me?.m('autopay') ?? {};
    final days = session.me?.m('config')?.i('autopayNoticeDays', 2) ?? 2;
    Future<void> set(Map<String, dynamic> b) async {
      if (await run(() => api.put('/me/autopay', b)) != null) await session.refresh();
      if (mounted) setState(() {});
    }

    return Box(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      child: Column(children: [
        SwitchRow(title: 'Autopay', sub: 'We remind you $days days before your plan ends. Renewal is one tap.', value: a.b('on'), onChanged: (v) => set({'on': v})),
        if (a.b('on')) SwitchRow(title: 'Use free bottles at renewal', value: a['useFree'] != false, onChanged: (v) => set({'useFree': v})),
      ]),
    );
  }
}

// ------------------------------------------------------------ support form (shared)

class SupportForm extends StatefulWidget {
  const SupportForm({super.key, this.kind = 'other'});
  final String kind;
  @override
  State<SupportForm> createState() => _SupportFormState();
}

class _SupportFormState extends State<SupportForm> {
  late String kind = widget.kind;
  final text = TextEditingController();
  @override
  Widget build(BuildContext context) {
    final cfg = session.me?.m('config') ?? session.pme?.m('config') ?? {};
    final phone = cfg.sOrNull('supportPhone');
    return Screen(
      title: 'Write to JalLink',
      sub: 'We reply by phone or WhatsApp, usually the same day.',
      children: [
        const Label('About'),
        Pills<String>(
          options: const [('report_partner', 'My partner'), ('move_address', 'Moving home'), ('change_mode', 'How I buy'), ('other', 'Something else')],
          selected: {kind},
          onTap: (v) => setState(() => kind = v),
        ),
        Field(label: 'Message', controller: text, lines: 5, caps: TextCapitalization.sentences, hint: 'Tell us what happened'),
        if (phone != null) LinkBtn('Or call JalLink: ${showPhone(phone)}', icon: Icons.call_rounded, onTap: () => callPhone(phone)),
      ],
      bottom: Btn('Send', onTap: () async {
        if (text.text.trim().length < 5) return toast('Write a few words so we can help.');
        if (await run(() => api.post('/support', {'kind': kind, 'message': text.text.trim()}), done: 'Sent. We’ll get back to you.') != null && context.mounted) Navigator.pop(context);
      }),
    );
  }
}
