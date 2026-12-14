import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/app_state.dart';
import '../../data/location.dart';
import '../common/map_picker.dart';
import 'today_screens.dart';

const _card = Color(0xFF0C2445);
const _cardLine = Color(0xFF1B3D63);
const _soft = Color(0xFFC9D6E4);

// =====================================================================
// P15 Account
// =====================================================================
class PartnerAccountScreen extends ConsumerWidget {
  const PartnerAccountScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = ref.watch(appProvider.select((s) => s.isOwner));
    final items = [
      (Icons.person_rounded, const Color(0xFF2563EB), 'My Profile', 'View and update your details', '/p/profile'),
      (Icons.two_wheeler_rounded, const Color(0xFFF97316), 'My Vehicle & Documents', 'Manage vehicle and documents', '/p/vehicles'),
      (Icons.location_on_rounded, const Color(0xFF16A34A), 'My Delivery Area', 'View your assigned zone and route', '/p/area'),
      if (owner) (Icons.groups_rounded, const Color(0xFF0EA5E9), 'My Team', 'Assign delivery to team members', '/p/team'),
      (Icons.support_agent_rounded, const Color(0xFF7C3AED), 'My Manager', 'Your assigned JalLink manager', '/p/manager'),
      (Icons.headset_mic_rounded, const Color(0xFF2563EB), 'Help & Support', 'Contact company support', '/p/help'),
      (Icons.notifications_rounded, const Color(0xFFE11D48), 'Notifications & Settings', 'App settings, language and more', '/p/settings'),
      (Icons.description_rounded, const Color(0xFF475569), 'Terms & Conditions', 'Privacy policy and app rules', '/p/terms'),
      (Icons.info_rounded, const Color(0xFF15803D), 'About JalLink', 'App version and information', '/p/about'),
    ];
    return TabPage(children: [
      const PartnerHeader(),
      const Gap(10),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(16), border: Border.all(color: _cardLine)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Account', style: sora(26, color: Colors.white)),
          const Text('Manage your profile, team, support and more.', style: TextStyle(color: _soft, fontSize: 14)),
        ]),
      ),
      const Gap(10),
      LightZone(
        child: Builder(builder: (context) {
          final c = context.c;
          return Container(
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: Column(children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: c.line, indent: 72),
                  RowTile(leading: IconSquare(items[i].$1, color: items[i].$2, size: 46), title: items[i].$3, subtitle: items[i].$4, onTap: () => context.push(items[i].$5)),
                ],
                Divider(height: 1, color: c.line, indent: 72),
                RowTile(
                  leading: const IconSquare(Icons.logout_rounded, color: Color(0xFFE53935), size: 46),
                  title: 'Logout',
                  subtitle: 'Sign out from your account',
                  onTap: () => _logout(context, ref),
                ),
              ]),
            ),
          );
        }),
      ),
    ]);
  }
}

Future<void> _logout(BuildContext context, WidgetRef ref) async {
  final ok = await confirmSheet(context, title: 'Log out?', body: 'You will go off duty. Pending stops stay with your team.', confirm: 'Log out', danger: true);
  if (ok) {
    ref.read(appProvider.notifier).logout();
    if (context.mounted) context.go('/login');
  }
}

/// White "label / value" row with an icon, used on profile and manager pages.
class _Field extends StatelessWidget {
  const _Field(this.icon, this.label, this.value, {this.trailing, this.onTap});
  final IconData icon;
  final String label, value;
  final Widget? trailing;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(children: [
          Icon(icon, color: c.primary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(color: c.muted, fontSize: 12.5)),
              Text(value, style: TextStyle(color: c.text, fontSize: 15, fontWeight: FontWeight.w500)),
            ]),
          ),
          if (trailing != null) trailing! else if (onTap != null) Icon(Icons.chevron_right_rounded, color: c.text),
        ]),
      ),
    );
  }
}

// =====================================================================
// P15a My profile
// =====================================================================
class PartnerProfileDetailScreen extends ConsumerWidget {
  const PartnerProfileDetailScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final owner = s.isOwner;
    final name = isOnline ? s.memberName : (owner ? 'Ramesh Patel' : 'Suresh Patil');
    final phone = isOnline ? '+91 ${s.phone.replaceFirst('+91', '')}' : '+91 98765 43210';
    return AppPage(
      title: 'My Profile',
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppCard(
              color: const Color(0xFFF1F6FD),
              child: Column(children: [
                Row(children: [
                  Stack(clipBehavior: Clip.none, children: [
                    const PersonAvatar(size: 96, color: Color(0xFF1F63E6)),
                    Positioned(right: -2, bottom: 2, child: CircleAvatar(radius: 15, backgroundColor: const Color(0xFF0B2240), child: const Icon(Icons.photo_camera_rounded, size: 15, color: Colors.white))),
                  ]),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name, style: sora(19, color: c.text)),
                      const Gap(4),
                      const Pill('Verified Partner', tone: Tone.ok, icon: Icons.check_circle_rounded),
                      const Gap(8),
                      Text('Partner ID', style: TextStyle(color: c.muted, fontSize: 12.5)),
                      Text(isOnline ? s.memberCode : (owner ? 'JLDP0123' : 'JLDP0456'), style: TextStyle(color: c.text, fontSize: 16, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ]),
                const Gap(10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE3EDFD), foregroundColor: c.primary, minimumSize: const Size.fromHeight(44)),
                  onPressed: () => toast(context, 'Profile changes are checked by your JalLink manager'),
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  label: const Text('Edit Profile'),
                ),
              ]),
            ),
            const Gap(10),
            ListGroup(children: [
              _Field(Icons.call_rounded, 'Mobile Number', phone, onTap: () {}),
              _Field(Icons.badge_rounded, 'Role', owner ? 'Fleet owner' : 'Rider'),
              _Field(Icons.route_rounded, 'Route', isOnline ? s.routeName : (owner ? 'Route 12' : 'Route 7')),
            ]),
            SectionTitle('Personal Information'),
            ListGroup(children: [
              _Field(Icons.person_rounded, 'Full Name', name),
              _Field(Icons.location_on_rounded, 'Delivery areas', isOnline ? (s.areas.isEmpty ? '—' : s.areas.map((a) => a.$2).join(', ')) : 'Bhavnagar, Gujarat'),
            ]),
          ]);
        }),
      ],
    );
  }
}

// =====================================================================
// P16 Vehicle & documents
// =====================================================================
class VehiclesScreen extends StatelessWidget {
  const VehiclesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    const docs = [
      (Icons.badge_rounded, Color(0xFF2563EB), 'Driving License', 'Valid till 12 Jan 2030', true),
      (Icons.description_rounded, Color(0xFF2563EB), 'RC Book', 'Valid till 10 Mar 2029', true),
      (Icons.shield_rounded, Color(0xFFF97316), 'Insurance', 'Valid till 25 Aug 2029', true),
      (Icons.eco_rounded, Color(0xFF16A34A), 'Pollution Certificate', 'Valid till 14 Feb 2029', true),
      (Icons.water_drop_rounded, Color(0xFF0EA5E9), 'BIS Licence (water plant)', 'Valid till 2028', true),
    ];
    return AppPage(
      title: 'My Vehicle & Documents',
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppCard(
              child: Row(children: [
                Container(
                  width: 120,
                  height: 100,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: const Color(0xFFF1F6FD)),
                  child: const Icon(Icons.two_wheeler_rounded, size: 72, color: Color(0xFF1E3A8A)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Vehicle Details', style: TextStyle(fontWeight: FontWeight.w700, color: c.text, fontSize: 15)),
                    const Gap(4),
                    Text('Vehicle Type', style: TextStyle(color: c.muted, fontSize: 12.5)),
                    Text('Two Wheeler', style: TextStyle(color: c.text)),
                    Text('Vehicle Number', style: TextStyle(color: c.muted, fontSize: 12.5)),
                    Text('GJ04 AB 1234', style: TextStyle(color: c.text)),
                    const Gap(6),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(110, 36)),
                      onPressed: () => toast(context, 'Vehicle changes need document re-check'),
                      child: const Text('Edit'),
                    ),
                  ]),
                ),
              ]),
            ),
            const SectionTitle('Documents'),
            ListGroup(children: [
              for (final d in docs)
                RowTile(
                  leading: IconChip(d.$1, tone: Tone.primary, size: 42),
                  title: d.$3,
                  subtitle: d.$4,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Pill('Verified', tone: Tone.ok, icon: Icons.check_circle_rounded),
                    Icon(Icons.chevron_right_rounded, color: c.text),
                  ]),
                  onTap: () => toast(context, 'Opens ${d.$3}'),
                ),
            ]),
            const InfoBox('Please keep your documents valid. Expired documents may lead to account suspension.'),
          ]);
        }),
      ],
    );
  }
}

// =====================================================================
// P17 Delivery area
// =====================================================================
class DeliveryAreaScreen extends ConsumerWidget {
  const DeliveryAreaScreen({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final p = await pickOnMap(context, title: 'Centre of a delivery area', searchFirst: true, radiusKm: 3, confirmLabel: 'Use this as area centre');
    if (p == null || !context.mounted) return;
    final name = TextEditingController(text: p.area.isNotEmpty ? p.area : p.label.split(',').first);
    var radius = 2;
    const options = [1.0, 2.0, 3.0, 5.0, 8.0];
    final ok = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => Theme(
        data: AppTheme.light,
        child: StatefulBuilder(
          builder: (ctx, set) => Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('New delivery area', style: sora(20, color: ctx.c.text)),
              const SizedBox(height: 6),
              Muted(p.full.isNotEmpty ? p.full : p.label, size: 13),
              const SizedBox(height: 12),
              TextField(controller: name, decoration: fieldDecoration(ctx, hint: 'Area name'), textCapitalization: TextCapitalization.words),
              const SizedBox(height: 10),
              ChoiceChips(labels: [for (final r in options) kmText(r)], selected: {radius}, onTap: (i) => set(() => radius = i)),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add area')),
            ]),
          ),
        ),
      ),
    );
    if (ok != true || name.text.trim().length < 2) return;
    final done = await ref.read(appProvider.notifier).addArea(name.text.trim(), p.city, p.lat, p.lng, options[radius]);
    if (done && context.mounted) toast(context, '${name.text.trim()} added. Customers there can now find you.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final c = context.c;
    if (!isOnline) {
      return const AppPage(title: 'My Delivery Area', children: [
        ListGroup(children: [
          _Field(Icons.location_on_rounded, 'Assigned Zone', 'Bhavnagar - West'),
          _Field(Icons.route_rounded, 'Assigned Route', 'Route 12'),
        ]),
      ]);
    }
    return AppPage(
      title: 'My Delivery Area',
      bottom: s.isOwner ? FilledButton.icon(onPressed: () => _add(context, ref), icon: const Icon(Icons.add_location_alt_outlined), label: const Text('Add a delivery area')) : null,
      children: [
        Muted(s.isOwner
            ? 'Customers whose building is inside any of these areas can find you and send a request.'
            : 'Areas your team delivers to. Only the fleet owner can change them.'),
        const Gap(12),
        if (s.areas.isEmpty) const Muted('No delivery areas yet.'),
        ListGroup(children: [
          for (final a in s.areas)
            RowTile(
              icon: Icons.location_on_rounded,
              tone: Tone.ok,
              title: [a.$2, if (a.$3.isNotEmpty && a.$3 != a.$2) a.$3].join(', '),
              subtitle: 'Radius ${kmText(a.$4)}',
              chevron: false,
              trailing: s.isOwner && s.areas.length > 1
                  ? IconButton(
                      icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                      onPressed: () async {
                        final yes = await confirmSheet(context, title: 'Remove ${a.$2}?', body: 'New customers there will no longer see you. Existing customers keep their deliveries.', confirm: 'Remove', danger: true);
                        if (yes) await ref.read(appProvider.notifier).removeArea(a.$1);
                      },
                    )
                  : null,
            ),
        ]),
        const Gap(12),
        ListGroup(children: [
          _Field(Icons.route_rounded, 'Your route', s.routeName),
          _Field(Icons.groups_rounded, "Today's stops", '${s.stops.length} stops'),
        ]),
      ],
    );
  }
}

class ManagerScreen extends StatelessWidget {
  const ManagerScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'My Manager',
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppCard(
              child: Row(children: [
                const PersonAvatar(size: 90, color: Color(0xFF1F63E6)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(isOnline ? 'JalLink Support' : 'Harshit Patel', style: sora(19, color: c.text)),
                    const Gap(4),
                    const Pill('Your Assigned Manager', tone: Tone.ok, icon: Icons.check_circle_rounded),
                    const Gap(8),
                    Text('Manager ID', style: TextStyle(color: c.muted, fontSize: 12.5)),
                    Text(isOnline ? 'Assigned when you go live' : 'MGR001', style: TextStyle(color: c.text, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ]),
            ),
            const Gap(10),
            ListGroup(children: [
              _Field(Icons.call_rounded, 'Mobile Number', isOnline ? 'Not assigned yet' : '+91 98765 11111',
                  trailing: IconButton.filledTonal(onPressed: () => toast(context, isOnline ? 'A manager is assigned when JalLink goes live' : 'Calling Harshit…'), icon: Icon(Icons.call_rounded, color: c.primary))),
              _Field(Icons.mail_rounded, 'Message on WhatsApp', 'Chat with your manager',
                  trailing: IconButton.filledTonal(onPressed: () => toast(context, 'Opening WhatsApp…'), icon: const Icon(Icons.chat_rounded, color: Color(0xFF25D366)))),
            ]),
            const InfoBox('For any delivery, customer, payment or app-related issue, please contact your manager first.'),
          ]);
        }),
      ],
    );
  }
}

// =====================================================================
// P19 Help & support
// =====================================================================
class PartnerHelpScreen extends StatelessWidget {
  const PartnerHelpScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Help & Support',
      children: [
        Builder(builder: (context) {
          final c = context.c;
          Widget row(IconData icon, Color col, String t, String sub, {IconData trailing = Icons.chevron_right_rounded}) => RowTile(
                leading: IconSquare(icon, color: col, size: 44),
                title: t,
                subtitle: sub,
                trailing: Icon(trailing, color: trailing == Icons.call_rounded ? c.primary : c.text),
                onTap: () => toast(context, t),
              );
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Gap(6),
            Icon(Icons.headset_mic_rounded, color: c.primary, size: 54),
            Text('JalLink Support', textAlign: TextAlign.center, style: sora(21, color: c.text)),
            const Muted('We are here to help you.', align: TextAlign.center),
            const Gap(14),
            ListGroup(children: [
              row(Icons.call_rounded, const Color(0xFF16A34A), 'Call Support', '+91 1800 123 4567', trailing: Icons.call_rounded),
              row(Icons.chat_rounded, const Color(0xFF25D366), 'WhatsApp Support', '+91 98765 00000'),
              row(Icons.report_rounded, const Color(0xFFE11D48), 'Raise a Complaint', 'Report your issue to JalLink team'),
              row(Icons.format_list_bulleted_rounded, const Color(0xFF7C3AED), 'My Complaints', 'View status of submitted complaints'),
              row(Icons.help_rounded, const Color(0xFFF59E0B), 'Frequently Asked Questions', 'Get answers to common queries'),
            ]),
          ]);
        }),
      ],
    );
  }
}

// =====================================================================
// P20 Notifications & settings
// =====================================================================
class PartnerSettingsScreen extends ConsumerStatefulWidget {
  const PartnerSettingsScreen({super.key});
  @override
  ConsumerState<PartnerSettingsScreen> createState() => _PartnerSettingsScreenState();
}

class _PartnerSettingsScreenState extends ConsumerState<PartnerSettingsScreen> {
  final _on = {'app': true, 'delivery': true, 'payment': true, 'offers': true};
  String _lang = 'English';
  @override
  Widget build(BuildContext context) {
    Widget sw(String k, IconData icon, Color col, String t, String sub) => RowTile(
          leading: IconSquare(icon, color: col, size: 42),
          title: t,
          subtitle: sub,
          trailing: Switch(value: _on[k]!, onChanged: (v) => setState(() => _on[k] = v)),
        );
    return AppPage(
      title: 'Notifications & Settings',
      children: [
        ListGroup(children: [
          sw('app', Icons.notifications_rounded, const Color(0xFFE11D48), 'App Notifications', 'Receive important updates'),
          sw('delivery', Icons.local_shipping_rounded, const Color(0xFF0EA5E9), 'Delivery Updates', 'Get order and delivery alerts'),
          sw('payment', Icons.payments_rounded, const Color(0xFF16A34A), 'Payment Updates', 'Get wallet and payment alerts'),
          sw('offers', Icons.campaign_rounded, const Color(0xFFDC2626), 'Offers & Announcements', 'Receive offers and company updates'),
          RowTile(
            leading: const IconSquare(Icons.translate_rounded, color: Color(0xFF2563EB), size: 42),
            title: 'Language',
            subtitle: _lang,
            onTap: () async {
              final v = await showModalBottomSheet<String>(
                context: context,
                showDragHandle: true,
                backgroundColor: Colors.white,
                builder: (ctx) => ListView(shrinkWrap: true, children: [
                  for (final l in const ['English', 'ગુજરાતી (Gujarati)', 'हिन्दी (Hindi)']) ListTile(title: Text(l), onTap: () => Navigator.pop(ctx, l)),
                ]),
              );
              if (v != null) setState(() => _lang = v);
            },
          ),
          RowTile(leading: const IconSquare(Icons.contrast_rounded, color: Color(0xFF475569), size: 42), title: 'App Theme', subtitle: 'System Default', onTap: () => toast(context, 'Theme follows your phone for now')),
          RowTile(leading: const IconSquare(Icons.cleaning_services_rounded, color: Color(0xFFDC2626), size: 42), title: 'Clear App Cache', subtitle: 'Free up storage space', onTap: () => toast(context, 'Cache cleared')),
        ]),
      ],
    );
  }
}

// =====================================================================
// P21 Terms & conditions
// =====================================================================
class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    const rows = [
      (Icons.description_rounded, Color(0xFF475569), 'Terms & Conditions', 'Read our terms and conditions'),
      (Icons.lock_rounded, Color(0xFF2563EB), 'Privacy Policy', 'How we use your data'),
      (Icons.menu_book_rounded, Color(0xFF1E40AF), 'Delivery Partner Guidelines', 'Rules and guidelines for partners'),
      (Icons.gavel_rounded, Color(0xFF475569), 'Code of Conduct', 'Partner responsibilities'),
      (Icons.verified_user_rounded, Color(0xFF16A34A), 'Data Security', 'Your data is safe with us'),
    ];
    return AppPage(
      title: 'Terms & Conditions',
      children: [
        ListGroup(children: [
          for (final r in rows) RowTile(leading: IconSquare(r.$1, color: r.$2, size: 44), title: r.$3, subtitle: r.$4, onTap: () => toast(context, 'Opens ${r.$3}')),
        ]),
      ],
    );
  }
}

// =====================================================================
// P22 About JalLink
// =====================================================================
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppPage(
      title: 'About JalLink',
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Gap(8),
            const Center(child: JalLogo(size: 30, color: Color(0xFF0D2E5C))),
            const Gap(18),
            AppCard(
              child: Column(children: [
                const KV('App Version', '0.2.0'),
                const KV('Build Number', '2'),
              ]),
            ),
            const Gap(10),
            ListGroup(children: [
              RowTile(leading: const IconSquare(Icons.info_rounded, color: Color(0xFF2563EB), size: 42), title: 'About JalLink', subtitle: 'Our mission and vision', onTap: () => toast(context, 'About JalLink')),
              RowTile(leading: const IconSquare(Icons.location_on_rounded, color: Color(0xFF2563EB), size: 42), title: 'Contact Information', subtitle: 'Company address and details', onTap: () => toast(context, 'Contact information')),
              RowTile(leading: const IconSquare(Icons.code_rounded, color: Color(0xFF2563EB), size: 42), title: 'Open Source Licenses', subtitle: 'Third party credits', onTap: () => showLicensePage(context: context, applicationName: 'JalLink')),
            ]),
            const Gap(12),
            Material(
              color: const Color(0xFFFDECEC),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0xFFF5B5B5))),
              child: RowTile(
                leading: const IconSquare(Icons.logout_rounded, color: Color(0xFFE53935), size: 42),
                title: 'Logout',
                titleColor: c.danger,
                subtitle: 'Sign out from your account',
                onTap: () => _logout(context, ref),
              ),
            ),
          ]);
        }),
      ],
    );
  }
}


// =====================================================================
// How the two apps connect (one order, both sides)
// =====================================================================
class HowAppsConnectScreen extends StatelessWidget {
  const HowAppsConnectScreen({super.key});
  static const _steps = [
    ('Chooses a partner and buys a plan', 'New customer request appears; the owner accepts and picks a rider'),
    ('Sets delivery days; skips before 8 PM', '8 PM cut-off builds tomorrow\'s round; skips show "Skipped"'),
    ('Gets "Your partner is on the way"', 'Rider starts the route'),
    ('Shows QR or 4-digit code', 'Rider scans it and marks delivered'),
    ('Jars left drops; 3-hour issue window opens', 'Pay goes to Processing for the same 3 hours'),
    ('Reports a problem (optional)', 'Sees the issue; pay on hold until fixed'),
    ('Window closes with no problem', 'Pay moves to Available balance'),
    ('Rates the partner', 'Rating shows on the partner profile'),
    ('Refers friends: 5% credit', 'Refers partners: ₹1,000 bonus (separate)'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget box(String t, Color bg) => Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
          child: Text(t, style: TextStyle(fontSize: 12.5, height: 1.35, color: c.text)),
        );
    return AppPage(
      title: 'How the two apps connect',
      subtitle: 'One order, two sides',
      children: [
        Row(children: [
          Expanded(child: Text('Customer app', style: TextStyle(fontWeight: FontWeight.w700, color: c.sky))),
          const SizedBox(width: 34),
          Expanded(child: Text('Partner app', style: TextStyle(fontWeight: FontWeight.w700, color: c.primary))),
        ]),
        const Gap(8),
        for (var i = 0; i < _steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: box(_steps[i].$1, c.skySoft)),
                SizedBox(
                  width: 34,
                  child: Center(child: CircleAvatar(radius: 12, backgroundColor: c.gold, child: Text('${i + 1}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.bg)))),
                ),
                Expanded(child: box(_steps[i].$2, c.primarySoft)),
              ]),
            ),
          ),
        const Hint('The admin console sits behind both apps: it approves partners, zones and rates, settles money and resolves disputes.'),
      ],
    );
  }
}
