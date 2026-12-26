import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/links.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/session.dart';
import '../../core/i18n.dart';

// ============================================================ stage

bool _celebrating = false;

class StageTab extends StatelessWidget {
  const StageTab({super.key});
  @override
  Widget build(BuildContext context) => Loader(
        load: () => api.get('/partner/stage'),
        builder: (context, d, reload) {
          final stages = [...d.l('stages')]..sort((a, b) => a.i('from').compareTo(b.i('from')));
          final life = d.i('lifetime');
          final top = stages.isEmpty ? 1 : stages.last.i('from');
          final next = d.m('next');
          final unseen = d.l('events').where((e) => e['seen'] == false).toList();
          if (unseen.isNotEmpty && !_celebrating) {
            _celebrating = true;
            WidgetsBinding.instance.addPostFrameCallback((_) => _celebrate(context, unseen.last, reload).whenComplete(() => _celebrating = false));
          }
          return Screen(
            title: 'Your stage',
            sub: 'Every bottle your team delivers fills it.',
            back: false,
            onRefresh: reload,
            children: [
              SizedBox(
                height: 360,
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _Tank(fill: (life / top).clamp(0.0, 1.0)),
                  const SizedBox(width: 16),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) => Stack(children: [
                        for (final s in stages)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: (box.maxHeight - 64) * (s.i('from') / top),
                            child: _StageLabel(s: s, reached: life >= s.i('from')),
                          ),
                        Positioned(left: 0, right: 0, bottom: 0, child: _StageLabel(s: const {'name': 'Silver', 'from': 0}, reached: true)),
                      ]),
                    ),
                  ),
                ]),
              ),
              Box(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Tr('${count(life)} bottles delivered', style: Tx.d(24)),
                  Tr(next == null ? 'You reached the top stage. Thank you!' : '${count(d.i('toNext'))} more to ${next.s('name')}.', style: Tx.bodyMuted),
                ]),
              ),
              Btn('Refer a partner', kind: BtnKind.ghost, icon: Icons.group_add_outlined, height: 50, onTap: () async => push(context, const Referrals())),
            ],
          );
        },
      );

  Future<void> _celebrate(BuildContext context, Json e, Future<void> Function() reload) async {
    await api.post('/partner/stage/seen').catchError((_) => <String, dynamic>{});
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: C.ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Jar(fill: 1, width: 110, label: 'Full'),
            const SizedBox(height: 16),
            Tr('You reached ${_cap(e.s('stage'))}!', textAlign: TextAlign.center, style: Tx.d(28, color: Colors.white)),
            const SizedBox(height: 8),
            Tr(
              (e.i('reward') > 0 ? '${rupee(e.i('reward'))} is coming to your wallet. JalLink adds it after a quick check.' : 'JalLink will call you to arrange your benefit.') +
                  (_next(e.s('stage')) == null ? '' : '\n\nNext: ${_next(e.s('stage'))!.s('name')} at ${count(_next(e.s('stage'))!.i('from'))} bottles.'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFCFE3E0), fontSize: 15.5),
            ),
            const SizedBox(height: 18),
            Btn('Thank you', kind: BtnKind.marigold, onTap: () async => Navigator.pop(ctx)),
          ]),
        ),
      ),
    );
    await reload();
  }
}

Json? _next(String stage) {
  final st = [...(session.pme?.m('config')?.l('stages') ?? const <Json>[])]..sort((a, b) => a.i('from').compareTo(b.i('from')));
  final i = st.indexWhere((x) => x.s('code') == stage);
  return i >= 0 && i + 1 < st.length ? st[i + 1] : null;
}

String _cap(String s) => s.isEmpty ? s : s.replaceAll('_', ' ').replaceFirst(s[0], s[0].toUpperCase());

class _Tank extends StatelessWidget {
  const _Tank({required this.fill});
  final double fill;
  @override
  Widget build(BuildContext context) => Container(
        width: 110,
        decoration: BoxDecoration(color: const Color(0xFFF7FBFC), borderRadius: BorderRadius.circular(24), border: Border.all(color: C.ink, width: 2.2)),
        clipBehavior: Clip.antiAlias,
        alignment: Alignment.bottomCenter,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: fill),
          duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 1200),
          curve: Curves.easeOutCubic,
          builder: (_, f, __) => FractionallySizedBox(
            heightFactor: f.clamp(0.02, 1.0),
            widthFactor: 1,
            child: const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [C.waterLight, C.water]))),
          ),
        ),
      );
}

class _StageLabel extends StatelessWidget {
  const _StageLabel({required this.s, required this.reached});
  final Json s;
  final bool reached;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Icon(reached ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 17, color: reached ? C.leaf : C.muted),
          const SizedBox(width: 6),
          Flexible(child: Tr(s.s('name'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: reached ? C.ink : C.muted))),
        ]),
        Tr(
          s.i('from') == 0 ? 'Where everyone starts' : '${count(s.i('from'))} bottles · ${s.i('reward_paise') > 0 ? rupee(s.i('reward_paise')) : (s.sOrNull('benefit') ?? tr('Benefit'))}',
          style: const TextStyle(fontSize: 12.5, color: C.muted),
        ),
      ]);
}

/// On track / At risk: compares the good days still needed with the days left.
Widget _refTag(Json r, Json rule) {
  switch (r.s('status')) {
    case 'paid':
      return const Tag('Paid', tone: Tone.leaf);
    case 'qualified':
      return const Tag('Bonus coming', tone: Tone.marigold);
    case 'failed':
      return const Tag('Didn’t qualify', tone: Tone.red);
  }
  if (!r.b('approved')) return const Tag('Waiting');
  final need = rule.i('days', 15) - r.i('goodDays');
  final left = r.iOrNull('daysLeft');
  if (left == null) return const Tag('On track');
  if (need > left) return const Tag('Can’t make it', tone: Tone.red);
  if (need > left * 0.6) return const Tag('At risk', tone: Tone.marigold);
  return const Tag('On track', tone: Tone.leaf);
}

class Referrals extends StatelessWidget {
  const Referrals({super.key});
  @override
  Widget build(BuildContext context) => Loader(
        title: 'Refer a partner',
        load: () => api.get('/partner/referrals'),
        builder: (context, d, reload) {
          final rule = d.m('rule') ?? {};
          final my = session.pme?.m('user')?.s('phone') ?? '';
          return Screen(
            title: 'Refer a partner',
            sub: '${rupee(d.i('bonus'))} to your wallet for each one who does well.',
            onRefresh: reload,
            children: [
              Box(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Tr('How it works', style: Tx.title),
                  const SizedBox(height: 6),
                  P('1. They sign up in JalLink with “I deliver water” and enter your number, +91 ${showPhone(my)}, as who referred them.\n2. The bonus comes when they deliver ${rule.i('min_bottles', 20)}+ bottles a day on ${rule.i('days', 15)} days within their first ${rule.i('within', 60)} days.\n3. It goes to your business owner’s wallet, even if a team member referred them.'),
                ]),
              ),
              Row(children: [
                Expanded(
                  child: Btn('Share on WhatsApp', icon: Icons.chat_outlined, height: 48, onTap: () => whatsApp(null,
                      'Deliver water jars with JalLink: customers near you, a clear route every morning, and your money in your bank. Install JalLink, choose “I deliver water”, and enter my number ${showPhone(my).replaceAll(' ', '')} as who referred you.')),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Btn('Copy my number', kind: BtnKind.ghost, icon: Icons.copy_rounded, height: 48, onTap: () async {
                    await Clipboard.setData(ClipboardData(text: showPhone(my).replaceAll(' ', '')));
                    toast('Copied.');
                  }),
                ),
              ]),
              const Label('Your referrals'),
              if (d.l('referrals').isEmpty) const P('No one yet.'),
              for (final r in d.l('referrals'))
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Tr(r.s('name'), style: Tx.strong),
                        Tr(
                          !r.b('approved')
                              ? 'Waiting for JalLink approval · referred by ${r.s('by')}'
                              : '${r.i('goodDays')} of ${rule.i('days', 15)} good days${r.iOrNull('daysLeft') != null && r.s('status') == 'tracking' ? tr(' · ${r.i('daysLeft')} days left') : ''}',
                          style: Tx.small,
                        ),
                      ]),
                    ),
                    _refTag(r, rule),
                  ]),
                ),
            ],
          );
        },
      );
}

// ============================================================ wallet

class WalletTab extends StatelessWidget {
  const WalletTab({super.key});
  @override
  Widget build(BuildContext context) => Loader(
        load: () => api.get('/partner/wallet'),
        builder: (context, w, reload) => Screen(
          title: 'Wallet',
          back: false,
          onRefresh: reload,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(24)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Tr('You can withdraw', style: TextStyle(color: C.inkSoft, fontSize: 14)),
                Tr(rupee(w.i('available')), style: Tx.d(40, color: Colors.white)),
                const SizedBox(height: 4),
                Tr('${rupee(w.i('checking'))} in the 3-hour check${w.i('held') > 0 ? tr(' · ${rupee(w.i('held'))} on hold for reports') : ''}', style: const TextStyle(color: Color(0xFFCFE3E0), fontSize: 14)),
                const SizedBox(height: 14),
                Btn('Withdraw', kind: BtnKind.marigold, height: 50, onTap: () async {
                  await push(context, Withdraw(wallet: w));
                  await reload();
                }),
              ]),
            ),
            const Note('Each delivery is paid to you 3 hours after you mark it, once the customer’s time to report has passed.'),
            RowTile(
              icon: Icons.account_balance_outlined,
              title: 'Bank account',
              sub: w.m('bank') != null ? '${w.m('bank')!.s('holder')} · ••${w.m('bank')!.s('last4')}' : 'Asked at your first withdrawal',
              onTap: () async {
                await push(context, BankForm(onSaved: (_) => Navigator.of(context).pop()));
                await reload();
              },
            ),
            const Label('Daily earnings'),
            if (w.l('days').isEmpty) const P('Nothing yet. Earnings show here after your first delivery.'),
            for (final d in w.l('days'))
              RowTile(icon: Icons.calendar_today_outlined, title: relDay(d.s('date')), sub: plural(d.i('bottles'), 'bottle'), trailing: Tr(rupee(d.i('amount')), style: Tx.d(18)), onTap: () => push(context, DailyEarnings(date: d.s('date')))),
            if (w.l('bonuses').isNotEmpty) ...[
              const Label('Bonuses'),
              for (final b in w.l('bonuses')) KV(b.s('kind') == 'stage_bonus' ? 'Stage bonus · ${when(b.time('created_at'))}' : 'Referral bonus · ${when(b.time('created_at'))}', rupee(b.i('amount')), color: C.leafText),
            ],
            if (w.l('withdrawals').isNotEmpty) ...[
              const Label('Withdrawals'),
              for (final x in w.l('withdrawals'))
                RowTile(
                  icon: Icons.account_balance_outlined,
                  title: rupee(x.i('amount')),
                  sub: '${when(x.time('requested_at'))}${x.sOrNull('utr') != null ? tr(' · Ref ${x.s('utr')}') : ''}',
                  trailing: Tag(switch (x.s('status')) { 'sent' => 'Sent', 'failed' => 'Failed, returned', _ => 'Being sent' }, tone: switch (x.s('status')) { 'sent' => Tone.leaf, 'failed' => Tone.red, _ => Tone.marigold }),
                ),
            ],
          ],
        ),
      );
}

class DailyEarnings extends StatelessWidget {
  const DailyEarnings({super.key, required this.date});
  final String date;
  @override
  Widget build(BuildContext context) => Loader(
        title: dayShort(date),
        load: () => api.get('/partner/earnings?date=$date'),
        builder: (context, d, reload) => Screen(
          title: dayShort(date),
          sub: '${rupee(d.i('total'))} · ${plural(d.i('bottles'), 'bottle')} · paid to the owner',
          children: [
            for (final r in d.l('rows'))
              RowTile(
                icon: Icons.person_outline_rounded,
                title: '${r.s('name')}${r.s('role') == 'owner' ? tr(' (owner)') : ''}',
                sub: '${plural(r.i('bottles'), 'bottle')}${r.b('extra') ? tr(' · extra from JalLink') : ''}${r.i('covering') > 0 ? tr(' · ${r.i('covering')} covering leave') : ''}',
                trailing: Tr(rupee(r.i('amount')), style: Tx.d(18)),
              ),
            const P('This shows who delivered, so you can pay your team.'),
          ],
        ),
      );
}

class Withdraw extends StatefulWidget {
  const Withdraw({super.key, required this.wallet});
  final Json wallet;
  @override
  State<Withdraw> createState() => _WithdrawState();
}

class _WithdrawState extends State<Withdraw> {
  late Json? bank = widget.wallet.m('bank');
  late final amount = TextEditingController(text: '${widget.wallet.i('available') ~/ 100}');
  String? error;

  @override
  Widget build(BuildContext context) {
    final min = widget.wallet.i('withdrawMin');
    final avail = widget.wallet.i('available');
    if (bank == null) return BankForm(onSaved: (b) => setState(() => bank = b));
    return Screen(
      title: 'Withdraw',
      sub: 'To ${bank!.s('holder')} · bank ••${bank!.s('last4')}',
      children: [
        Field(label: 'Amount (₹)', controller: amount, keyboard: TextInputType.number, formatters: [FilteringTextInputFormatter.digitsOnly], error: error, help: 'You can withdraw up to ${rupee(avail)}. Minimum ${rupee(min)}, once a day, no fee.', onChanged: (_) => setState(() => error = null)),
        Pills<int>(
          options: [
            for (final v in [500, 1000, 2000]) if (v * 100 <= avail && v * 100 >= min) (v, rupee(v * 100)),
            (avail ~/ 100, 'All ${rupee(avail ~/ 100 * 100)}'),
          ],
          selected: {int.tryParse(amount.text) ?? -1},
          onTap: (v) => setState(() {
            amount.text = '$v';
            error = null;
          }),
        ),
        KV('To', '${bank!.s('holder')} · ••${bank!.s('last4')}${bank!.sOrNull('ifsc') != null ? ' · ${bank!.s('ifsc')}' : ''}'),
        const KV('Usually arrives', 'Same working day'),
        if (widget.wallet.s('payouts') == 'manual') const Note('JalLink sends the money to your bank, usually the same working day. You’ll see the bank reference here.'),
        LinkBtn('Change bank account', onTap: () => setState(() => bank = null)),
        if (widget.wallet.l('withdrawals').isNotEmpty) ...[
          const Label('Past withdrawals'),
          for (final x in widget.wallet.l('withdrawals').take(5))
            KV('${rupee(x.i('amount'))} · ${when(x.time('requested_at'))}${x.sOrNull('utr') != null ? tr(' · UTR ${x.s('utr')}') : ''}', switch (x.s('status')) { 'sent' => 'Sent', 'failed' => 'Failed, returned', _ => 'Being sent' }),
        ],
      ],
      bottom: Btn('Withdraw', onTap: () async {
        final rs = int.tryParse(amount.text) ?? 0;
        if (rs * 100 < min) return setState(() => error = 'The minimum is ${rupee(min)}.');
        if (rs * 100 > avail) return setState(() => error = 'You can withdraw up to ${rupee(avail)} now.');
        try {
          await api.post('/partner/withdraw', {'amount': rs});
          toast('${rupee(rs * 100)} is on its way to your bank.');
          if (context.mounted) Navigator.pop(context);
        } on ApiException catch (e) {
          setState(() => error = e.message);
        }
      }),
    );
  }
}

class BankForm extends StatefulWidget {
  const BankForm({super.key, required this.onSaved});
  final ValueChanged<Json> onSaved;
  @override
  State<BankForm> createState() => _BankFormState();
}

class _BankFormState extends State<BankForm> {
  final holder = TextEditingController(text: session.pme?.m('user')?.s('name') ?? '');
  final account = TextEditingController();
  final account2 = TextEditingController();
  final ifsc = TextEditingController();
  final pan = TextEditingController();
  final errors = <String, String>{};

  Future<void> _save() async {
    errors.clear();
    if (holder.text.trim().length < 3) errors['holder'] = 'Name as in the bank';
    if (!RegExp(r'^\d{9,18}$').hasMatch(account.text)) errors['account'] = 'Enter a valid account number';
    if (account2.text != account.text) errors['account2'] = 'The two numbers don’t match';
    if (!RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$').hasMatch(ifsc.text.toUpperCase())) errors['ifsc'] = 'Enter a valid IFSC, like SBIN0001234';
    if (!RegExp(r'^[A-Z]{5}\d{4}[A-Z]$').hasMatch(pan.text.toUpperCase())) errors['pan'] = 'Enter a valid PAN, like ABCDE1234F';
    setState(() {});
    if (errors.isNotEmpty) return;
    try {
      final r = await api.put('/partner/bank', {'holder': holder.text.trim(), 'account': account.text, 'ifsc': ifsc.text.toUpperCase(), 'pan': pan.text.toUpperCase()});
      toast('Bank account saved.');
      widget.onSaved({'holder': holder.text.trim(), 'last4': r.s('last4'), 'ifsc': ifsc.text.toUpperCase()});
    } on ApiException catch (e) {
      if (errors.containsKey(e.code) || ['holder', 'account', 'ifsc', 'pan'].contains(e.code)) {
        setState(() => errors[e.code] = e.message);
      } else {
        toast(e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return Screen(
      title: 'Where should we send it?',
      sub: 'Asked once. The owner’s bank account only.',
      children: [
        Field(label: 'Account holder name', controller: holder, required: true, caps: TextCapitalization.words, error: errors['holder']),
        Field(label: 'Account number', controller: account, required: true, keyboard: TextInputType.number, maxLength: 18, formatters: digits, error: errors['account']),
        Field(label: 'Account number again', controller: account2, required: true, keyboard: TextInputType.number, maxLength: 18, formatters: digits, error: errors['account2']),
        Field(label: 'IFSC', controller: ifsc, required: true, caps: TextCapitalization.characters, maxLength: 11, error: errors['ifsc']),
        Field(label: 'PAN', controller: pan, required: true, caps: TextCapitalization.characters, maxLength: 10, error: errors['pan'], help: 'Needed for payments to your bank. Stored encrypted.'),
      ],
      bottom: Btn('Save bank account', onTap: _save),
    );
  }
}
