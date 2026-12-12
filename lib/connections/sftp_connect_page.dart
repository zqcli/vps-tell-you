import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../data/ledger_store.dart' show LedgerServers;
import '../l10n/generated/app_localizations.dart';
import '../l10n/locale_preference.dart';
import '../l10n/localized_message.dart';
import '../security/proxy_models.dart';
import '../security/security_models.dart';
import '../servers/ledger_controller.dart';
import 'error_details.dart';
import 'error_details_ui.dart';
import 'sftp_pages.dart';
import 'sftp_session.dart';
import 'sftp_support.dart';
import 'ssh_prompts.dart';
import 'ssh_service.dart';

/// Immutable metadata captured by the detail card, before the user taps.
/// A null proxy is valid only for a configuration that explicitly goes direct.
typedef SftpSnapshot = ({
  SshConfiguration config,
  CredentialMetadata credential,
  ProxyRecord? proxy,
});

/// Opens SFTP for a saved server: connect (same host-key and passphrase
/// prompts as the terminal), then the file browser; shows a toast if the
/// browser was closed by the app (for example, backgrounding).
Future<void> openSftpForServer(
  BuildContext context, {
  required LedgerController ledger,
  required SftpSnapshot snapshot,
  SshServiceFactory? serviceFactory,
  SftpLocalFiles localFiles = const SystemSftpLocalFiles(),
}) async {
  final changed = await Navigator.push<bool>(
    context,
    MaterialPageRoute<bool>(
      builder: (_) => SftpConnectPage(
        ledger: ledger,
        snapshot: snapshot,
        serviceFactory: serviceFactory,
        localFiles: localFiles,
        // The connect page is replaced by the browser, so the browser's
        // closing reason is handed back through this callback.
        onBrowserClosed: (reason) {
          if (reason != null && context.mounted) {
            showAppToast(context, reason);
          }
        },
      ),
    ),
  );
  if (changed == true && context.mounted) {
    showAppToast(context, context.l10n.securityDataChanged);
  }
}

/// Connecting state of a standalone SFTP connection. On success it replaces
/// itself with [SftpBrowserPage], which then owns the connection.
class SftpConnectPage extends StatefulWidget {
  const SftpConnectPage({
    super.key,
    required this.ledger,
    required this.snapshot,
    this.serviceFactory,
    this.localFiles = const SystemSftpLocalFiles(),
    this.onBrowserClosed,
  });
  final LedgerController ledger;
  final SftpSnapshot snapshot;
  final SshServiceFactory? serviceFactory;
  final SftpLocalFiles localFiles;

  /// Called when the browser that replaced this page is closed; the argument
  /// is the reason if the app closed it (for example, backgrounding).
  final void Function(String? reason)? onBrowserClosed;

  @override
  State<SftpConnectPage> createState() => _SftpConnectPageState();
}

class _SftpConnectPageState extends State<SftpConnectPage> {
  SshService? _service;
  SshTarget? _target;
  LocalizedMessage? _error;
  ErrorDetails? _errorDetails;
  bool _handedOver = false, _cancelled = false, _connecting = false;
  bool _promptOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_connect());
    });
  }

  @override
  void dispose() {
    _service?.removeListener(_changed);
    if (!_handedOver) {
      _service?.disconnect();
      _service?.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool get _active => mounted && !_cancelled && !_handedOver;

  bool _matchesSnapshot() {
    final (:config, :credential, :proxy) = widget.snapshot;
    final ledger = widget.ledger;
    final server = ledger.byId(config.serverId);
    final security = ledger.security;
    final current = security.configFor(config.serverId);
    final login = security.credentials
        .where((c) => c.id == config.credentialId)
        .firstOrNull;
    final route = security.proxyById(config.proxyId);
    return server != null &&
        !server.archived &&
        !server.isDemo &&
        !security.needsReload &&
        current != null &&
        mapEquals(current.toMap(), config.toMap()) &&
        login != null &&
        mapEquals(login.toMap(), credential.toMap()) &&
        config.proxyId == proxy?.id &&
        mapEquals(route?.toMap(), proxy?.toMap());
  }

  void _returnForReview() {
    if (!_active) return;
    _cancelled = true;
    _service?.disconnect();
    final route = ModalRoute.of(context)!;
    if (_promptOpen && route.isActive && !route.isCurrent) {
      Navigator.of(context).popUntil((top) => top is! DialogRoute);
    }
    if (route.isCurrent) {
      Navigator.of(context).pop(true);
    } else if (route.isActive) {
      // Never pop another page that may have covered this attempt.
      Navigator.of(context).removeRoute(route, true);
    }
  }

  Future<void> _connect() async {
    if (!_active || _connecting) return;
    _connecting = true;
    if (kIsWeb) {
      return _fail(LocalizedText((l10n) => l10n.sshBrowserUnsupported));
    }
    final security = widget.ledger.security;
    setState(() {
      _error = null;
      _errorDetails = null;
    });
    final config = widget.snapshot.config;
    // Refresh once per attempt, including retries. Never substitute a freshly
    // loaded destination for the one the user reviewed on the detail card.
    final ledger = widget.ledger;
    final route = ModalRoute.of(context);
    final loaded = await security.initialize();
    if (!_active || route?.isCurrent != true) return;
    if (!loaded) {
      return _fail(LocalizedText((l10n) => l10n.connectionReadFailed));
    }
    final bool eligible;
    try {
      eligible = await ledger.store.isConnectableServer(config.serverId);
    } catch (_) {
      return _fail(LocalizedText((l10n) => l10n.connectionReadFailed));
    }
    if (!_active || route?.isCurrent != true) return;
    if (!eligible || !_matchesSnapshot()) return _returnForReview();
    final target = SshTarget(
      name: ledger.byId(config.serverId)!.name,
      host: config.host,
      port: config.port,
      username: config.username,
      credentialId: widget.snapshot.credential.id,
      serverId: config.serverId,
      proxyId: config.proxyId,
    );
    _service?.removeListener(_changed);
    _service?.dispose();
    final service =
        widget.serviceFactory?.call(security) ??
        NativeSshService(security: security);
    _service = service;
    _target = target;
    service.addListener(_changed);
    final prompts = SshPrompts(
      service: service,
      dialogContext: () => context,
      targetLabel: target.label,
      isOpen: () => _active,
    );
    // The host-key / passphrase prompt can outlive an edit or archive. Stop
    // the service immediately if the published metadata becomes stale. No
    // additional storage read, and no listener on the subsequent browser.
    void invalidateIfChanged() {
      if (_active && !_matchesSnapshot()) _returnForReview();
    }

    Future<T> prompt<T>(Future<T> Function() ask) async {
      _promptOpen = true;
      try {
        return await ask();
      } finally {
        _promptOpen = false;
      }
    }

    ledger.addListener(invalidateIfChanged);
    security.addListener(invalidateIfChanged);
    try {
      final session = await service.connectSftp(
        target,
        verifyHost: (request) => prompt(() => prompts.verifyHost(request)),
        requestKeyPassphrase: (name) =>
            prompt(() => prompts.requestKeyPassphrase(name)),
      );
      if (!mounted || _cancelled) {
        await session.close();
        return;
      }
      _handedOver = true;
      service.removeListener(_changed);
      final onClosed = widget.onBrowserClosed;
      unawaited(
        Navigator.of(context)
            .pushReplacement<String, bool>(
              MaterialPageRoute<String>(
                builder: (_) => SftpBrowserPage(
                  session: session,
                  localFiles: widget.localFiles,
                  label: target.label,
                  onClosed: service.dispose,
                ),
              ),
            )
            .then((reason) => onClosed?.call(reason)),
      );
    } on SecurityFailure catch (problem) {
      // The service keeps the original error; cancellations have none.
      if (!_cancelled) _fail(problem, details: service.errorDetails);
    } on SftpException catch (problem) {
      if (!_cancelled) {
        _fail(
          LocalizedText((l10n) => sftpErrorText(l10n, problem)),
          details: ErrorDetails(
            stage: ErrorStage.sftp,
            technical: [problem.toString(), ?problem.technical].join('\n'),
            target: target.label,
          ),
        );
      }
    } catch (problem) {
      if (!_cancelled) {
        _fail(
          LocalizedText((l10n) => l10n.sshConnectionIncomplete),
          details: ErrorDetails.from(
            problem,
            stage: ErrorStage.connect,
            target: target.label,
          ),
        );
      }
    } finally {
      ledger.removeListener(invalidateIfChanged);
      security.removeListener(invalidateIfChanged);
    }
  }

  void _fail(LocalizedMessage message, {ErrorDetails? details}) {
    if (_active) {
      setState(() {
        _connecting = false;
        _error = message;
        _errorDetails = details;
      });
    }
  }

  void _cancel() {
    if (!_active) return;
    _cancelled = true;
    _service?.disconnect();
    Navigator.of(context).pop();
  }

  String _statusText(AppLocalizations l10n) =>
      switch (_service?.status ?? SshStatus.connecting) {
        SshStatus.verifying => l10n.terminalVerifying,
        SshStatus.authenticating => l10n.terminalAuthenticating,
        _ => l10n.r3SftpConnecting,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    final error = _error;
    return PopScope(
      canPop: error != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: AppScaffold(
        title: l10n.r3SftpTitle,
        largeTitle: false,
        leading: error == null
            ? AppNavButton.text(
                l10n.cancel,
                key: const ValueKey('sftp-connect-cancel'),
                onPressed: _cancel,
              )
            : null,
        children: [
          if (error == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 96, 32, 0),
              child: Column(
                children: [
                  const CupertinoActivityIndicator(radius: 14),
                  const SizedBox(height: 18),
                  Text(
                    _statusText(l10n),
                    key: const ValueKey('sftp-connect-status'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: palette.text),
                  ),
                  if (_target != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _target!.label,
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.ltr,
                      style: kMonoTextStyle.copyWith(
                        fontSize: 13,
                        color: palette.text2,
                      ),
                    ),
                  ],
                ],
              ),
            )
          else ...[
            AppEmptyState(
              kind: AppEmptyKind.failed,
              icon: Icons.cloud_off_rounded,
              title: l10n.r3SftpConnectFailed,
              message: error.messageFor(l10n),
              messageAccessory: _errorDetails == null
                  ? null
                  : ErrorDetailsButton(details: _errorDetails!),
              actions: [
                AppButton(
                  key: const ValueKey('sftp-connect-retry'),
                  label: l10n.r3SftpRetry,
                  kind: AppButtonKind.tonal,
                  onPressed: _connect,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
