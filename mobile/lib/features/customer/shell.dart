import 'package:flutter/material.dart';

import '../../core/ui.dart';
import '../../data/session.dart';
import 'account.dart';
import 'benefits.dart';
import 'home.dart';
import 'plan_tab.dart';

/// The customer app: Home, Benefits, Plan, Account.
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
          TabItem(Icons.water_drop_outlined, 'Benefits', const BenefitsTab(), badge: session.me?['levelsWaiting'] is int ? session.me!['levelsWaiting'] as int : 0),
          const TabItem(Icons.calendar_month_outlined, 'Plan', PlanTab()),
          const TabItem(Icons.person_outline_rounded, 'Account', AccountTab()),
        ]),
      );
}
