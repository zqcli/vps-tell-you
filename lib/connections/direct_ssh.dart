import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/app_viewport.dart';
import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import '../security/host_trust.dart';
import '../servers/ledger_controller.dart';
import '../servers/server_record.dart';
import 'connection_pages.dart';
import 'error_details_ui.dart';
import 'ssh_service.dart';
import 'terminal_page.dart';

/// Launches SSH for [server] in one tap whenever a complete SSH configuration
/// (host, port, username, valid saved credential, valid proxy if configured)
/// already exists. Falls back to [SshConnectPage] when setup is incomplete or
/// custom parameters are requested.
Future<void> launchSshForServer(
  BuildContext context, {
  required LedgerController ledger,
  required ServerRecord server,
  SshServiceFactory? serviceFactory,
  bool forceForm = false,
}) async {
  if (kIsWeb || server.archived || server.isDemo) return;
  final security = ledger.security;
  final route = ModalRoute.of(context);
  final reviewed = SavedSshSnapshot.capture(ledger, server.id);
  if (!security.loaded || security.needsReload) {
    final ok = await security.reload();
    if (!context.mounted || route?.isCurrent == false) return;
    if (!ok) {
      showAppToast(context, context.l10n.connectionReadFailed);
      return;
    }
  }
  final snapshot = reviewed ?? SavedSshSnapshot.capture(ledger, server.id);
  if (!forceForm && snapshot != null) {
    final config = snapshot.config;
    final SshTarget target;
    final bool current;
    try {
      target = SshTarget(
        name: server.name,
        host: normalizedHost(config.host),
        port: config.port,
        username: config.username,
        credentialId: snapshot.credential.id,
        serverId: server.id,
        proxyId: config.proxyId,
      );
      current = await snapshot.isCurrent(ledger);
    } catch (_) {
      if (context.mounted && route?.isCurrent != false) {
        showAppToast(context, context.l10n.connectionReadFailed);
      }
      return;
    }
    if (!context.mounted || route?.isCurrent == false) return;
    if (!current) {
      showAppToast(context, context.l10n.securityDataChanged);
      return;
    }
    final failure = await Navigator.push<TerminalFailure>(
      context,
      MaterialPageRoute<TerminalFailure>(
        settings: const RouteSettings(name: sshTerminalRouteName),
        builder: (_) => TerminalPage(
          ledger: ledger,
          target: target,
          fromSavedConfig: true,
          serviceFactory: serviceFactory,
        ),
      ),
    );
    if (!context.mounted || failure == null) return;
    final details = failure.details;
    showAppToast(
      context,
      failure.message,
      actionLabel: details == null ? null : context.l10n.r14ErrorDetails,
      onAction: details == null
          ? null
          : () => showErrorDetails(context, details),
    );
    return;
  }

  await Navigator.push<void>(
    context,
    MaterialPageRoute<void>(
      builder: (_) => SshConnectPage(
        ledger: ledger,
        initialServerId: server.id,
        serviceFactory: serviceFactory,
      ),
    ),
  );
}
