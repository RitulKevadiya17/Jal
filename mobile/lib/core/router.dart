import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/auth_screens.dart';
import '../features/auth/splash_screen.dart';
import '../features/customer/account_screens.dart';
import '../features/customer/benefits_screens.dart';
import '../features/customer/business_screens.dart';
import '../features/customer/buy_screens.dart';
import '../features/customer/delivery_screens.dart';
import '../features/customer/home_screen.dart';
import '../features/customer/plan_screens.dart';
import '../features/partner/money_screens.dart';
import '../features/partner/partner_account_screens.dart';
import '../features/partner/partner_setup_screen.dart';
import '../features/partner/team_screens.dart';
import '../features/partner/today_screens.dart';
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
      r('/setup', (_) => const AddressSetupScreen()),
      r('/p/setup', (_) => const PartnerSetupScreen()),

      // ---------------- customer tabs ----------------
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => CustomerShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [r('/c/home', (_) => const CustomerHomeScreen())]),
          StatefulShellBranch(routes: [r('/c/benefits', (_) => const BenefitsScreen())]),
          StatefulShellBranch(routes: [r('/c/plan', (_) => const MyPlanScreen())]),
          StatefulShellBranch(routes: [r('/c/business', (_) => const BusinessDirectoryScreen())]),
          StatefulShellBranch(routes: [r('/c/account', (_) => const AccountScreen())]),
        ],
      ),

      // ---------------- customer detail screens ----------------
      r('/c/partners', (_) => const PartnersScreen()),
      r('/c/partner/:id', (s) => PartnerProfileScreen(id: s.pathParameters['id']!)),
      r('/c/plans', (_) => const PlansScreen()),
      r('/c/checkout', (_) => const CheckoutScreen()),
      r('/c/pay', (_) => const PaymentScreen()),
      r('/c/pay/result', (s) => PaymentResultScreen(success: s.uri.queryParameters['ok'] == '1')),
      r('/c/bulk', (_) => const BulkOrderScreen()),
      r('/c/schedule', (_) => const ScheduleScreen()),
      r('/c/skip', (_) => const SkipPauseScreen()),
      r('/c/delivery', (_) => const DeliveryDetailsScreen()),
      r('/c/issue', (_) => const ReportIssueScreen()),
      // referral levels
      r('/c/invite', (_) => const GiveLevelScreen()),
      r('/c/levels/recipient', (_) => const SelectRecipientScreen()),
      r('/c/levels/send', (s) => SendLevelScreen(name: s.uri.queryParameters['to'] ?? 'Pooja Desai')),
      r('/c/invite/received', (_) => const LevelRequestScreen()),
      r('/c/levels/saved', (_) => const LevelSavedScreen()),
      r('/c/slots', (s) => MyLevelsScreen(received: s.uri.queryParameters['tab'] == 'received')),
      r('/c/credit', (_) => const CreditHistoryScreen()),
      // plan
      r('/c/plan/change', (_) => const ChangePlanScreen()),
      r('/c/plan/cancel', (_) => const CancelPlanScreen()),
      r('/c/history', (_) => const HistoryScreen()),
      // account
      r('/c/profile', (s) => ProfileScreen(business: s.uri.queryParameters['tab'] == 'business')),
      r('/c/listing', (_) => const BusinessListingScreen()),
      r('/c/addresses', (_) => const AddressesScreen()),
      r('/c/notifications', (_) => const NotificationsScreen()),
      r('/c/help', (_) => const HelpScreen()),
      r('/c/legal', (_) => const LegalScreen()),
      r('/c/biz/list/:cat', (s) => BusinessListScreen(category: s.pathParameters['cat']!)),
      r('/c/biz/detail/:id', (s) => BusinessDetailScreen(id: s.pathParameters['id']!)),

      // ---------------- partner tabs ----------------
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => PartnerShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [r('/p/today', (_) => const PartnerTodayScreen())]),
          StatefulShellBranch(routes: [r('/p/benefits', (_) => const PartnerBenefitsScreen())]),
          StatefulShellBranch(routes: [r('/p/wallet', (_) => const WalletScreen())]),
          StatefulShellBranch(routes: [r('/p/account', (_) => const PartnerAccountScreen())]),
        ],
      ),

      // ---------------- partner detail screens ----------------
      r('/p/stop/:no', (s) => StopDetailScreen(no: int.parse(s.pathParameters['no']!))),
      r('/p/confirm/:no', (s) => ConfirmDeliveryScreen(no: int.parse(s.pathParameters['no']!), away: s.uri.queryParameters['away'] == '1')),
      r('/p/issue', (_) => const PartnerIssueScreen()),
      r('/p/team', (_) => const MyTeamScreen()),
      r('/p/move', (_) => const MyTeamScreen(initialTab: 1)),
      r('/p/refer', (_) => const ReferPartnerScreen()),
      r('/p/referrals', (_) => const PartnerReferralHistoryScreen()),
      r('/p/earnings', (_) => const DailyEarningsScreen()),
      r('/p/withdraw', (_) => const WithdrawScreen()),
      r('/p/withdraw/confirm', (s) => WithdrawConfirmScreen(amount: int.tryParse(s.uri.queryParameters['amount'] ?? '') ?? 0)),
      r('/p/transactions', (_) => const TransactionsScreen()),
      r('/p/bonus', (_) => const JoiningBonusScreen()),
      r('/p/withdrawals', (_) => const WithdrawalHistoryScreen()),
      r('/p/profile', (_) => const PartnerProfileDetailScreen()),
      r('/p/vehicles', (_) => const VehiclesScreen()),
      r('/p/area', (_) => const DeliveryAreaScreen()),
      r('/p/manager', (_) => const ManagerScreen()),
      r('/p/help', (_) => const PartnerHelpScreen()),
      r('/p/settings', (_) => const PartnerSettingsScreen()),
      r('/p/terms', (_) => const TermsScreen()),
      r('/p/about', (_) => const AboutScreen()),
      r('/p/connect', (_) => const HowAppsConnectScreen()),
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
        _Dest(Icons.card_giftcard_outlined, Icons.card_giftcard_rounded, 'My Benefits'),
        _Dest(Icons.event_note_outlined, Icons.event_note_rounded, 'My Plan'),
        _Dest(Icons.storefront_outlined, Icons.storefront_rounded, 'Business', accent: Color(0xFFF5A524)),
        _Dest(Icons.person_outline_rounded, Icons.person_rounded, 'Account'),
      ]);
}

class PartnerShell extends StatelessWidget {
  const PartnerShell({super.key, required this.shell});
  final StatefulNavigationShell shell;
  @override
  Widget build(BuildContext context) => _Shell(shell: shell, items: const [
        _Dest(Icons.local_shipping_outlined, Icons.local_shipping_rounded, 'Home'),
        _Dest(Icons.card_giftcard_outlined, Icons.card_giftcard_rounded, 'My Benefits'),
        _Dest(Icons.account_balance_wallet_outlined, Icons.account_balance_wallet_rounded, 'My Wallet'),
        _Dest(Icons.person_outline_rounded, Icons.person_rounded, 'Account'),
      ]);
}
