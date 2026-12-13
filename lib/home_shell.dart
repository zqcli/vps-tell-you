import 'package:flutter/material.dart';

import 'core/ui/ui.dart';
import 'finance/finance_page.dart';
import 'l10n/locale_preference.dart';
import 'servers/ledger_controller.dart';
import 'servers/server_list.dart';
import 'settings/settings_page.dart';
import 'tools_page.dart';

/// Root shell with the four tabs and an iOS 26/27 glass tab bar.
///
/// Tabs are created lazily and keep their state (scroll position, search
/// text) while hidden; switching has no slide, only a very short dissolve
/// ([AppTabPages]). Tapping the selected tab scrolls its page to the top.
/// Pushed pages are full-screen routes above the shell.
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
        // The home metric always covers the entire ledger. Ordinary tab
        // switches, in contrast, should keep the last group and position.
        _costsKey.currentState?.showAllGroups();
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
      // Every tab page is an [AppScaffold], which pads its end by the inset
      // this adds, so content can scroll under the translucent tab bar.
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
            icon: Icons.bar_chart_rounded,
            selectedIcon: Icons.bar_chart_rounded,
            label: l10n.costs,
          ),
          AppTabItem(
            icon: Icons.build_outlined,
            selectedIcon: Icons.build_rounded,
            label: l10n.tools,
          ),
          AppTabItem(
            icon: Icons.settings_outlined,
            selectedIcon: Icons.settings_rounded,
            label: l10n.settings,
          ),
        ],
      ),
    );
  }
}
