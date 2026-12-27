import 'package:flutter/material.dart';

import '../connections/connection_pages.dart';
import '../connections/direct_ssh.dart';
import '../connections/sftp_connect_page.dart';
import '../connections/ssh_service.dart' show SshServiceFactory;
import '../connections/tcp_test_page.dart';
import '../core/net_address.dart';
import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import '../providers/directory_widgets.dart';
import '../security/security_status.dart';
import 'ledger_controller.dart';
import 'server_record.dart';

/// Identity & Connection Cockpit shown at the top of [ServerDetail].
class ServerDetailHero extends StatelessWidget {
  const ServerDetailHero({
    super.key,
    required this.controller,
    required this.server,
    required this.onConfigure,
    required this.onPush,
    this.sshServiceFactory,
  });

  final LedgerController controller;
  final ServerRecord server;
  final VoidCallback onConfigure;
  final ValueChanged<Widget> onPush;
  final SshServiceFactory? sshServiceFactory;

  String _hostKey(String host) =>
      NetAddress.tryParse(host.trim())?.host ?? host;

  String _dueText(BuildContext context, int days) => days < 0
      ? context.l10n.serverExpiredDays(-days)
      : days == 0
      ? context.l10n.serverDueToday
      : context.l10n.r23DetailDaysLeft(days);

  @override
  Widget build(BuildContext context) {
    final s = server;
    final l10n = context.l10n;
    final p = context.palette;
    final provider = controller.providerFor(s);
    final security = controller.security;
    final secStatus = security.status;
    final ready = secStatus == SecurityStatus.ready;
    final config = ready ? security.configFor(s.id) : null;
    final blocked = s.archived || s.isDemo;
    final primary = s.primaryAddress;
    final targetHost = config == null ? null : _hostKey(config.host);
    final proxy = ready ? security.proxyById(config?.proxyId) : null;
    final missingProxy = config?.proxyId != null && proxy == null;
    final credential = ready
        ? security.credentials
              .where((item) => item.id == config?.credentialId)
              .firstOrNull
        : null;
    final target = config == null
        ? null
        : formatUserHostPort(config.username, targetHost!, config.port);
    final routeLabel = config?.proxyId == null
        ? l10n.r13ProxyDirect
        : proxy == null
        ? l10n.r13ProxyMissing
        : l10n.r13ProxyVia(proxy.name);
    final subtitle = [
      if (provider != null) provider.name,
      controller.groupName(s.groupId, l10n: l10n),
      if (s.region.isNotEmpty) s.region,
      if (s.purpose.isNotEmpty) s.purpose,
    ].join(' · ');
    final days = controller.dueIn(s);

    return AppHeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (provider != null) ...[
                ProviderLogo(
                  ledger: controller,
                  provider: provider,
                  mark: serverProviderMark(controller, s),
                  size: 44,
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.name,
                            style: TextStyle(
                              fontSize: 22,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              color: p.heroFg,
                            ),
                          ),
                        ),
                        if (days != null)
                          ExpiryPill(
                            _dueText(context, days),
                            tone: expiryTone(days),
                          ),
                      ],
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.35,
                          color: p.heroMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (s.tags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in s.tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: p.heroSurface,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      '#$tag',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: p.heroFg,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (primary.isNotEmpty || target != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (primary.isNotEmpty)
                  AppMonoChip(
                    key: const ValueKey('server-primary-address'),
                    text: primary,
                    onHero: true,
                    icon: Icons.public_rounded,
                  ),
                if (target != null)
                  AppMonoChip(
                    key: const ValueKey('server-ssh-endpoint'),
                    text: '$target · $routeLabel',
                    copyValue: target,
                    onHero: true,
                    icon: Icons.terminal_rounded,
                    onTap: blocked ? null : onConfigure,
                  ),
              ],
            ),
          ],
          if (blocked) ...[
            const SizedBox(height: 10),
            Text(
              s.archived
                  ? l10n.uiDetailArchivedUnavailable
                  : l10n.serverDemoWarning,
              style: TextStyle(fontSize: 12.5, color: p.heroMuted),
            ),
          ] else ...[
            const SizedBox(height: 14),
            if (secStatus == SecurityStatus.loading)
              AppButton(
                key: const ValueKey('server-ssh-settings'),
                label: l10n.securityMetadataLoading,
                icon: Icons.terminal_rounded,
                busy: security.busy,
                expand: true,
                onPressed: null,
              )
            else if (secStatus == SecurityStatus.failed)
              AppButton(
                key: const ValueKey('server-ssh-settings'),
                label: l10n.securityReloadSaved,
                icon: Icons.refresh_rounded,
                expand: true,
                onPressed: security.busy ? null : security.reload,
              )
            else if (config == null)
              AppButton(
                key: const ValueKey('server-ssh-settings'),
                label: l10n.r22DetailSetup,
                icon: Icons.terminal_rounded,
                expand: true,
                onPressed: onConfigure,
              )
            else
              LayoutBuilder(
                builder: (context, box) {
                  final scale = MediaQuery.textScalerOf(context).scale(1);
                  final stackPrimary =
                      scale > 1.35 ||
                      box.maxWidth < 230 * scale ||
                      (credential == null && box.maxWidth < 330 * scale);
                  final sshButton = AppButton(
                    key: const ValueKey('server-quick-ssh'),
                    label: l10n.v2DirectSsh,
                    icon: Icons.terminal_rounded,
                    expand: true,
                    onPressed: () => launchSshForServer(
                      context,
                      ledger: controller,
                      server: s,
                      serviceFactory: sshServiceFactory,
                    ),
                  );
                  final sftpTap = missingProxy
                      ? null
                      : credential == null
                      ? onConfigure
                      : () => openSftpForServer(
                          context,
                          ledger: controller,
                          snapshot: (
                            config: config,
                            credential: credential,
                            proxy: proxy,
                          ),
                          serviceFactory: sshServiceFactory,
                        );
                  final sftpButton = Semantics(
                    button: true,
                    enabled: sftpTap != null,
                    child: Material(
                      color: p.heroSurface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.button),
                        side: BorderSide(color: p.heroHairline),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey('server-sftp'),
                        onTap: sftpTap,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 50),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.folder_open_rounded,
                                  size: 19,
                                  color: p.heroFg,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    credential == null
                                        ? l10n.r22DetailSftpCredential
                                        : l10n.r22DetailSftp,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: p.heroFg,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                  if (stackPrimary) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        sshButton,
                        const SizedBox(height: 8),
                        sftpButton,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(flex: 5, child: sshButton),
                      const SizedBox(width: 8),
                      Expanded(flex: 4, child: sftpButton),
                    ],
                  );
                },
              ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.textScalerOf(context).scale(1);
                final stackMini =
                    scale > 1.35 || box.maxWidth / 3 < 92 * scale;
                final items = [
                  _HeroQuickMiniButton(
                    key: const ValueKey('server-ssh-configure-mini'),
                    icon: Icons.settings_ethernet_rounded,
                    label: l10n.r22DetailConfigure,
                    horizontal: stackMini,
                    onTap: ready ? onConfigure : null,
                  ),
                  _HeroQuickMiniButton(
                    key: const ValueKey('server-quick-tcp'),
                    icon: Icons.cable_outlined,
                    label: 'TCP',
                    horizontal: stackMini,
                    onTap: () => onPush(
                      TcpTestPage(
                        ledger: controller,
                        initialHost: s.primaryAddress,
                        initialPort: config?.port ?? 22,
                      ),
                    ),
                  ),
                  _HeroQuickMiniButton(
                    key: const ValueKey('server-quick-power'),
                    icon: Icons.power_settings_new_rounded,
                    label: l10n.uiDetailQuickPower,
                    danger: true,
                    horizontal: stackMini,
                    onTap: !ready
                        ? null
                        : config == null
                        ? onConfigure
                        : () => onPush(
                            SshConnectPage(
                              ledger: controller,
                              initialServerId: s.id,
                              powerMode: true,
                            ),
                          ),
                  ),
                ];
                if (stackMini) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        items[i],
                      ],
                    ],
                  );
                }
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(child: items[i]),
                      ],
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _HeroQuickMiniButton extends StatelessWidget {
  const _HeroQuickMiniButton({
    super.key,
    required this.icon,
    required this.label,
    required this.horizontal,
    this.danger = false,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final bool horizontal;
  final bool danger;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final disabled = onTap == null;
    final iconColor = disabled
        ? p.heroMuted.withValues(alpha: .5)
        : danger
        ? p.heroDanger
        : p.heroFg;
    final labelColor = disabled
        ? p.heroMuted.withValues(alpha: .5)
        : danger
        ? p.heroDanger
        : p.heroMuted;
    final iconWidget = Icon(icon, size: 18, color: iconColor);
    final textWidget = Text(
      label,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: horizontal ? 13 : 11.5,
        fontWeight: FontWeight.w500,
        color: labelColor,
      ),
    );

    return Semantics(
      button: true,
      enabled: !disabled,
      child: Material(
        color: disabled ? p.heroSurface.withValues(alpha: .45) : p.heroSurface,
        borderRadius: BorderRadius.circular(11),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontal ? 12 : 6,
              vertical: 9,
            ),
            child: horizontal
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      iconWidget,
                      const SizedBox(width: 8),
                      Flexible(child: textWidget),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      iconWidget,
                      const SizedBox(height: 3),
                      textWidget,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
