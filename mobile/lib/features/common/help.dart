import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/links.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';

/// Help: call, WhatsApp, and written requests (tickets) with JalLink's replies. Both apps.
class HelpCenter extends StatelessWidget {
  const HelpCenter({super.key, required this.cfg, this.faq = const []});
  final Json cfg;
  final List<(String, String)> faq;
  @override
  Widget build(BuildContext context) {
    final phone = cfg.sOrNull('supportPhone');
    final wa = cfg.sOrNull('supportWhatsapp') ?? phone;
    return Loader(
      title: 'Help',
      load: () => api.get('/support/tickets'),
      builder: (context, d, reload) => Screen(
        title: 'Help',
        sub: 'We usually reply the same day.',
        gap: 0,
        onRefresh: reload,
        children: [
          Row(children: [
            if (phone != null) Expanded(child: Btn('Call', kind: BtnKind.ghost, icon: Icons.call_rounded, height: 50, onTap: () => callPhone(phone))),
            if (phone != null && wa != null) const SizedBox(width: 10),
            if (wa != null) Expanded(child: Btn('WhatsApp', kind: BtnKind.ghost, icon: Icons.chat_outlined, height: 50, onTap: () => whatsApp(wa))),
          ]),
          const SizedBox(height: 12),
          Btn('Write to JalLink', icon: Icons.edit_note_rounded, onTap: () async {
            final r = await push<bool>(context, NewTicket(categories: d.strings('categories')));
            if (r == true) await reload();
          }),
          const SizedBox(height: 18),
          const Label('Your requests'),
          if (d.l('items').isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Tr('No requests yet.', style: Tx.bodyMuted)),
          for (final t in d.l('items'))
            RowTile(
              icon: t.s('status') == 'open' ? Icons.mark_chat_unread_outlined : Icons.check_circle_outline_rounded,
              title: '${t.s('code')} · ${tr(t.s('category', 'Other'))}',
              sub: t.s('message'),
              trailing: t.i('replies') > 0 ? Tag(plural(t.i('replies'), 'reply', 'replies'), tone: Tone.leaf) : Tag(t.s('status') == 'open' ? 'Open' : 'Closed'),
              onTap: () async {
                await push(context, Ticket(id: t.s('id')));
                await reload();
              },
            ),
          if (faq.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Label('Good to know'),
            for (final (q, a) in faq)
              ExpansionTile(tilePadding: EdgeInsets.zero, shape: const Border(), title: Tr(q, style: Tx.strong), children: [Padding(padding: const EdgeInsets.only(bottom: 12), child: P(a))]),
          ],
          const SizedBox(height: 8),
          RowTile(icon: Icons.policy_outlined, title: 'Privacy policy and terms', onTap: () => openWeb('$siteUrl/privacy')),
          RowTile(icon: Icons.receipt_long_outlined, title: 'Refunds and cancellations', divider: false, onTap: () => openWeb('$siteUrl/refunds')),
        ],
      ),
    );
  }
}

class NewTicket extends StatefulWidget {
  const NewTicket({super.key, this.categories = const [], this.category});
  final List<String> categories;
  final String? category;
  @override
  State<NewTicket> createState() => _NewTicketState();
}

class _NewTicketState extends State<NewTicket> {
  late String cat = widget.category ?? 'Delivery';
  final text = TextEditingController();
  @override
  Widget build(BuildContext context) {
    final cats = widget.categories.isEmpty ? const ['Delivery', 'Payment', 'Plan', 'Partner', 'Address', 'App', 'Other'] : widget.categories;
    return Screen(
      title: 'Write to JalLink',
      sub: 'You get a ticket number and our reply here.',
      children: [
        const Label('Topic'),
        Pills<String>(options: [for (final c in cats) (c, c)], selected: {cat}, onTap: (v) => setState(() => cat = v)),
        Field(label: 'What happened?', controller: text, lines: 5, caps: TextCapitalization.sentences, hint: 'Tell us in a few words'),
      ],
      bottom: Btn('Send', onTap: () async {
        if (text.text.trim().length < 5) return toast('Write a few words so we can help.');
        final r = await run(() => api.post('/support/tickets', {'category': cat, 'message': text.text.trim()}));
        if (r == null || !context.mounted) return;
        toast('Sent. Your ticket is ${r.s('code')}.');
        Navigator.pop(context, true);
      }),
    );
  }
}

class Ticket extends StatefulWidget {
  const Ticket({super.key, required this.id});
  final String id;
  @override
  State<Ticket> createState() => _TicketState();
}

class _TicketState extends State<Ticket> {
  final text = TextEditingController();
  @override
  Widget build(BuildContext context) => Loader(
        title: 'Request',
        load: () => api.get('/support/tickets/${widget.id}'),
        builder: (context, t, reload) => Screen(
          title: t.s('code'),
          sub: '${tr(t.s('category', 'Other'))} · ${when(t.time('created_at'))}',
          onRefresh: reload,
          children: [
            _Bubble(text: t.s('message'), mine: true, at: t.time('created_at')),
            for (final r in t.l('replies')) _Bubble(text: r.s('body'), mine: !r.b('from_admin'), at: r.time('created_at')),
            if (t.s('status') == 'closed') const Note('JalLink closed this request. Write below if you still need help.'),
            Field(label: 'Reply', controller: text, lines: 3, caps: TextCapitalization.sentences),
          ],
          bottom: Btn('Send reply', onTap: () async {
            if (text.text.trim().isEmpty) return;
            if (await run(() => api.post('/support/tickets/${widget.id}/reply', {'message': text.text.trim()})) == null) return;
            text.clear();
            await reload();
          }),
        ),
      );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.mine, this.at});
  final String text;
  final bool mine;
  final DateTime? at;
  @override
  Widget build(BuildContext context) => Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          decoration: BoxDecoration(color: mine ? C.tealTint : C.surface, border: Border.all(color: C.line), borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!mine) const Tr('JalLink', style: TextStyle(fontWeight: FontWeight.w700, color: C.navy, fontSize: 13)),
            Tr(text, style: Tx.body),
            if (at != null) Tr(when(at), style: const TextStyle(fontSize: 12, color: C.muted)),
          ]),
        ),
      );
}
