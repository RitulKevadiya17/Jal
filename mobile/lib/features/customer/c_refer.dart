import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/json.dart';
import '../../data/remote.dart';
import '../../data/store.dart';

/// One referral code per customer. Friend gets a welcome discount on the first plan;
/// I get credit after the friend's first delivery. Credit is only a discount, never cash.
class ReferTab extends ConsumerStatefulWidget {
  const ReferTab({super.key});
  @override
  ConsumerState<ReferTab> createState() => _ReferTabState();
}

class _ReferTabState extends ConsumerState<ReferTab> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final r = me.m('referral') ?? const {};
    final cr = me.m('credit') ?? const {};
    final code = r.s('code');
    return AppPage(
      title: 'Refer & credit',
      showBack: false,
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            HeroCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Invite neighbours to JalLink', style: sora(19, color: Colors.white)),
                const Gap(6),
                Text('Your friend gets ${rs(r.i('friendDiscount'))} off their first plan. You get ${rs(r.i('reward'))} JalLink credit after their first jar is delivered.',
                    style: const TextStyle(color: Color(0xFFD7E6F5), height: 1.4)),
                const Gap(14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    Expanded(child: Text(code.isEmpty ? '—' : code, style: sora(22, color: Colors.white).copyWith(letterSpacing: 2))),
                    IconButton(
                      tooltip: 'Copy',
                      onPressed: code.isEmpty
                          ? null
                          : () {
                              Clipboard.setData(ClipboardData(text: code));
                              toast(context, 'Code copied');
                            },
                      icon: const Icon(Icons.copy_rounded, color: Colors.white),
                    ),
                  ]),
                ),
                const Gap(10),
                GradButton(label: 'Share on WhatsApp', icon: Icons.share_rounded, onTap: () => openWhatsApp('', r.s('shareText'))),
              ]),
            ),
            const SectionTitle('Your credit'),
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(rs(cr.i('available')), style: sora(26, color: c.text))),
                  Muted('Received ${rs(cr.i('received'))}\nUsed ${rs(cr.i('used'))}', size: 12.5),
                ]),
                const Muted('Taken off your next plan automatically (up to half the plan price). Credit is not cash and cannot be withdrawn.', size: 12.5),
                for (final e in cr.l('entries').take(8))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(e.s('title'), style: TextStyle(color: c.text, fontWeight: FontWeight.w600)),
                          Muted(e.s('detail'), size: 12),
                        ]),
                      ),
                      Text('${e.i('amount') >= 0 ? '+' : '−'}${rs2(e.i('amount').abs())}',
                          style: TextStyle(fontWeight: FontWeight.w700, color: e.i('amount') >= 0 ? c.ok : c.text)),
                    ]),
                  ),
              ]),
            ),
            if (r.m('invitedBy') != null)
              InfoBox(
                'You joined with ${r.m('invitedBy')!.s('name', 'a friend')}\'s code.'
                '${r.m('invitedBy')!.b('welcomeAvailable') ? ' Your welcome discount is applied on your first plan.' : ''}',
                tone: Tone.ok,
                icon: Icons.card_giftcard_rounded,
              ),
            if (r.b('canEnterCode')) ...[
              const SectionTitle('Have a friend\'s code?'),
              Row(children: [
                Expanded(child: TextField(controller: _code, textCapitalization: TextCapitalization.characters, decoration: fieldDecoration(context, hint: 'JAL-XXXXXX'))),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(90, 52)),
                  onPressed: () async {
                    if (_code.text.trim().isEmpty) return;
                    if (await ref.read(sessionProvider.notifier).act('POST', '/me/referral', {'code': _code.text.trim().toUpperCase()}) != null && context.mounted) {
                      toast(context, 'Code added. The discount is applied on your first plan.');
                    }
                  },
                  child: const Text('Add'),
                ),
              ]),
            ],
            const SectionTitle('Friends you invited'),
            if (r.l('friends').isEmpty) const Muted('Nobody yet. Share your code with neighbours.'),
            if (r.l('friends').isNotEmpty)
              ListGroup(children: [
                for (final f in r.l('friends'))
                  RowTile(
                    leading: Avatar(initialsOf(f.s('name'))),
                    title: f.s('name'),
                    subtitle: '${f.s('date')} · ${switch (f.s('status')) {
                      'rewarded' => 'You got ${rs(r.i('reward'))}',
                      'not_eligible' => 'Not eligible (same home)',
                      _ => 'Waiting for their first delivery',
                    }}',
                    chevron: false,
                  ),
              ]),
            const SectionTitle('Rules'),
            InfoBox(
              '• Reward after your friend\'s first jar is delivered.\n'
              '• Up to ${r.i('monthlyLimit', 10)} rewards a month.\n'
              '• Credit expires 6 months after you get it.\n'
              '• Not for the same home or your own second number.\n'
              '• Rewards never depend on ratings or reviews.',
              tone: Tone.sky,
            ),
          ]);
        }),
      ],
    );
  }
}
