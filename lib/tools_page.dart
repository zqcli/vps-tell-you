import 'package:flutter/material.dart';

import 'connections/connection_pages.dart';
import 'connections/snippet_pages.dart';
import 'connections/tcp_test_page.dart';
import 'core/ui/ui.dart';
import 'finance/calculator_page.dart';
import 'l10n/locale_preference.dart';
import 'servers/ledger_controller.dart';

class ToolsPage extends StatelessWidget {
  const ToolsPage({super.key, required this.controller});
  final LedgerController controller;

  void _open(BuildContext context, WidgetBuilder builder) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: builder));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    return AppScaffold(
      title: l10n.tools,
      children: [
        AppSection(
          header: l10n.r21ToolsConnections,
          children: [
            _toolRow(
              context,
              key: const ValueKey('tools-ssh'),
              icon: Icons.terminal,
              color: p.primary,
              title: l10n.sshQuickConnect,
              hint: l10n.r21ToolsSshHint,
              onTap: () =>
                  _open(context, (_) => SshConnectPage(ledger: controller)),
            ),
            _toolRow(
              context,
              key: const ValueKey('tools-tcp'),
              icon: Icons.cable_outlined,
              color: p.primary,
              title: l10n.tcpConnectionTest,
              hint: l10n.uiTabsTcpTile,
              onTap: () =>
                  _open(context, (_) => TcpTestPage(ledger: controller)),
            ),
          ],
        ),
        AppSection(
          header: l10n.r21ToolsProductivity,
          children: [
            _toolRow(
              context,
              key: const ValueKey('tools-snippets'),
              icon: Icons.code,
              color: p.teal,
              title: l10n.commandSnippets,
              subtitle: l10n.r21ToolsSnippetsHint,
              onTap: () => _open(
                context,
                (_) => SnippetListPage(store: controller.store),
              ),
            ),
            _toolRow(
              context,
              key: const ValueKey('tools-calculator'),
              icon: Icons.calculate_outlined,
              color: p.teal,
              title: l10n.remainingValueCalculator,
              hint: l10n.r21ToolsCalculatorHint,
              onTap: () =>
                  _open(context, (_) => CalculatorPage(controller: controller)),
            ),
          ],
        ),
        AppSection(
          header: l10n.r21ToolsDanger,
          footer: l10n.powerControlWarning,
          children: [
            _toolRow(
              context,
              key: const ValueKey('tools-power'),
              icon: Icons.power_settings_new,
              color: p.red,
              title: l10n.powerControl,
              subtitle: l10n.r21ToolsPowerHint,
              destructive: true,
              onTap: () => _open(
                context,
                (_) => SshConnectPage(ledger: controller, powerMode: true),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 16, 32, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.folder_outlined, size: 17, color: p.text2),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  l10n.r21ToolsSftpHint,
                  style: context.footnoteStyle,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  AppRow _toolRow(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required Color color,
    required String title,
    String? hint,
    String? subtitle,
    required VoidCallback onTap,
    bool destructive = false,
  }) {
    final p = context.palette;
    return AppRow.custom(
      key: key,
      leading: SizedBox(width: 30, child: Icon(icon, size: 24, color: color)),
      chevron: true,
      onTap: onTap,
      child: Semantics(
        button: true,
        hint: hint,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 17,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: destructive ? p.red : p.text,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 13, height: 1.4, color: p.text2),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
