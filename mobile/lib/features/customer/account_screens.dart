import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_state.dart';
import '../../data/remote.dart';
import '../../data/api.dart';
import '../../data/connection.dart';

// =====================================================================
// 30 Account
// =====================================================================

/// Navy header with the logo and bell, light body (Account tab in the reference).
class LogoPage extends StatelessWidget {
  const LogoPage({super.key, required this.children, this.onBell});
  final List<Widget> children;
  final VoidCallback? onBell;
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: JalColors.navy,
        body: Column(children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 10, 10),
              child: Row(children: [const JalLogo(size: 22), const Spacer(), NotifBell(onTap: onBell)]),
            ),
          ),
          Expanded(
            child: Theme(
              data: AppTheme.light,
              child: Builder(
                builder: (context) => Container(
                  decoration: BoxDecoration(color: context.c.bg, borderRadius: const BorderRadius.vertical(top: Radius.circular(18))),
                  clipBehavior: Clip.antiAlias,
                  child: ListView(padding: const EdgeInsets.fromLTRB(14, 16, 14, 24), children: children),
                ),
              ),
            ),
          ),
        ]),
      );
}

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    Widget item(IconData icon, Color color, String title, String sub, VoidCallback onTap, {bool selected = false, Color? titleColor}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Builder(builder: (context) {
            final c = context.c;
            return Material(
              color: selected ? const Color(0xFFEAF2FE) : Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: selected ? c.primary : c.line, width: selected ? 1.6 : 1)),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(children: [
                    IconSquare(icon, color: color, size: 42, circle: icon == Icons.person_rounded),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: titleColor ?? c.text)),
                        Text(sub, style: TextStyle(fontSize: 12.5, color: c.muted)),
                      ]),
                    ),
                    Icon(Icons.chevron_right_rounded, color: c.text),
                  ]),
                ),
              ),
            );
          }),
        );

    return LogoPage(
      onBell: () => context.push('/c/notifications'),
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Account', style: sora(24, color: c.text)),
            Text('Manage your profile, settings and more', style: TextStyle(color: c.muted, fontSize: 13)),
            const Gap(12),
            AppCard(
              onTap: () => context.push('/c/profile'),
              child: Row(children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFF6FDCFF), Color(0xFF27B5EE)])),
                  child: Text(s.name[0], style: sora(22, color: Colors.white)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.name, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: c.text)),
                    Text(s.phone.isEmpty ? '98765 43210' : s.phone.replaceFirst('+91', ''), style: TextStyle(color: c.text, fontSize: 14)),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: c.text),
              ]),
            ),
            const Gap(12),
          ]);
        }),
        item(Icons.person_rounded, const Color(0xFF1F63E6), 'My Profile', 'Personal details • Business details', () => context.push('/c/profile'), selected: true),
        item(Icons.location_on_rounded, const Color(0xFF1F63E6), 'My Address', 'Delivery address and floor', () => context.push('/c/addresses')),
        item(Icons.local_shipping_rounded, const Color(0xFF1F63E6), 'My Delivery Partner', 'Partner details and contact',
            () => context.push(s.partnerId == null ? '/c/partners' : '/c/partner/${s.partnerId}')),
        item(Icons.payment_rounded, const Color(0xFF1F63E6), 'Payment History', 'Payments and receipts', () => context.push('/c/history')),
        item(Icons.notifications_rounded, const Color(0xFF1F63E6), 'Notifications', 'Delivery and plan updates', () => context.push('/c/notifications')),
        item(Icons.headset_mic_rounded, const Color(0xFF1F63E6), 'Help & Support', 'Help, complaints and contact us', () => context.push('/c/help')),
        item(Icons.verified_user_rounded, const Color(0xFF0E9F8E), 'Privacy & Terms', 'Privacy policy and terms', () => context.push('/c/legal')),
        item(Icons.logout_rounded, const Color(0xFFE53935), 'Logout', 'Sign out of your account', () async {
          final ok = await confirmSheet(context,
              title: 'Log out of JalLink?',
              body: 'Your plan and deliveries keep running. Log in again with your number anytime.',
              confirm: 'Log out',
              cancel: 'Stay logged in',
              danger: true);
          if (ok) {
            // Demo: keep this customer's copy with any open partner request (the server's job later).
            ref.read(connectionProvider.notifier).updateSnapshot(ref.read(appProvider));
            ref.read(appProvider.notifier).logout();
            if (context.mounted) context.go('/login');
          }
        }),
        const Gap(8),
        const Muted('JalLink 0.2.0 (2)', align: TextAlign.center),
      ],
    );
  }
}

// =====================================================================
// 31 My profile (Personal / Business)
// =====================================================================
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key, this.business = false});
  final bool business;
  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  late bool _business = widget.business;
  int _gender = 0;
  String _category = 'Grocery & Daily Needs';
  late final _name = TextEditingController(text: ref.read(appProvider).name);
  late final _bizName = TextEditingController(text: ref.read(appProvider).businessName ?? 'Patel Kirana Store');

  @override
  void dispose() {
    _name.dispose();
    _bizName.dispose();
    super.dispose();
  }
  final List<(String, String, String)> _hours = [('Mon–Sat', '9:00 AM', '8:00 PM'), ('Sunday', '9:00 AM', '2:00 PM')];

  static const _categories = ['Grocery & Daily Needs', 'Restaurants & Food', 'Medical & Pharmacy', 'Electricians & Plumbers', 'Salon & Beauty', 'Tuition & Classes', 'Other'];

  Widget _tabs(JalColors c) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line)),
        child: Row(children: [
          for (final (v, label) in const [(false, 'Personal Profile'), (true, 'Business Profile')])
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _business = v),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: _business == v ? c.primary : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                  child: Text(label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: _business == v ? Colors.white : c.text)),
                ),
              ),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    return AppPage(
      title: 'My Profile',
      bottom: Builder(
        builder: (context) => FilledButton(
          style: FilledButton.styleFrom(backgroundColor: context.c.primary, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(52)),
          onPressed: () async {
            final ctrl = ref.read(appProvider.notifier);
            if (_business) {
              if (!await ctrl.saveBusiness(name: _bizName.text.trim(), category: _category) || !context.mounted) return;
              toast(context, 'Business details saved');
              context.push('/c/listing');
            } else {
              if (!await ctrl.saveProfile(name: _name.text.trim()) || !context.mounted) return;
              toast(context, 'Personal details saved');
              context.pop();
            }
          },
          child: Text(_business ? 'Save Business Details' : 'Save Personal Details'),
        ),
      ),
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _tabs(c),
            if (!_business) ..._personal(c, s) else ..._businessFields(c, s),
          ]);
        }),
      ],
    );
  }

  List<Widget> _personal(JalColors c, AppState s) => [
        const FieldLabel('Profile Photo'),
        Row(children: [
          Stack(clipBehavior: Clip.none, children: [
            const PersonAvatar(size: 96, color: Color(0xFF1F63E6)),
            Positioned(
              right: -2,
              bottom: 2,
              child: CircleAvatar(radius: 16, backgroundColor: const Color(0xFF0B2240), child: IconButton(padding: EdgeInsets.zero, iconSize: 16, onPressed: () => toast(context, 'Opens camera or photo picker'), icon: const Icon(Icons.photo_camera_rounded, color: Colors.white))),
            ),
          ]),
          const Spacer(),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            onPressed: () => toast(context, 'Opens camera or photo picker'),
            child: const Text('Change Photo'),
          ),
        ]),
        const FieldLabel('Full Name', required: true),
        TextFormField(controller: _name, decoration: fieldDecoration(context)),
        const FieldLabel('Mobile Number'),
        TextFormField(
          initialValue: s.phone.isEmpty ? '98765 43210' : s.phone.replaceFirst('+91', ''),
          readOnly: true,
          decoration: fieldDecoration(context,
              suffix: const Padding(
                padding: EdgeInsets.only(right: 12),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 18),
                  SizedBox(width: 4),
                  Text('Verified', style: TextStyle(color: Color(0xFF16A34A), fontWeight: FontWeight.w600, fontSize: 13)),
                ]),
              )),
        ),
        const FieldLabel('Email (Optional)'),
        TextFormField(initialValue: 'aaravpatel@email.com', keyboardType: TextInputType.emailAddress, decoration: fieldDecoration(context)),
        const FieldLabel('Date of Birth (Optional)'),
        TextFormField(initialValue: '03 Dec 1993', readOnly: true, decoration: fieldDecoration(context, prefix: const Icon(Icons.calendar_month_outlined))),
        const FieldLabel('Gender (Optional)'),
        Row(children: [
          for (var i = 0; i < 3; i++)
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _gender = i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(children: [
                    RadioDot(selected: _gender == i, color: c.primary, size: 20),
                    const SizedBox(width: 8),
                    Text(const ['Male', 'Female', 'Other'][i], style: TextStyle(color: c.text)),
                  ]),
                ),
              ),
            ),
        ]),
      ];

  List<Widget> _businessFields(JalColors c, AppState s) => [
        const Gap(12),
        AppCard(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: const Color(0xFFFDECEC), borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.storefront_rounded, color: Color(0xFFE11D48)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Show My Business to Other JalLink Customers', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: c.text)),
                const SizedBox(height: 2),
                Muted('Your business will be visible in Marketing & Contact Benefits.', size: 12),
              ]),
            ),
            Switch(value: s.businessListed, onChanged: ref.read(appProvider.notifier).setBusinessListed),
          ]),
        ),
        const FieldLabel('Business Name', required: true),
        TextFormField(controller: _bizName, decoration: fieldDecoration(context, prefix: const Icon(Icons.person_outline_rounded))),
        const FieldLabel('Business Category', required: true),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          radius: 12,
          onTap: () async {
            final v = await showModalBottomSheet<String>(
              context: context,
              showDragHandle: true,
              backgroundColor: Colors.white,
              builder: (ctx) => Theme(
                data: AppTheme.light,
                child: ListView(shrinkWrap: true, children: [
                  for (final k in _categories)
                    ListTile(
                      title: Text(k),
                      trailing: k == _category ? Icon(Icons.check_rounded, color: c.primary) : null,
                      onTap: () => Navigator.pop(ctx, k),
                    ),
                ]),
              ),
            );
            if (v != null) setState(() => _category = v);
          },
          child: Row(children: [
            Icon(Icons.storefront_outlined, color: c.muted),
            const SizedBox(width: 10),
            Expanded(child: Text(_category, style: TextStyle(color: c.text, fontSize: 15))),
            Icon(Icons.keyboard_arrow_down_rounded, color: c.text),
          ]),
        ),
        const FieldLabel('Business Address'),
        TextFormField(
          initialValue: isOnline ? [ref.read(appProvider).address?.line1, ref.read(appProvider).address?.area].whereType<String>().join(',\n') : 'Shop No. 12, Shree Complex,\nWaghawadi Road, Bhavnagar, Gujarat',
          maxLines: 2,
          decoration: fieldDecoration(context, prefix: const Icon(Icons.location_on_outlined)),
        ),
        const FieldLabel('Business Contact Number'),
        TextFormField(initialValue: '98765 43210', keyboardType: TextInputType.phone, decoration: fieldDecoration(context, prefix: const Icon(Icons.call_outlined))),
        const FieldLabel('Business Description (Optional)'),
        TextFormField(initialValue: 'All daily grocery items, home needs and household products available.', maxLines: 2, decoration: fieldDecoration(context)),
        const FieldLabel('Business Hours (Optional)'),
        for (var i = 0; i < _hours.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: AppCard(
              radius: 12,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(children: [
                Expanded(child: Text(_hours[i].$1, style: TextStyle(fontWeight: FontWeight.w600, color: c.text))),
                Muted('${_hours[i].$2} – ${_hours[i].$3}', size: 13.5),
                IconButton(onPressed: () => setState(() => _hours.removeAt(i)), icon: Icon(Icons.close_rounded, size: 18, color: c.muted), tooltip: 'Remove'),
              ]),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _hours.add(('Holiday', '10:00 AM', '1:00 PM'))),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add another time'),
          ),
        ),
        const FieldLabel('Business Photo / Logo (Optional)'),
        Row(children: [
          const Expanded(child: _ShopPhoto(height: 90)),
          const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => toast(context, 'Opens photo picker'),
              child: Container(
                height: 90,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: c.primary.withValues(alpha: 0.5), width: 1.4)),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.add_photo_alternate_outlined, color: c.primary),
                  const Gap(4),
                  Muted('Add Photo', size: 12),
                ]),
              ),
            ),
          ),
        ]),
      ];
}

/// Shop-front placeholder until the customer uploads a real photo.
class _ShopPhoto extends StatelessWidget {
  const _ShopPhoto({this.height = 90});
  final double height;
  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFB45309), Color(0xFF78350F)]),
        ),
        child: Column(children: [
          Container(
            margin: const EdgeInsets.all(6),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            color: const Color(0xFFFDE68A),
            child: const Text('PATEL KIRANA STORE', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Color(0xFFB91C1C))),
          ),
          const Expanded(child: Icon(Icons.storefront_rounded, color: Color(0xFFFDE68A), size: 38)),
        ]),
      );
}

// =====================================================================
// 31b Business listing preview (after saving business details)
// =====================================================================
class BusinessListingScreen extends ConsumerWidget {
  const BusinessListingScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listed = ref.watch(appProvider.select((s) => s.businessListed));
    final bizName = ref.watch(appProvider.select((s) => s.businessName)) ?? 'Patel Kirana Store';
    return AppPage(
      title: 'My Profile',
      children: [
        Builder(builder: (context) {
          final c = context.c;
          Widget check(String t) => Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(t, style: TextStyle(color: c.text, fontSize: 13.5, height: 1.35))),
                ]),
              );
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SizedBox(width: 96, child: _ShopPhoto(height: 76)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(bizName, style: sora(17, color: c.text)),
                      const Gap(4),
                      Pill(listed ? 'Visible to JalLink Customers' : 'Hidden from customers', tone: listed ? Tone.ok : Tone.muted),
                      const Gap(6),
                      const Pill('Grocery & Daily Needs', tone: Tone.primary, icon: Icons.storefront_outlined),
                    ]),
                  ),
                ]),
                const Gap(10),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.location_on_rounded, size: 18, color: c.primary),
                  const SizedBox(width: 6),
                  Expanded(child: Text(isOnline ? [ref.watch(appProvider).address?.line1, ref.watch(appProvider).address?.area].whereType<String>().join(', ') : 'Shop No. 12, Shree Complex, Waghawadi Road, Bhavnagar, Gujarat', style: TextStyle(color: c.text, fontSize: 13))),
                ]),
                const Gap(4),
                Row(children: [
                  Icon(Icons.call_rounded, size: 18, color: c.primary),
                  const SizedBox(width: 6),
                  Text('98765 43210', style: TextStyle(color: c.text, fontSize: 13)),
                ]),
                const Gap(8),
                Text('All daily grocery items, home needs and household products available.', style: TextStyle(color: c.text, fontSize: 13)),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(onPressed: () => context.pop(), icon: const Icon(Icons.edit_rounded, size: 16), label: const Text('Edit')),
                ),
              ]),
            ),
            const Gap(12),
            AppCard(
              color: const Color(0xFFEAF2FE),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.campaign_rounded, color: c.primary),
                  const SizedBox(width: 8),
                  Text('How this helps you?', style: TextStyle(fontWeight: FontWeight.w700, color: c.primary, fontSize: 15)),
                ]),
                check('Your business will be listed in Marketing & Contact Benefits.'),
                check('Other JalLink customers bottle find and contact your business (as per your settings).'),
                check('You can update your business details anytime.'),
              ]),
            ),
            const Gap(12),
            AppCard(
              onTap: () => context.push('/c/biz/detail/mine'),
              child: Row(children: [
                CircleAvatar(backgroundColor: c.primary, child: const Icon(Icons.visibility_rounded, color: Colors.white)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('View My Listing', style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
                    const Muted('See how your business appears to others', size: 12.5),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: c.text),
              ]),
            ),
            const Gap(12),
            AppCard(
              color: const Color(0xFFFFF6DA),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.lock_rounded, color: Color(0xFFD98A06)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Your Privacy, Your Choice', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFFB45309))),
                    const Gap(4),
                    Text('You can hide your business anytime. Only the details you choose will be visible to other JalLink customers.', style: TextStyle(color: c.text, fontSize: 13, height: 1.35)),
                  ]),
                ),
              ]),
            ),
          ]);
        }),
      ],
    );
  }
}

// =====================================================================
// 32 My addresses
// =====================================================================
class AddressesScreen extends ConsumerWidget {
  const AddressesScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final c = context.c;
    final a = s.address;
    return AppPage(
      title: 'My addresses',
      bottom: OutlinedButton.icon(onPressed: () => context.push('/setup'), icon: const Icon(Icons.add_rounded), label: const Text('Add an address')),
      children: [
        if (a != null)
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(a.label, style: TextStyle(fontWeight: FontWeight.w700, color: c.text))),
                const Pill('Default', tone: Tone.primary),
              ]),
              const Gap(6),
              Muted('${a.line1}, ${a.area}'),
              const Gap(4),
              Text('${a.floorText} · ${a.floor >= 2 ? 'Premium' : 'Standard'} rates', style: TextStyle(fontSize: 13, color: c.text)),
              if (a.note != null) ...[const Gap(4), Muted('Note for partner: ${a.note}')],
            ]),
          ),
        if (!isOnline) ...[
        const Gap(10),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Shop', style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
            const Gap(6),
            const Muted('Shop 12, Shree Complex, Waghawadi Road, Bhavnagar 364002'),
            const Gap(4),
            Text('Ground floor · Standard rates', style: TextStyle(fontSize: 13, color: c.text)),
          ]),
        ),
        ],
        const Hint("A plan delivers to one address. You can't delete the address an active plan uses."),
      ],
    );
  }
}

// =====================================================================
// 35 Notifications
// =====================================================================
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});
  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  bool _settings = false;
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final ctrl = ref.read(appProvider.notifier);
    return AppPage(
      title: 'Notifications',
      children: [
        Segmented<bool>(options: const [(false, 'Inbox'), (true, 'Settings')], value: _settings, onChanged: (v) => setState(() => _settings = v)),
        const Gap(14),
        if (!_settings && isOnline)
          Builder(builder: (context) {
            final list = ref.watch(notificationsProvider);
            if (!list.hasValue) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
            if (list.requireValue.isEmpty) return const Muted('No notifications yet.', align: TextAlign.center);
            return ListGroup(children: [
              for (final (t, body, at) in list.requireValue) RowTile(icon: Icons.notifications_none_rounded, tone: Tone.sky, title: t, subtitle: '$body · $at'),
            ]);
          })
        else if (!_settings)
          ListGroup(children: [
            RowTile(icon: Icons.check_rounded, tone: Tone.ok, title: 'Delivered: 1 bottle', subtitle: 'Today 9:12 AM · report a problem until 12:12 PM', onTap: () => context.push('/c/issue')),
            RowTile(icon: Icons.local_shipping_outlined, tone: Tone.sky, title: 'Ramesh is on the way', subtitle: 'Today 9:02 AM', onTap: () => context.push('/c/delivery')),
            RowTile(icon: Icons.link_rounded, tone: Tone.gold, title: 'Kiran Mehta invited you', subtitle: 'Yesterday', onTap: () => context.push('/c/invite/received')),
            RowTile(icon: Icons.card_giftcard_rounded, tone: Tone.gold, title: 'You earned ₹43 credit', subtitle: "Sneha Patel's first delivery", onTap: () => context.push('/c/credit')),
          ])
        else
          ListGroup(children: [
            for (final (k, t, sub) in const [
              ('delivery', 'Delivery updates', 'On the way, delivered, skipped'),
              ('plan', 'Plan and payments', 'Plan ending, renewals, refunds'),
              ('referral', 'Referrals', 'Invites and credit earned'),
              ('offers', 'Offers and news', 'Never more than 2 a week'),
            ])
              RowTile(title: t, subtitle: sub, trailing: Switch(value: s.notif[k] ?? false, onChanged: (_) => ctrl.toggleNotif(k))),
          ]),
      ],
    );
  }
}

// =====================================================================
// 36 Help & support
// =====================================================================
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Help & support',
      children: [
        TextField(decoration: fieldDecoration(context, hint: 'Search help', prefix: const Icon(Icons.search_rounded))),
        const SectionTitle('Quick help'),
        ListGroup(children: [
          RowTile(icon: Icons.report_problem_outlined, tone: Tone.gold, title: 'Delivery problem', onTap: () => context.push('/c/issue')),
          RowTile(icon: Icons.receipt_long_outlined, tone: Tone.sky, title: 'Payment or refund', onTap: () => context.push('/c/history')),
          RowTile(icon: Icons.pause_circle_outline_rounded, title: 'Skip and pause', onTap: () => context.push('/c/skip')),
          RowTile(icon: Icons.card_giftcard_rounded, tone: Tone.ok, title: 'Referral credit', onTap: () => context.push('/c/credit')),
        ]),
        const SectionTitle('Talk to us'),
        ListGroup(children: [
          RowTile(icon: Icons.chat_bubble_outline_rounded, title: 'Chat with support', subtitle: 'Usually replies in 10 minutes', onTap: () => toast(context, 'Opens support chat')),
          RowTile(icon: Icons.call_outlined, title: 'Call support', subtitle: '9 AM – 8 PM, every day', onTap: () => toast(context, 'Calls support')),
          RowTile(icon: Icons.confirmation_number_outlined, tone: Tone.sky, title: 'My tickets', subtitle: '#JL-2041 Leaking bottle · Resolved', onTap: () {}),
        ]),
      ],
    );
  }
}

// =====================================================================
// 37 Privacy & terms (+ account deletion, required by Play)
// =====================================================================
class LegalScreen extends ConsumerWidget {
  const LegalScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    return AppPage(
      title: 'Privacy & terms',
      children: [
        ListGroup(children: [
          for (final t in const ['Terms of service', 'Privacy policy', 'Refund and cancellation policy', 'Referral terms'])
            RowTile(icon: Icons.description_outlined, tone: Tone.muted, title: t, onTap: () => toast(context, 'Opens $t')),
        ]),
        const SectionTitle('Your data'),
        const AppCard(
          child: Column(children: [
            RowTile(icon: Icons.location_on_outlined, tone: Tone.muted, title: 'Location', subtitle: 'Only when you set an address'),
            RowTile(icon: Icons.contacts_outlined, tone: Tone.muted, title: 'Contacts', subtitle: 'Only the one person you pick to invite'),
            RowTile(icon: Icons.photo_camera_outlined, tone: Tone.muted, title: 'Camera and photos', subtitle: 'Only when you add a photo'),
          ]),
        ),
        const Gap(12),
        ListGroup(children: [
          RowTile(icon: Icons.download_outlined, tone: Tone.sky, title: 'Download my data', subtitle: 'Sent to your email within 48 hours', onTap: () => toast(context, 'Request received')),
          RowTile(
            icon: Icons.delete_outline_rounded,
            tone: Tone.danger,
            title: 'Delete my account',
            titleColor: c.danger,
            onTap: () async {
              final ok = await confirmSheet(context,
                  title: 'Delete your account?',
                  body: "We'll cancel your active plan and refund unused jars, remove your profile and business listing, and erase your data within 30 days. Payment invoices are kept as the law requires. Your referral credit will be lost.",
                  confirm: 'Delete account',
                  cancel: 'Keep my account',
                  danger: true);
              if (ok) {
                ref.read(appProvider.notifier).logout();
                if (context.mounted) context.go('/login');
              }
            },
          ),
        ]),
      ],
    );
  }
}
