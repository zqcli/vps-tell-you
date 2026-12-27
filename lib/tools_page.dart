import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

import 'connections/connection_pages.dart';
import 'connections/direct_ssh.dart';
import 'connections/saved_ssh_snapshot.dart';
import 'connections/sftp_connect_page.dart';
import 'connections/snippet_pages.dart';
import 'connections/tcp_test_page.dart';
import 'core/net_address.dart';
import 'core/ui/ui.dart';
import 'l10n/locale_preference.dart';
import 'l10n/localized_message.dart';
import 'providers/directory_widgets.dart';
import 'security/host_trust_pages.dart';
import 'security/proxy_pages.dart';
import 'security/security_pages.dart';
import 'security/security_status.dart';
import 'security/ssh_configuration_page.dart';
import 'servers/ledger_controller.dart';
import 'servers/server_picker.dart';
import 'servers/server_record.dart';

void _open(BuildContext context, WidgetBuilder builder) =>
    Navigator.push<void>(context, MaterialPageRoute(builder: builder));

SftpSnapshot? _sftpSnapshot(LedgerController ledger, String id) {
  final saved = SavedSshSnapshot.capture(ledger, id);
  if (saved == null) return null;
  return (
    config: saved.config,
    credential: saved.credential,
    proxy: saved.proxy,
  );
}

class ToolsPage extends StatefulWidget {
  const ToolsPage({super.key, required this.controller});
  final LedgerController controller;

  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  LedgerController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _initializeSecurity();
  }

  @override
  void didUpdateWidget(ToolsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != controller) _initializeSecurity();
  }

  void _initializeSecurity() {
    final security = controller.security;
    if (!security.busy && security.status == SecurityStatus.loading) {
      unawaited(security.initialize());
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, controller.security]),
    builder: (context, _) {
      final l10n = context.l10n;
      final scale = MediaQuery.textScalerOf(context).scale(1);
      return LayoutBuilder(
        builder: (context, constraints) {
          final stackGrid = scale > 1.35 || constraints.maxWidth < 350;
          final stackRows = scale > 1.35 || constraints.maxWidth < 360;
          return AppScaffold(
            title: l10n.v2TabOps,
            actions: [
              AppHelpButton(
                title: l10n.v2TabOps,
                items: [l10n.powerControlWarning, l10n.serverConnectionSafety],
              ),
            ],
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 10, 22, 8),
                child: Text(
                  l10n.v2OpsPinnedServers,
                  style: context.sectionTitleStyle,
                ),
              ),
              _QuickLaunch(controller),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 8),
                child: Text(
                  l10n.v2OpsQuickActions,
                  style: context.sectionTitleStyle,
                ),
              ),
              _QuickToolsGrid(controller: controller, stacked: stackGrid),
              _securityHub(context, stackRows),
            ],
          );
        },
      );
    },
  );

  AppSection _securityHub(BuildContext context, bool stackRows) {
    final l10n = context.l10n;
    final security = controller.security;
    final securityReady = security.status == SecurityStatus.ready;
    final credCount = securityReady
        ? l10n.v2OpsCredentialCount(security.credentials.length)
        : '—';
    final proxyCount = securityReady
        ? l10n.v2OpsProxyCount(security.proxies.length)
        : '—';
    final trustCount = securityReady
        ? l10n.v2OpsHostTrustCount(security.hostTrusts.length)
        : '—';
    return AppSection(
      header: l10n.v2OpsSecurityHub,
      children: [
        AppRow(
          key: const ValueKey('ops-credentials'),
          leading: const AppIconSquare(
            icon: Icons.key_outlined,
            color: AppTints.indigo,
          ),
          title: l10n.r21SettingsSecurity,
          subtitle: stackRows ? credCount : null,
          value: stackRows ? null : credCount,
          chevron: true,
          onTap: () => _open(context, (_) => SecurityPage(ledger: controller)),
        ),
        AppRow(
          key: const ValueKey('ops-proxies'),
          leading: const AppIconSquare(icon: proxyIcon, color: AppTints.teal),
          title: l10n.r13ProxiesTitle,
          subtitle: stackRows ? proxyCount : null,
          value: stackRows ? null : proxyCount,
          chevron: true,
          onTap: () => _open(context, (_) => ProxyListPage(ledger: controller)),
        ),
        AppRow(
          key: const ValueKey('ops-host-trust'),
          leading: const AppIconSquare(
            icon: Icons.verified_user_outlined,
            color: AppTints.green,
          ),
          title: l10n.securityTrustedHosts,
          subtitle: stackRows ? trustCount : null,
          value: stackRows ? null : trustCount,
          chevron: true,
          onTap: () => _open(context, (_) => HostTrustPage(ledger: controller)),
        ),
      ],
    );
  }
}

class _QuickLaunch extends StatelessWidget {
  const _QuickLaunch(this.controller);
  final LedgerController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final security = controller.security;
    switch (security.status) {
      case SecurityStatus.failed:
        return AppBanner(
          key: const ValueKey('ops-security-error'),
          tone: AppTone.amber,
          icon: Icons.warning_amber_rounded,
          text: security.errorFor(l10n) ?? l10n.securityReadFailed,
          onTap: security.busy ? null : security.reload,
        );
      case SecurityStatus.loading:
        return AppCard(
          key: const ValueKey('ops-security-loading'),
          subtle: true,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          child: const Center(child: CupertinoActivityIndicator()),
        );
      case SecurityStatus.ready:
        final configured =
            controller.active
                .where((s) => !s.isDemo && security.configFor(s.id) != null)
                .toList()
              ..sort((a, b) {
                if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
                return a.name.toLowerCase().compareTo(b.name.toLowerCase());
              });
        if (configured.isEmpty) return _empty(context);
        return AppSection(
          topSpacing: 0,
          children: [
            for (final s in configured.take(5)) _serverRow(context, s),
          ],
        );
    }
  }

  Widget _empty(BuildContext context) {
    final l10n = context.l10n;
    return AppCard(
      subtle: true,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          const AppIconSquare(
            icon: Icons.rocket_launch_outlined,
            color: AppTints.neutral,
            size: 36,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.v2OpsNoConfiguredServers,
                  style: context.cardTitleStyle.copyWith(fontSize: 14.5),
                ),
                const SizedBox(height: 2),
                Text(l10n.v2OpsNoConfiguredHint, style: context.footnoteStyle),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _serverRow(BuildContext context, ServerRecord s) {
    final p = context.palette;
    final cfg = controller.security.configFor(s.id)!;
    final snapshot = _sftpSnapshot(controller, s.id);
    void ssh() => launchSshForServer(context, ledger: controller, server: s);
    void sftp() {
      if (snapshot == null) {
        _open(
          context,
          (_) => SshConfigurationPage(ledger: controller, serverId: s.id),
        );
        return;
      }
      openSftpForServer(context, ledger: controller, snapshot: snapshot);
    }

    final provider = controller.providerFor(s);
    return AppRow.custom(
      key: ValueKey('ops-launch-${s.id}'),
      leading: ProviderLogo(
        ledger: controller,
        provider: provider,
        mark: provider == null ? null : serverProviderMark(controller, s),
        starred: s.favorite,
        size: 38,
      ),
      onTap: ssh,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    s.name,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: p.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    formatUserHostPort(cfg.username, cfg.host, cfg.port),
                    style: kMonoTextStyle.copyWith(
                      fontSize: 12,
                      color: p.text2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _launchButton(
              s.id,
              label: 'SFTP',
              icon: Icons.folder_open_rounded,
              background: p.surfaceSubtle,
              foreground: p.teal,
              onTap: sftp,
            ),
            const SizedBox(width: 6),
            _launchButton(
              s.id,
              label: 'SSH',
              icon: Icons.terminal_rounded,
              background: p.primarySoft,
              foreground: p.primary,
              onTap: ssh,
            ),
          ],
        ),
      ),
    );
  }

  Widget _launchButton(
    String id, {
    required String label,
    required IconData icon,
    required Color background,
    required Color foreground,
    required VoidCallback onTap,
  }) => Tooltip(
    message: label,
    child: Material(
      color: background,
      borderRadius: BorderRadius.circular(9),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('ops-${label.toLowerCase()}-$id'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, size: 18, color: foreground),
        ),
      ),
    ),
  );
}

class _QuickToolsGrid extends StatelessWidget {
  const _QuickToolsGrid({required this.controller, required this.stacked});
  final LedgerController controller;
  final bool stacked;

  Future<void> _launchStandaloneSftp(BuildContext context) async {
    final l10n = context.l10n;
    final security = controller.security;
    if (security.status != SecurityStatus.ready) {
      final ok = await security.reload();
      if (!context.mounted) return;
      if (!ok) {
        showAppToast(
          context,
          security.localizedError ??
              LocalizedText((l10n) => l10n.securityReadFailed),
        );
        return;
      }
    }
    // Keep the reviewed endpoint even if a refresh finishes while the picker
    // is open. SftpConnectPage checks this snapshot before connecting.
    final snapshots = <String, SftpSnapshot>{};
    final candidates = <ServerRecord>[];
    for (final server in controller.active) {
      if (server.isDemo) continue;
      final snapshot = _sftpSnapshot(controller, server.id);
      if (snapshot == null) continue;
      candidates.add(server);
      snapshots[server.id] = snapshot;
    }
    if (candidates.isEmpty) {
      showAppToast(context, l10n.v2OpsNoConfiguredHint);
      return;
    }

    final pickedId = await showServerPicker(
      context,
      title: l10n.v2OpsSftpConnect,
      servers: candidates,
      sshHosts: {
        for (final entry in snapshots.entries)
          entry.key: entry.value.config.host,
      },
    );
    if (pickedId == null || !context.mounted) return;
    final snapshot = snapshots[pickedId];
    if (snapshot == null) return;
    await openSftpForServer(context, ledger: controller, snapshot: snapshot);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sshTile = AppActionTile(
      key: const ValueKey('tools-ssh'),
      icon: Icons.terminal_rounded,
      tint: AppTints.accent,
      title: l10n.sshQuickConnect,
      subtitle: l10n.r21ToolsSshHint,
      onTap: () => _open(context, (_) => SshConnectPage(ledger: controller)),
    );
    final sftpTile = AppActionTile(
      key: const ValueKey('tools-sftp'),
      icon: Icons.folder_open_rounded,
      tint: AppTints.teal,
      title: l10n.v2OpsSftpConnect,
      subtitle: l10n.v2OpsSftpHint,
      onTap: controller.security.status == SecurityStatus.loading
          ? null
          : () => _launchStandaloneSftp(context),
    );
    final tcpTile = AppActionTile(
      key: const ValueKey('tools-tcp'),
      icon: Icons.cable_outlined,
      tint: AppTints.green,
      title: l10n.tcpConnectionTest,
      subtitle: l10n.uiTabsTcpTile,
      onTap: () => _open(context, (_) => TcpTestPage(ledger: controller)),
    );
    final snippetsTile = AppActionTile(
      key: const ValueKey('tools-snippets'),
      icon: Icons.code_rounded,
      tint: AppTints.indigo,
      title: l10n.commandSnippets,
      subtitle: l10n.r21ToolsSnippetsHint,
      onTap: () =>
          _open(context, (_) => SnippetListPage(store: controller.store)),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _pair(sshTile, sftpTile),
          const SizedBox(height: 10),
          _pair(tcpTile, snippetsTile),
          const SizedBox(height: 10),
          AppActionTile(
            key: const ValueKey('tools-power'),
            icon: Icons.power_settings_new_rounded,
            title: l10n.powerControl,
            subtitle: l10n.r21ToolsPowerHint,
            destructive: true,
            compact: true,
            onTap: () => _open(
              context,
              (_) => SshConnectPage(ledger: controller, powerMode: true),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pair(Widget first, Widget second) {
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [first, const SizedBox(height: 10), second],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: first),
          const SizedBox(width: 10),
          Expanded(child: second),
        ],
      ),
    );
  }
}
