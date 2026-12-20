import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../features/address/address_flow.dart';
import '../features/auth/auth_screens.dart';
import '../features/auth/splash_screen.dart';
import '../features/customer/business_screens.dart';
import '../features/customer/c_account.dart';
import '../features/customer/c_buy.dart';
import '../features/customer/c_home.dart';
import '../features/customer/c_plan.dart';
import '../features/customer/c_refer.dart';
import '../features/partner/p_account.dart';
import '../features/partner/p_manage.dart';
import '../features/partner/p_setup.dart';
import '../features/partner/p_today.dart';
import '../features/partner/zone_editor.dart';
import 'theme.dart';

/// Every screen and how to reach it. Paths are used with context.push / context.go.
final routerProvider = Provider<GoRouter>((ref) {
  GoRoute r(String path, Widget Function(GoRouterState s) b) => GoRoute(path: path, builder: (_, s) => b(s));

  return GoRouter(
    initialLocation: '/splash',
    routes: [
      // ---------------- sign in ----------------
      GoRoute(
        path: '/splash',
        pageBuilder: (_, __) => const NoTransitionPage(child: SplashScreen()),
      ),
      GoRoute(
        path: '/login',
        // Fade in from the intro instead of sliding.
        pageBuilder: (_, __) => CustomTransitionPage(
          child: const LoginScreen(),
          transitionDuration: const Duration(milliseconds: 450),
          transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: CurvedAnimation(parent: a, curve: Curves.easeOut), child: child),
        ),
      ),
      r('/otp', (_) => const OtpScreen()),
      r('/address', (s) => AddressMapScreen(first: s.uri.queryParameters['first'] == '1')),
      r('/address/edit', (s) => AddressMapScreen(editing: s.extra is Map ? (s.extra! as Map).cast<String, dynamic>() : null)),
      r('/address/search', (s) => PlaceSearchScreen(near: s.extra is LatLng ? s.extra! as LatLng : null)),
      r('/address/details', (s) => AddressDetailsScreen(draft: s.extra is AddressDraft ? s.extra! as AddressDraft : const AddressDraft(point: LatLng(22.5, 79)))),
      r('/addresses', (_) => const AddressesScreen()),
      r('/delete-account', (_) => const DeleteAccountScreen()),
      r('/p/setup', (_) => const PartnerSetupScreen()),

      // ---------------- customer tabs ----------------
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => CustomerShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [r('/c/home', (_) => const CustomerHome())]),
          StatefulShellBranch(routes: [r('/c/plan', (_) => const MyPlanTab())]),
          StatefulShellBranch(routes: [r('/c/refer', (_) => const ReferTab())]),
          StatefulShellBranch(routes: [r('/c/business', (_) => const BusinessDirectoryScreen())]),
          StatefulShellBranch(routes: [r('/c/account', (_) => const AccountTab())]),
        ],
      ),

      // ---------------- customer detail screens ----------------
      r('/c/suppliers', (_) => const SuppliersScreen()),
      r('/c/supplier/:id', (s) => SupplierScreen(id: s.pathParameters['id']!)),
      r('/c/autopay', (_) => const AutoPayScreen()),
      r('/c/skip', (_) => const SkipPauseScreen()),
      r('/c/cancel', (_) => const CancelPlanScreen()),
      r('/c/issue', (_) => const IssueScreen()),
      r('/c/history', (_) => const HistoryScreen()),
      r('/c/profile', (_) => const ProfileScreen()),
      r('/c/listing', (_) => const BusinessListingScreen()),
      r('/c/notifications', (_) => const NotificationsScreen()),
      r('/c/help', (_) => const HelpScreen()),
      r('/c/biz/list/:cat', (s) => BusinessListScreen(category: s.pathParameters['cat']!)),
      r('/c/biz/detail/:id', (s) => BusinessDetailScreen(id: s.pathParameters['id']!)),

      // ---------------- supplier tabs ----------------
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => PartnerShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [r('/p/today', (_) => const PartnerToday())]),
          StatefulShellBranch(routes: [r('/p/customers', (_) => const CustomersTab())]),
          StatefulShellBranch(routes: [r('/p/wallet', (_) => const WalletTab())]),
          StatefulShellBranch(routes: [r('/p/account', (_) => const PartnerAccountTab())]),
        ],
      ),

      // ---------------- supplier detail screens ----------------
      r('/p/stop/:id', (s) => StopScreen(id: s.pathParameters['id']!)),
      r('/p/zones', (_) => const ZonesScreen()),
      r('/p/zone', (s) => s.extra is ZoneEditorScreen ? s.extra! as ZoneEditorScreen : const ZoneEditorScreen()),
      r('/p/offers', (_) => const OffersScreen()),
      r('/p/settings', (_) => const BusinessSettingsScreen()),
      r('/p/team', (_) => const TeamScreen()),
    ],
  );
});

class _Dest {
  const _Dest(this.icon, this.selected, this.label, {this.accent});
  final IconData icon, selected;
  final String label;
  final Color? accent;
}

/// Navy bottom bar with a highlighted pill on the active tab (as in the reference).
class _Shell extends StatelessWidget {
  const _Shell({required this.shell, required this.items});
  final StatefulNavigationShell shell;
  final List<_Dest> items;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: JalColors.navy,
      body: shell,
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: JalColors.navBar,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          border: Border(top: BorderSide(color: Color(0xFF1A3D60))),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 6),
            child: Row(children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: _NavItem(
                    d: items[i],
                    selected: shell.currentIndex == i,
                    onTap: () => shell.goBranch(i, initialLocation: i == shell.currentIndex),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.d, required this.selected, required this.onTap});
  final _Dest d;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final accent = d.accent ?? JalColors.cyan;
    final col = selected ? accent : Colors.white;
    return Semantics(
      selected: selected,
      button: true,
      label: d.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF123A5C) : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(selected ? d.selected : d.icon, color: col, size: 25),
            const SizedBox(height: 3),
            Text(d.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: col)),
          ]),
        ),
      ),
    );
  }
}

class CustomerShell extends StatelessWidget {
  const CustomerShell({super.key, required this.shell});
  final StatefulNavigationShell shell;
  @override
  Widget build(BuildContext context) => _Shell(shell: shell, items: const [
        _Dest(Icons.home_outlined, Icons.home_rounded, 'Home'),
        _Dest(Icons.event_note_outlined, Icons.event_note_rounded, 'My Plan'),
        _Dest(Icons.card_giftcard_outlined, Icons.card_giftcard_rounded, 'Refer'),
        _Dest(Icons.storefront_outlined, Icons.storefront_rounded, 'Business', accent: Color(0xFFF5A524)),
        _Dest(Icons.person_outline_rounded, Icons.person_rounded, 'Account'),
      ]);
}

class PartnerShell extends StatelessWidget {
  const PartnerShell({super.key, required this.shell});
  final StatefulNavigationShell shell;
  @override
  Widget build(BuildContext context) => _Shell(shell: shell, items: const [
        _Dest(Icons.local_shipping_outlined, Icons.local_shipping_rounded, 'Today'),
        _Dest(Icons.groups_outlined, Icons.groups_rounded, 'Customers'),
        _Dest(Icons.account_balance_wallet_outlined, Icons.account_balance_wallet_rounded, 'Wallet'),
        _Dest(Icons.person_outline_rounded, Icons.person_rounded, 'Account'),
      ]);
}
