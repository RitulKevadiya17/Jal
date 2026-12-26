import 'package:flutter/material.dart';

import '../../core/ui.dart';
import '../../data/session.dart';
import 'account.dart';
import 'money.dart';
import 'today.dart';

/// The partner app. Owners: Today, Stage, Wallet, Account. Team members: Today, Account.
class PartnerShell extends StatefulWidget {
  const PartnerShell({super.key, this.member = false});
  final bool member;
  @override
  State<PartnerShell> createState() => _PartnerShellState();
}

class _PartnerShellState extends State<PartnerShell> with WidgetsBindingObserver {
  final _today = GlobalKey<TodayTabState>();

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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      session.refresh();
      _today.currentState?.load();
    }
  }

  @override
  Widget build(BuildContext context) => TabsShell(
        dark: true,
        tabs: widget.member
            ? [
                TabItem(Icons.route_outlined, 'Today', TodayTab(key: _today)),
                const TabItem(Icons.person_outline_rounded, 'Account', PartnerAccountTab()),
              ]
            : [
                TabItem(Icons.route_outlined, 'Today', TodayTab(key: _today)),
                const TabItem(Icons.water_drop_outlined, 'Stage', StageTab()),
                const TabItem(Icons.account_balance_wallet_outlined, 'Wallet', WalletTab()),
                const TabItem(Icons.person_outline_rounded, 'Account', PartnerAccountTab()),
              ],
      );
}
