import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/links.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/session.dart';
import '../../core/i18n.dart';

class BenefitsTab extends StatefulWidget {
  const BenefitsTab({super.key});
  @override
  State<BenefitsTab> createState() => _BenefitsTabState();
}

class _BenefitsTabState extends State<BenefitsTab> {
  final _loader = GlobalKey<LoaderState>();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final me = session.me ?? {};
          final cfg = me.m('config') ?? {};
          final mode = me.sOrNull('mode');
          if (mode != 'benefits') return _NotBenefits(mode: mode, cfg: cfg);
          return Loader(
            key: _loader,
            load: () => api.get('/levels'),
            builder: (context, d, reload) {
              Future<void> again() async {
                await reload();
                await session.refresh();
              }

              final levels = d.l('levels');
              final waiting = levels.where((l) => l.b('waitingForMe')).toList();
              final gives = levels.where((l) => l.b('iGive') && !l.b('waitingForMe') && (l.s('status') == 'active' || l.s('status') == 'pending')).toList();
              final gets = levels.where((l) => !l.b('iGive') && !l.b('waitingForMe') && (l.s('status') == 'active' || l.s('status') == 'pending')).toList();
              final hasPlan = me.m('plan') != null;
              return Screen(
                title: 'Benefits',
                back: false,
                onRefresh: again,
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(24)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Tr('Your credit', style: TextStyle(color: C.inkSoft, fontSize: 14)),
                      Tr(rupee(d.i('credit')), style: Tx.d(40, color: Colors.white)),
                      Tr('Used by itself on your next plan. ${rupee(d.i('earned'))} earned so far.', style: const TextStyle(color: Color(0xFFCFE3E0), fontSize: 14)),
                    ]),
                  ),
                  Row(children: [
                    Expanded(child: _Count(title: 'You get', n: d.i('received'), max: d.i('receiveMax'), sub: '${cfg.i('levelPct', 5)}% of their plan each time')),
                    const SizedBox(width: 10),
                    Expanded(child: _Count(title: 'You give', n: d.i('given'), max: d.i('giveMax'), sub: 'From your ${cfg.i('benefitsPct', 15)}% extra')),
                  ]),
                  if (waiting.isNotEmpty) ...[
                    const Label('Waiting for you'),
                    for (final l in waiting) _LevelRow(l: l, onDone: again),
                  ],
                  if (!hasPlan) const Note('You need a running plan to send level requests.', tone: Tone.marigold),
                  if (hasPlan)
                    Row(children: [
                      Expanded(child: Btn('Give a level', icon: Icons.card_giftcard_rounded, height: 50, onTap: d.i('given') >= d.i('giveMax') ? null : () async => _send(context, 'give', again))),
                      const SizedBox(width: 10),
                      Expanded(child: Btn('Ask for one', kind: BtnKind.ghost, height: 50, onTap: d.i('received') >= d.i('receiveMax') ? null : () async => _send(context, 'ask', again))),
                    ]),
                  const Label('You get from'),
                  if (gets.isEmpty) const P('Nobody yet. Ask friends and family with JalLink Benefits to give you a level.'),
                  for (final l in gets) _LevelRow(l: l, onDone: again),
                  const Label('You give to'),
                  if (gives.isEmpty) const P('Nobody yet. Give a level to someone you know; they get credit each time you buy a plan.'),
                  for (final l in gives) _LevelRow(l: l, onDone: again),
                ],
              );
            },
          );
        },
      );

  Future<void> _send(BuildContext context, String kind, Future<void> Function() done) async {
    final phone = TextEditingController();
    String? error;
    await sheet<void>(context, (ctx) => StatefulBuilder(
          builder: (ctx, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Tr(kind == 'give' ? 'Give a level' : 'Ask for a level', style: Tx.d(26)),
            Tr(kind == 'give' ? 'They get credit each time you buy a plan. They need JalLink Benefits too.' : 'You get credit each time they buy a plan. They choose to accept.', style: Tx.bodyMuted),
            const SizedBox(height: 14),
            PhoneField(controller: phone, label: 'Their mobile number', error: error, autofocus: true),
            const SizedBox(height: 14),
            Btn('Send request', onTap: () async {
              if (!validPhone(phone.text)) return set(() => error = 'Enter a 10-digit mobile number.');
              try {
                final r = await api.post('/levels/$kind', {'phone': phone.text.trim()});
                if (ctx.mounted) Navigator.pop(ctx);
                toast(r.b('joined') ? 'Request sent.' : 'Request sent. They’ll see it when they join JalLink.');
                if (!r.b('joined')) {
                  whatsApp(phone.text.trim(), 'I sent you a JalLink level. Install JalLink to get water jars delivered, and accept it to share credit.').ignore();
                }
                await done();
              } on ApiException catch (e) {
                set(() => error = e.message);
              }
            }),
          ]),
        ));
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.title, required this.n, required this.max, required this.sub});
  final String title, sub;
  final int n, max;
  @override
  Widget build(BuildContext context) => Box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Tr(title, style: Tx.small),
          Tr('$n of $max', style: Tx.d(26)),
          const SizedBox(height: 8),
          ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: max == 0 ? 0 : n / max, minHeight: 7, backgroundColor: C.paper, color: C.water)),
          const SizedBox(height: 8),
          Tr(sub, style: const TextStyle(fontSize: 12.5, color: C.muted)),
        ]),
      );
}

class _LevelRow extends StatelessWidget {
  const _LevelRow({required this.l, required this.onDone});
  final Json l;
  final Future<void> Function() onDone;
  @override
  Widget build(BuildContext context) {
    final o = l.m('other') ?? {};
    final name = o.sOrNull('name') ?? showPhone(o.s('phone'));
    final pending = l.s('status') == 'pending';
    final waiting = l.b('waitingForMe');
    final String sub;
    if (waiting) {
      sub = l.s('askedBy') == 'giver' ? 'Wants to give you a level' : 'Asks you for a level';
    } else if (pending) {
      sub = 'Waiting for them to accept';
    } else if (l.b('iGive')) {
      sub = 'Gets credit when you buy';
    } else {
      sub = l.b('giverActive') ? '${rupee(l.i('earned'))} earned so far' : 'Their plan has ended. ${rupee(l.i('earned'))} earned so far';
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
      child: Column(children: [
        Row(children: [
          Avatar(initials(o.sOrNull('name') ?? 'J'), size: 40),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Tr(name, style: Tx.strong), Tr(sub, style: Tx.small)])),
          if (pending && !waiting)
            TextButton(
              onPressed: () async {
                if (await run(() => api.post('/levels/${l.s('id')}/cancel'), done: 'Request cancelled.') != null) await onDone();
              },
              child: const Tr('Cancel', style: TextStyle(color: C.muted)),
            ),
        ]),
        if (waiting)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(children: [
              Expanded(child: Btn('Decline', kind: BtnKind.ghost, height: 44, onTap: () async {
                if (await run(() => api.post('/levels/${l.s('id')}/decline')) != null) await onDone();
              })),
              const SizedBox(width: 10),
              Expanded(child: Btn('Accept', height: 44, onTap: () async {
                if (await run(() => api.post('/levels/${l.s('id')}/accept'), done: 'Level accepted.') != null) await onDone();
              })),
            ]),
          ),
      ]),
    );
  }
}

class _NotBenefits extends StatelessWidget {
  const _NotBenefits({required this.mode, required this.cfg});
  final String? mode;
  final Json cfg;
  @override
  Widget build(BuildContext context) => Screen(
        title: 'Benefits',
        back: false,
        onRefresh: session.refresh,
        children: [
          if (mode == 'direct') ...[
            Box(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Tr('You buy with Direct Delivery', style: Tx.d(22)),
                const SizedBox(height: 6),
                const P('Just water: the plan price and the JalLink fee. Levels and credit are part of JalLink Benefits, which you didn’t choose.'),
              ]),
            ),
            const Note('This choice is made once. If you chose it by mistake, write to JalLink.'),
          ] else ...[
            Tr('Two ways to buy', style: Tx.d(22)),
            const P('You choose once, when you buy your first plan.'),
            Box(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Tr('Direct Delivery', style: Tx.title), const SizedBox(height: 4), const P('Just water. The plan price and a small JalLink fee.')])),
            Box(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Tr('JalLink Benefits', style: Tx.title),
                const SizedBox(height: 4),
                P('Pay ${cfg.i('benefitsPct', 15)}% more and share it as ${cfg.i('levelsGive', 3)} levels with people you know. Get up to ${cfg.i('levelsReceive', 10)} levels back: each gives you ${cfg.i('levelPct', 5)}% of that person’s plan every time they buy, as credit on your next plan.'),
              ]),
            ),
          ],
        ],
      );
}
