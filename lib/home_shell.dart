import 'package:flutter/material.dart';

import 'core/ui/ui.dart';
import 'finance/finance_page.dart';
import 'l10n/locale_preference.dart';
import 'servers/ledger_controller.dart';
import 'servers/server_list.dart';
import 'settings/settings_page.dart';
import 'tools_page.dart';

/// Root shell with the four balanced tabs:
/// 0: Servers (Asset Ledger)
/// 1: Ledger (Costs, Calendar, Payments, Live Valuation)
/// 2: Ops (Quick Launch SSH/SFTP, Diagnostics, Snippets, Connection Security)
/// 3: Settings (Preferences, Terminal, Reminders, Currencies, Backup)
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});
  final LedgerController controller;
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int tab = 0;
  final _pagesKey = GlobalKey<AppTabPagesState>();
  final _costsKey = GlobalKey<FinancePageState>();

  void _select(int index) {
    if (index == tab) {
      _pagesKey.currentState?.scrollToTop(index);
      return;
    }
    setState(() => tab = index);
  }

  Widget _page(int index) => switch (index) {
    0 => ServerList(
      controller: widget.controller,
      onOpenCosts: () {
        _costsKey.currentState?.showMonthlyOverview();
        if (tab != 1) _select(1);
        _pagesKey.currentState?.scrollToTop(1);
      },
    ),
    1 => FinancePage(key: _costsKey, controller: widget.controller),
    2 => ToolsPage(controller: widget.controller),
    _ => SettingsPage(controller: widget.controller),
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      extendBody: true,
      body: AppTabPages(
        key: _pagesKey,
        selected: tab,
        count: 4,
        cacheKey: widget.controller,
        pageBuilder: _page,
      ),
      bottomNavigationBar: AppTabBar(
        selected: tab,
        onSelect: _select,
        items: [
          AppTabItem(
            icon: Icons.dns_outlined,
            selectedIcon: Icons.dns_rounded,
            label: l10n.servers,
          ),
          AppTabItem(
            icon: Icons.account_balance_wallet_outlined,
            selectedIcon: Icons.account_balance_wallet_rounded,
            label: l10n.v2TabLedger,
          ),
          AppTabItem(
            icon: Icons.terminal_outlined,
            selectedIcon: Icons.terminal_rounded,
            label: l10n.v2TabOps,
          ),
          AppTabItem(
            icon: Icons.tune_outlined,
            selectedIcon: Icons.tune_rounded,
            label: l10n.settings,
          ),
        ],
      ),
    );
  }
}
