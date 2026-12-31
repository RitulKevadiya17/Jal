import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/links.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/session.dart';

/// Invite friends: each time a friend who joined with your code renews, you get 1 free bottle.
class InviteTab extends StatefulWidget {
  const InviteTab({super.key});
  @override
  State<InviteTab> createState() => _InviteTabState();
}

class _InviteTabState extends State<InviteTab> {
  final _key = GlobalKey<LoaderState>();
  @override
  Widget build(BuildContext context) => Loader(
        key: _key,
        load: () => api.get('/invite'),
        builder: (context, d, reload) {
          final value = d.i('freeValue', 2500);
          return Screen(
            title: 'Invite friends',
            sub: 'Get 1 free bottle every time a friend renews.',
            back: false,
            onRefresh: reload,
            children: [
              Box(
                color: C.navy,
                border: false,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Tr('Your code', style: TextStyle(color: Colors.white70, fontSize: 14)),
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(child: SelectableText(d.s('code'), style: Tx.d(34, color: Colors.white))),
                    IconButton(
                      tooltip: tr('Copy code'),
                      icon: const Icon(Icons.copy_rounded, color: Colors.white),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: d.s('code')));
                        toast('Code copied.');
                      },
                    ),
                  ]),
                  const SizedBox(height: 10),
                  Btn('Share on WhatsApp', icon: Icons.share_rounded, onTap: () => shareText(tr(d.s('share')))),
                ]),
              ),
              Row(children: [
                Expanded(child: _Stat('${d.i('freeBottles')}', 'Free bottles now')),
                const SizedBox(width: 10),
                Expanded(child: _Stat('${d.i('count')} of ${d.i('max')}', 'Friends joined')),
                const SizedBox(width: 10),
                Expanded(child: _Stat('${d.i('earnedTotal')}', 'Earned in all')),
              ]),
              Box(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Tr('How it works', style: Tx.title),
                  const SizedBox(height: 8),
                  _Step('1', 'Share your code. Your friend enters it when they join.'),
                  _Step('2', 'Your friend buys a plan. Joining alone gives no bottle.'),
                  _Step('3', 'Each time they renew, you get 1 free bottle (worth ${rupee(value)}).'),
                  _Step('4', 'Use free bottles on your next renewal or a live order. The ₹100 platform fee is always paid.'),
                ]),
              ),
              if (d.b('canEnterCode'))
                RowTile(icon: Icons.card_giftcard_rounded, title: 'Have a friend’s code?', sub: 'You can enter one code, once', onTap: () async {
                  if (await enterCodeSheet(context) == true) await reload();
                })
              else if (d.m('joinedWith') != null)
                Note('You joined with ${d.m('joinedWith')!.s('name')}’s code.', tone: Tone.leaf),
              const Label('My friends'),
              if (d.l('friends').isEmpty) const Tr('No friends yet. Share your code to start.', style: Tx.bodyMuted),
              for (final f in d.l('friends'))
                RowTile(
                  icon: Icons.person_outline_rounded,
                  title: f.s('name'),
                  sub: 'Joined ${when(f.time('joined'))}${f.b('active') ? tr(' · plan running') : ''}',
                  trailing: Tag(plural(f.i('earned'), 'free bottle'), tone: f.i('earned') > 0 ? Tone.leaf : Tone.teal),
                ),
              RowTile(icon: Icons.history_rounded, title: 'Free-bottle history', divider: false, onTap: () => push(context, const FreeBottleHistory())),
            ],
          );
        },
      );
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value, label;
  @override
  Widget build(BuildContext context) => Box(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        child: Column(children: [Tr(value, style: Tx.d(22, color: C.navy)), const SizedBox(height: 2), Tr(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: C.muted))]),
      );
}

class _Step extends StatelessWidget {
  const _Step(this.n, this.text);
  final String n, text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 24, height: 24, alignment: Alignment.center, decoration: const BoxDecoration(color: C.tealTint, shape: BoxShape.circle), child: Text(n, style: const TextStyle(fontWeight: FontWeight.w700, color: C.navy, fontSize: 13))),
          const SizedBox(width: 10),
          Expanded(child: Tr(text, style: Tx.body)),
        ]),
      );
}

/// Enter a friend's code (once). Also offered during sign-up.
Future<bool?> enterCodeSheet(BuildContext context) {
  final code = TextEditingController(text: 'JL-');
  return sheet<bool>(
    context,
    (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Tr('Friend’s code', style: Tx.d(24)),
        const SizedBox(height: 6),
        const Tr('Your friend gets a free bottle each time you renew. You can enter one code only.', style: Tx.small),
        const SizedBox(height: 12),
        Field(label: 'Code', controller: code, caps: TextCapitalization.characters, hint: 'JL-AB12', autofocus: true),
        const SizedBox(height: 12),
        Btn('Save code', onTap: () async {
          if (await run(() => api.post('/invite/code', {'code': code.text.trim()}), done: 'Code saved.') == null) return;
          session.refresh().ignore();
          if (ctx.mounted) Navigator.pop(ctx, true);
        }),
      ]),
    ),
  );
}

class FreeBottleHistory extends StatelessWidget {
  const FreeBottleHistory({super.key});
  @override
  Widget build(BuildContext context) => Loader(
        title: 'Free bottles',
        load: () => api.get('/free-bottles'),
        builder: (context, d, reload) => Screen(
          title: 'Free bottles',
          sub: 'You have ${plural(d.i('balance'), 'free bottle')} · ${rupee(d.i('value'))} each',
          gap: 0,
          onRefresh: reload,
          children: [
            if (d.l('items').isEmpty) const Empty(text: 'No free bottles yet. Invite friends to earn them.', icon: Icons.card_giftcard_rounded),
            for (final x in d.l('items'))
              RowTile(
                icon: x.i('delta') > 0 ? Icons.add_circle_outline_rounded : Icons.remove_circle_outline_rounded,
                tone: x.i('delta') > 0 ? C.leaf : C.muted,
                title: x.s('note'),
                sub: when(x.time('at')),
                trailing: Tr('${x.i('delta') > 0 ? '+' : ''}${x.i('delta')}', style: Tx.d(18, color: x.i('delta') > 0 ? C.leafText : C.ink)),
              ),
          ],
        ),
      );
}
