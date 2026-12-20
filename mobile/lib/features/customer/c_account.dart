import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/remote.dart';
import '../../data/store.dart';

class AccountTab extends ConsumerWidget {
  const AccountTab({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final u = me.m('user') ?? const {};
    final biz = me.m('business');
    return AppPage(title: 'Account', showBack: false, children: [
      Builder(builder: (context) {
        final c = context.c;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AppCard(
            onTap: () => context.push('/c/profile'),
            child: Row(children: [
              Avatar(initialsOf(u.s('name')), size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(u.s('name', 'Your name').isEmpty ? 'Add your name' : u.s('name'), style: sora(18, color: c.text)),
                  Muted(u.s('phone').replaceFirst('+91', '+91 ')),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: c.muted),
            ]),
          ),
          const Gap(14),
          ListGroup(children: [
            RowTile(icon: Icons.location_on_outlined, title: 'My addresses', subtitle: me.m('address') == null ? null : '${me.m('address')!.s('label')}: ${me.m('address')!.s('text')}', onTap: () => context.push('/addresses')),
            RowTile(icon: Icons.receipt_long_rounded, title: 'Orders, deliveries and refunds', onTap: () => context.push('/c/history')),
            RowTile(icon: Icons.notifications_none_rounded, title: 'Notifications', onTap: () => context.push('/c/notifications')),
          ]),
          const Gap(14),
          ListGroup(children: [
            RowTile(
              icon: Icons.storefront_outlined,
              tone: Tone.gold,
              title: biz == null ? 'List my business' : 'My business listing',
              subtitle: biz == null ? 'Free: let neighbours call you' : '${biz.s('name')} · ${biz.b('listed') ? 'shown' : 'hidden'}',
              onTap: () => context.push('/c/listing'),
            ),
          ]),
          const Gap(14),
          ListGroup(children: [
            RowTile(icon: Icons.help_outline_rounded, title: 'Help', onTap: () => context.push('/c/help')),
            RowTile(icon: Icons.privacy_tip_outlined, title: 'Privacy policy', onTap: () => openUrl(webPage('/privacy'))),
            RowTile(icon: Icons.description_outlined, title: 'Terms of use', onTap: () => openUrl(webPage('/terms'))),
            RowTile(icon: Icons.delete_outline_rounded, tone: Tone.danger, titleColor: c.danger, title: 'Delete my account', onTap: () => context.push('/delete-account')),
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
          const Gap(10),
          const Muted('JalLink test version 0.2', align: TextAlign.center, size: 12),
        ]);
      }),
    ]);
  }
}

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});
  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  late final _name = TextEditingController(text: ref.read(meProvider).m('user')?.s('name') ?? '');
  late final _email = TextEditingController(text: ref.read(meProvider).m('user')?.s('email') ?? '');

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final u = ref.watch(meProvider).m('user') ?? const {};
    return AppPage(
      title: 'My profile',
      bottom: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: () async {
          if (await ref.read(sessionProvider.notifier).act('PUT', '/me/profile', {'name': _name.text.trim(), 'email': _email.text.trim()}) != null && context.mounted) {
            toast(context, 'Saved');
            context.pop();
          }
        },
        child: const Text('Save'),
      ),
      children: [
        const FieldLabel('Full name', required: true),
        TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(context)),
        const FieldLabel('Mobile number'),
        TextField(controller: TextEditingController(text: u.s('phone')), readOnly: true, decoration: fieldDecoration(context, suffix: const Icon(Icons.verified_rounded, color: Color(0xFF16A34A)))),
        const FieldLabel('Email (optional)'),
        TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: fieldDecoration(context, hint: 'For receipts')),
      ],
    );
  }
}

/// My business in the local directory (shown to other JalLink customers).
class BusinessListingScreen extends ConsumerStatefulWidget {
  const BusinessListingScreen({super.key});
  @override
  ConsumerState<BusinessListingScreen> createState() => _BusinessListingScreenState();
}

class _BusinessListingScreenState extends ConsumerState<BusinessListingScreen> {
  late final Json? _b = ref.read(meProvider).m('business');
  late final _name = TextEditingController(text: _b?.s('name') ?? '');
  late final _phone = TextEditingController(text: (_b?.s('phone') ?? ref.read(meProvider).m('user')?.s('phone') ?? '').replaceFirst('+91', ''));
  late final _about = TextEditingController(text: _b?.s('description') ?? '');
  late String? _category = _b?.sOrNull('category');
  late bool _listed = _b?.b('listed') ?? true;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _about.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cats = ref.watch(businessCategoriesProvider).valueOrNull ?? const [];
    return AppPage(
      title: _b == null ? 'List my business' : 'My business listing',
      bottom: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: () async {
          if (_name.text.trim().length < 2 || _category == null) {
            toast(context, 'Add a business name and category');
            return;
          }
          final ok = await ref.read(sessionProvider.notifier).act('PUT', '/me/business', {
            'name': _name.text.trim(), 'category': _category, 'phone': _phone.text.trim().isEmpty ? null : '+91${_phone.text.trim()}',
            'description': _about.text.trim(), 'listed': _listed,
          });
          if (ok != null && context.mounted) {
            ref.invalidate(businessListProvider);
            toast(context, 'Listing saved');
            context.pop();
          }
        },
        child: const Text('Save listing'),
      ),
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _listed,
              onChanged: (v) => setState(() => _listed = v),
              title: Text('Show my business to other JalLink customers', style: TextStyle(color: c.text, fontWeight: FontWeight.w600)),
              subtitle: const Muted('They can see the name, category, phone and description, and call or WhatsApp you.'),
            ),
            const FieldLabel('Business name', required: true),
            TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(context)),
            const FieldLabel('Category', required: true),
            DropdownButtonFormField<String>(
              initialValue: cats.any((x) => x.$1.toLowerCase() == (_category ?? '').toLowerCase()) ? cats.firstWhere((x) => x.$1.toLowerCase() == _category!.toLowerCase()).$1 : null,
              items: [for (final x in cats) DropdownMenuItem(value: x.$1, child: Text(x.$1))],
              onChanged: (v) => setState(() => _category = v),
              decoration: fieldDecoration(context, hint: 'Choose'),
            ),
            const FieldLabel('Contact number'),
            TextField(controller: _phone, keyboardType: TextInputType.phone, maxLength: 10, decoration: fieldDecoration(context, prefix: const Padding(padding: EdgeInsets.all(14), child: Text('+91'))).copyWith(counterText: '')),
            const FieldLabel('About (optional)'),
            TextField(controller: _about, maxLines: 3, maxLength: 300, decoration: fieldDecoration(context, hint: 'What you offer, timings…')),
            const Hint('Do not post anything illegal, misleading or offensive. Listings that people report are hidden until JalLink checks them.'),
            if (_b != null) TextButton(onPressed: () => context.push('/c/biz/detail/mine'), child: const Text('See how it looks')),
          ]);
        }),
      ],
    );
  }
}

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(notificationsProvider);
    return AppPage(title: 'Notifications', children: [
      if (!a.hasValue)
        Padding(padding: const EdgeInsets.only(top: 40), child: a.hasError ? Muted('${a.error}') : const Center(child: CircularProgressIndicator()))
      else if (a.requireValue.isEmpty)
        const Padding(padding: EdgeInsets.only(top: 40), child: Muted('No notifications yet.', align: TextAlign.center))
      else
        ListGroup(children: [
          for (final (t, b, d) in a.requireValue) RowTile(icon: Icons.notifications_rounded, title: t, subtitle: '$b\n$d', chevron: false),
        ]),
    ]);
  }
}

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});
  @override
  Widget build(BuildContext context) => AppPage(title: 'Help', children: [
        for (final (q, a) in const [
          ('How do I pay?', 'You pay for a plan in advance (or monthly with AutoPay). There is no cash collection at the door.'),
          ('What is the jar deposit?', 'A refundable amount for the jar you keep at home. It comes back when the supplier collects the jar.'),
          ('What if I am not home?', 'Turn on "Leave the jar at my door" in My address. The delivery person leaves it and takes a photo.'),
          ('How do refunds work?', 'Cancel any time: unused jars are refunded to your UPI or card; any part paid with credit comes back as credit.'),
          ('Something went wrong with a delivery', 'Use "Problem" on Home within 3 hours of delivery. The supplier must answer within 2 hours.'),
        ])
          AppCard(
            margin: const EdgeInsets.only(bottom: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(q, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              const Gap(4),
              Muted(a),
            ]),
          ),
        OutlinedButton(onPressed: () => context.push('/c/issue'), child: const Text('Report a problem')),
      ]);
}

/// In-app account deletion (Play Store requirement). Same as the web page /delete-account.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});
  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final partner = ref.watch(sessionProvider).isPartner;
    final owner = ref.watch(psProvider).b('isOwner');
    return AppPage(
      title: 'Delete account',
      bottom: Builder(
        builder: (context) => FilledButton(
          style: FilledButton.styleFrom(backgroundColor: context.c.danger, minimumSize: const Size.fromHeight(52)),
          onPressed: () async {
            if (_confirm.text.trim() != 'DELETE') {
              toast(context, 'Type DELETE to confirm');
              return;
            }
            final j = await ref.read(sessionProvider.notifier).act('POST', partner ? '/partner/delete' : '/me/delete', {'confirm': 'DELETE'});
            if (j == null || !context.mounted) return;
            await ref.read(sessionProvider.notifier).forget();
            if (context.mounted) context.go('/login');
            showAppMessage('Your account was deleted.');
          },
          child: const Text('Delete my account'),
        ),
      ),
      children: [
        InfoBox(
          partner && !owner
              ? 'You leave the delivery team and your name and phone are removed.'
              : partner
              ? 'Your delivery business is closed and your details are removed. You can only do this when you have no active customers and no money waiting in your wallet.'
              : 'What happens:\n'
                  '• Any running plan is cancelled and unused jars are refunded.\n'
                  '• AutoPay is stopped.\n'
                  '• JalLink credit is removed.\n'
                  '• Your name, phone, address and business listing are removed. Payment records are kept as the law requires.\n'
                  '• Your supplier will come to collect the jars; the deposit is refunded then.',
          tone: Tone.danger,
          icon: Icons.warning_amber_rounded,
        ),
        const FieldLabel('Type DELETE to confirm'),
        TextField(controller: _confirm, textCapitalization: TextCapitalization.characters, decoration: fieldDecoration(context, hint: 'DELETE')),
      ],
    );
  }
}

