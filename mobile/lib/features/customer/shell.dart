import 'package:flutter/material.dart';

import '../../core/ui.dart';
import '../../data/session.dart';
import 'account.dart';
import 'business.dart';
import 'invite.dart';
import 'home.dart';
import 'plan_tab.dart';

/// The customer app: Home, Invite, Business (centre), Wallet, Account.
class CustomerShell extends StatefulWidget {
  const CustomerShell({super.key});
  @override
  State<CustomerShell> createState() => _CustomerShellState();
}

class _CustomerShellState extends State<CustomerShell> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Fresh data whenever the app comes back to the front.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) session.refresh();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: session,
        builder: (context, _) => TabsShell(tabs: [
          const TabItem(Icons.home_outlined, 'Home', HomeTab()),
          const TabItem(Icons.card_giftcard_rounded, 'Invite', InviteTab()),
          const TabItem(Icons.storefront_rounded, 'Business', BusinessTab(), center: true),
          const TabItem(Icons.account_balance_wallet_outlined, 'Wallet', PlanTab()),
          const TabItem(Icons.person_outline_rounded, 'Account', AccountTab()),
        ]),
      );
}
