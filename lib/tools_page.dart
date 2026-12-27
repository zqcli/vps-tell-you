import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

import 'connections/connection_pages.dart';
import 'connections/direct_ssh.dart';
import 'connections/sftp_connect_page.dart';
import 'connections/snippet_pages.dart';
import 'connections/tcp_test_page.dart';
import 'core/ui/ui.dart';
import 'l10n/locale_preference.dart';
import 'l10n/localized_message.dart';
import 'providers/directory_widgets.dart';
import 'security/host_trust_pages.dart';
import 'security/proxy_pages.dart';
import 'security/security_pages.dart';
import 'security/ssh_configuration_page.dart';
import 'servers/ledger_controller.dart';
import 'servers/server_picker.dart';
import 'servers/server_record.dart';

/// Rebuilt Ops Workbench tab:
/// 1. Quick Launch for favorite / SSH-configured servers (1-tap SSH & SFTP)
/// 2. Tinted Quick Tools Grid (SSH, Standalone SFTP, TCP, Snippets, Power)
/// 3. Connection & Security Hub (Credentials, Proxies, Trusted Hosts)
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
    final security = controller.security;
    if (!security.loaded && !security.busy && !security.needsReload) {
      unawaited(security.initialize());
    }
  }

  @override
  void didUpdateWidget(ToolsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      final security = controller.security;
      if (!security.loaded && !security.busy && !security.needsReload) {
        unawaited(security.initialize());
      }
    }
  }

  void _open(BuildContext context, WidgetBuilder builder) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: builder));

  Future<void> _launchStandaloneSftp(BuildContext context) async {
    final l10n = context.l10n;
    final security = controller.security;
    if (!security.loaded || security.needsReload) {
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
    final candidates = controller.active.where((s) {
      if (s.isDemo) return false;
      final cfg = security.configFor(s.id);
      if (cfg == null || cfg.credentialId == null) return false;
      final hasCred = security.credentials.any((c) => c.id == cfg.credentialId);
      final proxyOk =
          cfg.proxyId == null || security.proxyById(cfg.proxyId) != null;
      return hasCred && proxyOk;
    }).toList();

    if (candidates.isEmpty) {
      showAppToast(context, l10n.v2OpsNoConfiguredHint);
      return;
    }

    final sshHosts = <String, String>{
      for (final s in candidates)
        if (security.configFor(s.id) case final cfg?) s.id: cfg.host,
    };
    final pickedId = await showServerPicker(
      context,
      title: l10n.v2OpsSftpConnect,
      servers: candidates,
      sshHosts: sshHosts,
    );
    if (pickedId == null || !context.mounted) return;
    final cfg = security.configFor(pickedId);
    final cred = security.credentials
        .where((c) => c.id == cfg?.credentialId)
        .firstOrNull;
    if (cfg == null || cred == null) return;
    final proxy = security.proxyById(cfg.proxyId);
    if (cfg.proxyId != null && proxy == null) return;
    await openSftpForServer(
      context,
      ledger: controller,
      snapshot: (config: cfg, credential: cred, proxy: proxy),
    );
  }

  void _openSftpFor(BuildContext context, ServerRecord s) {
    final security = controller.security;
    final cfg = security.configFor(s.id);
    if (cfg == null) {
      _open(context, (_) => SshConfigurationPage(ledger: controller, serverId: s.id));
      return;
    }
    final cred = security.credentials
        .where((c) => c.id == cfg.credentialId)
        .firstOrNull;
    final proxy = security.proxyById(cfg.proxyId);
    if (cred == null || (cfg.proxyId != null && proxy == null)) {
      _open(context, (_) => SshConfigurationPage(ledger: controller, serverId: s.id));
      return;
    }
    openSftpForServer(
      context,
      ledger: controller,
      snapshot: (config: cfg, credential: cred, proxy: proxy),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, controller.security]),
    builder: (context, _) {
      final l10n = context.l10n;
      final p = context.palette;
      final security = controller.security;
      final securityLoading =
          !security.loaded && !security.needsReload && security.busy;
      final securityFailed =
          security.needsReload ||
          (!security.loaded && security.localizedError != null);
      final securityReady = security.loaded && !securityFailed;
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final configured = securityReady
          ? (controller.active
                .where((s) => !s.isDemo && security.configFor(s.id) != null)
                .toList()
              ..sort((a, b) {
                if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
                return a.name.toLowerCase().compareTo(b.name.toLowerCase());
              }))
          : const <ServerRecord>[];
      final credCount = securityReady
          ? l10n.v2OpsCredentialCount(security.credentials.length)
          : '—';
      final proxyCount = securityReady
          ? l10n.v2OpsProxyCount(security.proxies.length)
          : '—';
      final trustCount = securityReady
          ? l10n.v2OpsHostTrustCount(security.hostTrusts.length)
          : '—';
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
        onTap: () => _launchStandaloneSftp(context),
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
          // 1. Quick Launch for SSH-configured servers
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 8),
            child: Text(
              l10n.v2OpsPinnedServers,
              style: context.sectionTitleStyle,
            ),
          ),
          if (securityFailed)
            AppBanner(
              key: const ValueKey('ops-security-error'),
              tone: AppTone.amber,
              icon: Icons.warning_amber_rounded,
              text: security.errorFor(l10n) ?? l10n.securityReadFailed,
              onTap: security.busy ? null : security.reload,
            )
          else if (securityLoading)
            AppCard(
              key: const ValueKey('ops-security-loading'),
              subtle: true,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              child: const Center(child: CupertinoActivityIndicator()),
            )
          else if (configured.isEmpty)
            AppCard(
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
                        Text(
                          l10n.v2OpsNoConfiguredHint,
                          style: context.footnoteStyle,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else
            AppSection(
              topSpacing: 0,
              children: [
                for (final s in configured.take(5))
                  Builder(
                    builder: (context) {
                      final cfg = security.configFor(s.id)!;
                      final provider = controller.providerFor(s);
                      return AppRow.custom(
                        key: ValueKey('ops-launch-${s.id}'),
                        leading: ProviderLogo(
                          ledger: controller,
                          provider: provider,
                          mark: provider == null
                              ? null
                              : serverProviderMark(controller, s),
                          starred: s.favorite,
                          size: 38,
                        ),
                        onTap: () => launchSshForServer(
                          context,
                          ledger: controller,
                          server: s,
                        ),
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
                                      '${cfg.username}@${cfg.host}:${cfg.port}',
                                      style: kMonoTextStyle.copyWith(
                                        fontSize: 12,
                                        color: p.text2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Tooltip(
                                message: 'SFTP',
                                child: Material(
                                  color: p.surfaceSubtle,
                                  borderRadius: BorderRadius.circular(9),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    key: ValueKey('ops-sftp-${s.id}'),
                                    onTap: () => _openSftpFor(context, s),
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Icon(
                                        Icons.folder_open_rounded,
                                        size: 18,
                                        color: p.teal,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Tooltip(
                                message: 'SSH',
                                child: Material(
                                  color: p.primarySoft,
                                  borderRadius: BorderRadius.circular(9),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    key: ValueKey('ops-ssh-${s.id}'),
                                    onTap: () => launchSshForServer(
                                      context,
                                      ledger: controller,
                                      server: s,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Icon(
                                        Icons.terminal_rounded,
                                        size: 18,
                                        color: p.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),

          // 2. Quick Tools 2x2 Grid + Danger Power Tile
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 8),
            child: Text(
              l10n.v2OpsQuickActions,
              style: context.sectionTitleStyle,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (stackGrid) ...[
                  sshTile,
                  const SizedBox(height: 10),
                  sftpTile,
                  const SizedBox(height: 10),
                  tcpTile,
                  const SizedBox(height: 10),
                  snippetsTile,
                ] else ...[
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: sshTile),
                        const SizedBox(width: 10),
                        Expanded(child: sftpTile),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: tcpTile),
                        const SizedBox(width: 10),
                        Expanded(child: snippetsTile),
                      ],
                    ),
                  ),
                ],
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
          ),

          // 3. Connection & Security Hub
          AppSection(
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
                onTap: () =>
                    _open(context, (_) => SecurityPage(ledger: controller)),
              ),
              AppRow(
                key: const ValueKey('ops-proxies'),
                leading: const AppIconSquare(
                  icon: proxyIcon,
                  color: AppTints.teal,
                ),
                title: l10n.r13ProxiesTitle,
                subtitle: stackRows ? proxyCount : null,
                value: stackRows ? null : proxyCount,
                chevron: true,
                onTap: () =>
                    _open(context, (_) => ProxyListPage(ledger: controller)),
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
                onTap: () =>
                    _open(context, (_) => HostTrustPage(ledger: controller)),
              ),
            ],
          ),
        ],
          );
        },
      );
    },
  );
}
