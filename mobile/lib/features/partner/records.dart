import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/links.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/session.dart';
import '../common/upload.dart';

/// The 7 documents JalLink checks before a partner goes live. Each shows its status; a rejected one
/// says why and can be uploaded again.
class DocumentsPage extends StatelessWidget {
  const DocumentsPage({super.key});
  @override
  Widget build(BuildContext context) => Loader(
        title: 'Documents',
        load: () => api.get('/partner/documents'),
        builder: (context, d, reload) => Screen(
          title: 'Documents',
          sub: '${d.i('done')} of ${d.i('total')} checked by JalLink',
          onRefresh: reload,
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: d.i('total') == 0 ? 0 : d.i('done') / d.i('total'), minHeight: 8, color: C.green, backgroundColor: C.line)),
            for (final x in d.l('items'))
              Box(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Icon(switch (x.s('status')) { 'verified' => Icons.verified_rounded, 'rejected' => Icons.error_outline_rounded, 'pending' => Icons.hourglass_top_rounded, _ => Icons.upload_file_rounded },
                      color: switch (x.s('status')) { 'verified' => C.leaf, 'rejected' => C.red, 'pending' => C.marigoldDeep, _ => C.muted }),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Tr(x.s('name'), style: Tx.strong),
                      Tr(switch (x.s('status')) {
                        'verified' => 'Checked${x.sOrNull('last4') != null ? ' · ••${x.s('last4')}' : ''}',
                        'pending' => 'JalLink is checking',
                        'rejected' => x.s('reason', 'Upload again'),
                        _ => 'Not uploaded',
                      }, style: TextStyle(fontSize: 13, color: x.s('status') == 'rejected' ? C.redText : C.muted)),
                    ]),
                  ),
                  if (x.s('status') != 'verified' && session.pme?.s('role') == 'owner')
                    Btn(x.s('status') == 'missing' ? 'Upload' : 'Upload again', kind: BtnKind.ghost, height: 38, expand: false, onTap: () async {
                      if (await push<bool>(context, DocUpload(kind: x.s('kind'), name: x.s('name'))) == true) await reload();
                    }),
                ]),
              ),
            const Note('Your documents are kept private. Only JalLink’s checking team can see them.'),
          ],
        ),
      );
}

class DocUpload extends StatefulWidget {
  const DocUpload({super.key, required this.kind, required this.name});
  final String kind, name;
  @override
  State<DocUpload> createState() => _DocUploadState();
}

class _DocUploadState extends State<DocUpload> {
  final number = TextEditingController();
  String? fileId, url;
  bool get needsNumber => const ['aadhaar', 'pan', 'gst', 'rc', 'licence'].contains(widget.kind);
  String get hint => switch (widget.kind) { 'aadhaar' => '12 digits', 'pan' => 'ABCDE1234F', 'gst' => '24ABCDE1234F1Z5', 'rc' => 'GJ05AB1234', _ => '' };
  @override
  Widget build(BuildContext context) => Screen(
        title: widget.name,
        sub: 'A clear photo, all corners showing.',
        children: [
          InkWell(
            onTap: () async {
              final f = await pickAndUpload(context, 'document');
              if (f != null) setState(() { fileId = f.s('id'); url = f.s('url'); });
            },
            child: Stack(children: [
              NetPic(url, height: 200, private: true),
              Positioned(right: 10, bottom: 10, child: Tag(url == null ? 'Add photo' : 'Change photo', icon: Icons.photo_camera_outlined)),
            ]),
          ),
          if (needsNumber) Field(label: widget.kind == 'rc' ? 'Vehicle number' : '${widget.name} number', controller: number, caps: TextCapitalization.characters, hint: hint),
        ],
        bottom: Btn('Send to JalLink', onTap: () async {
          if (fileId == null) return toast('Add a photo first.');
          final r = await run(() => api.put('/partner/documents/${widget.kind}', {'fileId': fileId, if (needsNumber) 'number': number.text.trim()}), done: 'Sent. JalLink will check it.');
          if (r != null && context.mounted) Navigator.pop(context, true);
        }),
      );
}

/// Records: notices, leave history, statements, the partner agreement.
class RecordsPage extends StatelessWidget {
  const RecordsPage({super.key});
  @override
  Widget build(BuildContext context) => Screen(
        title: 'Records',
        gap: 0,
        children: [
          RowTile(icon: Icons.report_gmailerrorred_outlined, title: 'Notices', sub: 'Complaints, warnings and penalties', onTap: () => push(context, const NoticesPage())),
          RowTile(icon: Icons.event_busy_outlined, title: 'Leave history', sub: 'Days you were OFF', onTap: () => push(context, const LeaveHistory())),
          RowTile(icon: Icons.receipt_long_outlined, title: 'Statements and tax', sub: 'Month by month', onTap: () => push(context, const Statements())),
          RowTile(icon: Icons.handshake_outlined, title: 'Partner agreement', sub: 'The rules you agreed to', divider: false, onTap: () => openWeb('$siteUrl/partner-rules')),
        ],
      );
}

class NoticesPage extends StatelessWidget {
  const NoticesPage({super.key});
  @override
  Widget build(BuildContext context) => Loader(
        title: 'Notices',
        load: () => api.get('/partner/notices'),
        builder: (context, d, reload) {
          final cfg = session.pme?.m('config') ?? {};
          return Screen(
            title: 'Notices',
            sub: 'Explain within ${cfg.i('explainHours', 24)} hours. JalLink decides with proof.',
            onRefresh: reload,
            children: [
              Note('First proven notice in 3 months is a warning. After that, ${rupee(cfg.i('penalty', 50000))} each. Two penalties in a month: 2 days suspended, and your customers are served by nearby partners.', tone: Tone.marigold),
              if (d.l('items').isEmpty) const Empty(text: 'No notices. Keep it up!', icon: Icons.verified_outlined),
              for (final n in d.l('items'))
                Box(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Tr(n.s('title'), style: Tx.strong)),
                      Tag(switch (n.s('status')) { 'open' => 'Open', 'warning' => 'Warning', 'penalty' => 'Penalty ${rupee(n.i('amount'))}', 'dismissed' => 'No action', _ => n.s('status') },
                          tone: switch (n.s('status')) { 'penalty' => Tone.red, 'warning' => Tone.marigold, 'dismissed' => Tone.leaf, _ => Tone.teal }),
                    ]),
                    Tr(when(n.time('at')), style: Tx.small),
                    if (n.sOrNull('details') != null) Padding(padding: const EdgeInsets.only(top: 6), child: Tr(n.s('details'), style: Tx.body)),
                    if (n.sOrNull('explanation') != null) Padding(padding: const EdgeInsets.only(top: 6), child: Tr('${tr('You said')}: ${n.s('explanation')}', style: Tx.bodyMuted)),
                    if (n.b('canExplain')) ...[
                      const SizedBox(height: 8),
                      Tr('Explain by ${when(n.time('explainBy'))}', style: const TextStyle(color: C.redText, fontWeight: FontWeight.w600, fontSize: 13.5)),
                      const SizedBox(height: 6),
                      Btn('Explain', height: 44, onTap: () async {
                        if (await _explain(context, n.s('id')) == true) await reload();
                      }),
                    ],
                  ]),
                ),
            ],
          );
        },
      );

  Future<bool?> _explain(BuildContext context, String id) {
    final c = TextEditingController();
    return sheet<bool>(
      context,
      (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Tr('What happened?', style: Tx.d(24)),
          const SizedBox(height: 10),
          Field(label: 'Your explanation', controller: c, lines: 4, caps: TextCapitalization.sentences, autofocus: true),
          const SizedBox(height: 10),
          Btn('Send', onTap: () async {
            if (await run(() => api.post('/partner/notices/$id/explain', {'explanation': c.text.trim()}), done: 'Sent to JalLink.') != null && ctx.mounted) Navigator.pop(ctx, true);
          }),
        ]),
      ),
    );
  }
}

class LeaveHistory extends StatelessWidget {
  const LeaveHistory({super.key});
  @override
  Widget build(BuildContext context) => Loader(
        title: 'Leave history',
        load: () => api.get('/partner/days'),
        builder: (context, d, reload) => Screen(
          title: 'Leave history',
          gap: 0,
          onRefresh: reload,
          children: [
            if (d.l('history').isEmpty) const Empty(text: 'No days off yet.', icon: Icons.event_available_outlined),
            for (final x in d.l('history'))
              RowTile(
                icon: Icons.event_busy_outlined,
                title: dayLong(x.s('date')),
                trailing: Tag(switch (x.s('how')) { 'advance' => 'Advance leave', 'same_day' => 'Same-day leave', 'suspended' => 'Suspended', _ => x.s('how') },
                    tone: switch (x.s('how')) { 'advance' => Tone.leaf, 'same_day' => Tone.marigold, _ => Tone.red }),
              ),
          ],
        ),
      );
}

class Statements extends StatelessWidget {
  const Statements({super.key});
  @override
  Widget build(BuildContext context) => Loader(
        title: 'Statements',
        load: () => api.get('/partner/statements'),
        builder: (context, d, reload) => Screen(
          title: 'Statements',
          sub: 'Your earnings by month, for your records and tax.',
          onRefresh: reload,
          children: [
            if (d.l('months').isEmpty) const Empty(text: 'Nothing yet.', icon: Icons.receipt_long_outlined),
            for (final m in d.l('months'))
              Box(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Tr(_month(m.s('month')), style: Tx.title),
                  const SizedBox(height: 4),
                  KV('Deliveries (${m.i('bottles')} bottles)', rupee(m.i('deliveries'))),
                  if (m.i('bonus') > 0) KV('Bonuses', rupee(m.i('bonus'))),
                  KV('Charges and penalties', '−${rupee(m.i('deductions'))}'),
                  KV('Withdrawn to bank', rupee(m.i('withdrawn'))),
                ]),
              ),
          ],
        ),
      );
}

String _month(String ym) {
  if (ym.length < 7) return ym;
  return '${dayMonth('$ym-01').replaceFirst(RegExp(r'^\d+\s*'), '')} ${ym.substring(0, 4)}';
}
