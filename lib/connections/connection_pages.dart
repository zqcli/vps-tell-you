import '../l10n/localized_message.dart';
import '../l10n/locale_preference.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

import '../core/app_viewport.dart';
import '../core/ui/ui.dart';
import '../security/credential_form.dart';
import '../security/host_trust.dart';
import '../security/proxy_pages.dart';
import '../security/security_models.dart';
import '../security/security_pages.dart';
import '../security/security_widgets.dart' show credentialIcon, credentialKind;
import '../security/ssh_configuration_page.dart';
import '../servers/ledger_controller.dart';
import '../servers/server_picker.dart';
import 'connection_form.dart';
import 'error_details_ui.dart';
import 'ssh_service.dart';
import 'terminal_page.dart';

Future<TerminalFailure?> openSshTerminal(
  BuildContext context, {
  required LedgerController ledger,
  required SshTarget target,
  required bool fromSavedConfig,
  bool powerMode = false,
  SshServiceFactory? serviceFactory,
}) => Navigator.push<TerminalFailure>(
  context,
  MaterialPageRoute<TerminalFailure>(
    settings: const RouteSettings(name: sshTerminalRouteName),
    builder: (_) => TerminalPage(
      ledger: ledger,
      target: target,
      fromSavedConfig: fromSavedConfig,
      powerMode: powerMode,
      serviceFactory: serviceFactory,
    ),
  ),
);

/// Saved configurations and temporary targets use the same terminal flow.
/// Opening this page only reads metadata; the connect button is the network gate.
class SshConnectPage extends StatefulWidget {
  const SshConnectPage({
    super.key,
    required this.ledger,
    this.initialServerId,
    this.powerMode = false,
    this.serviceFactory,
  });
  final LedgerController ledger;
  final String? initialServerId;
  final bool powerMode;
  final SshServiceFactory? serviceFactory;

  @override
  State<SshConnectPage> createState() => _SshConnectPageState();
}

class _SshConnectPageState extends State<SshConnectPage>
    with LocaleRevalidatingForm<SshConnectPage> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '22');
  final _username = TextEditingController();
  String? _serverId, _credentialId, _proxyId;
  int _configRevision = -1;
  LocalizedMessage? _error;
  // Why the last attempt never became a session (auth, host key, timeout).
  TerminalFailure? _sessionError;
  bool _loading = true, _opening = false;
  bool _saveToServer = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final loaded = await widget.ledger.security.initialize();
    if (!mounted) {
      return;
    }
    setState(() {
      _loading = false;
      _error = loaded
          ? null
          : LocalizedText((l10n) => l10n.connectionReadFailed);
      if (loaded) {
        _selectServer(widget.initialServerId);
      }
    });
  }

  void _selectServer(String? id) {
    _serverId = id;
    final config = id == null ? null : widget.ledger.security.configFor(id);
    _configRevision = config?.revision ?? -1;
    _host.text =
        config?.host ?? widget.ledger.byId(id ?? '')?.primaryAddress ?? '';
    _port.text = '${config?.port ?? 22}';
    _username.text = config?.username ?? '';
    _credentialId = config?.credentialId;
    _proxyId = config?.proxyId;
    _saveToServer = id != null && config == null;
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _username.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_opening || kIsWeb) {
      return;
    }
    if (!validateForm()) {
      return;
    }
    final serverId = _serverId;
    final server = widget.ledger.byId(serverId ?? '');
    if (server?.isDemo == true || server?.archived == true) {
      return;
    }
    final String host;
    final int port;
    final String username;
    final String credentialId;
    final String? proxyId;
    try {
      host = normalizedHost(_host.text);
      port = int.parse(_port.text);
      username = _username.text.trim();
      credentialId = _credentialId!;
      proxyId = _proxyId;
    } catch (_) {
      setState(
        () => _error = LocalizedText((l10n) => l10n.connectionInvalidDetails),
      );
      return;
    }
    final target = SshTarget(
      name: server?.name ?? '',
      isTemporary: server == null,
      host: host,
      port: port,
      username: username,
      credentialId: credentialId,
      serverId: serverId,
      proxyId: proxyId,
    );
    setState(() {
      _opening = true;
      _sessionError = null;
    });
    final fromSavedConfig =
        _saveToServer && serverId != null && !widget.powerMode;
    try {
      if (fromSavedConfig) {
        final revision = _configRevision;
        final saved = await widget.ledger.security.saveSshConfiguration(
          SshConfiguration(
            serverId: serverId,
            host: host,
            port: port,
            username: username,
            credentialId: credentialId,
            proxyId: proxyId,
            revision: revision,
          ),
        );
        if (!mounted) return;
        if (!saved) {
          setState(
            () => _error =
                widget.ledger.security.localizedError ??
                LocalizedText((l10n) => l10n.operationFailed),
          );
          return;
        }
        if (_serverId == serverId && _configRevision == revision) {
          _configRevision = revision + 1;
        }
      }
      final failure = await openSshTerminal(
        context,
        ledger: widget.ledger,
        target: target,
        fromSavedConfig: fromSavedConfig,
        powerMode: widget.powerMode,
        serviceFactory: widget.serviceFactory,
      );
      if (mounted && failure != null) {
        setState(() => _sessionError = failure);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = LocalizedText((l10n) => l10n.connectionInvalidDetails),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _opening = false);
      }
    }
  }

  /// Local metadata only: a pinned key for this host and port means the
  /// first-use verification is already done. Nothing is contacted here.
  bool? get _hostKeyTrusted {
    try {
      final host = normalizedHost(_host.text);
      final port = int.tryParse(_port.text);
      if (port == null) {
        return null;
      }
      return widget.ledger.security.hostTrusts.any(
        (item) => item.host == host && item.port == port,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickServer() async {
    final l10n = context.l10n;
    // Match configFor's first entry without rescanning the list for each row.
    final sshHosts = <String, String>{};
    for (final config in widget.ledger.security.sshConfigurations) {
      sshHosts.putIfAbsent(config.serverId, () => config.host);
    }
    final id = await showServerPicker(
      context,
      title: l10n.connectionTargetServer,
      selected: _serverId ?? '',
      servers: widget.ledger.active,
      sshHosts: sshHosts,
      first: AppPickerOption(
        key: const ValueKey('connect-target-temporary'),
        value: '',
        title: l10n.connectionTemporaryTarget,
      ),
      serverTitle: (s) =>
          '${s.name}${s.isDemo ? l10n.connectionDemoSuffix : ''}',
      serverKey: (s) => ValueKey('connect-target-${s.id}'),
    );
    if (id == null || !mounted) {
      return;
    }
    setState(() => _selectServer(id == '' ? null : id));
  }

  Future<void> _manageCredentials() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => SecurityPage(ledger: widget.ledger)),
    );
    if (mounted) {
      setState(() {});
    }
  }

  /// Built from the sheet's own context so that an open list follows a live
  /// language change.
  Future<String?> _chooseCredential() => showAppSheet<String>(
    context,
    title: context.l10n.connectionSavedCredentials,
    builder: (sheetContext) {
      final palette = sheetContext.palette;
      return AppSection(
        topSpacing: 4,
        children: [
          for (final item in widget.ledger.security.credentials)
            AppRow(
              title:
                  '${item.name} · ${credentialKind(item, l10n: sheetContext.l10n)}',
              trailing: item.id == _credentialId
                  ? Icon(Icons.check_rounded, size: 22, color: palette.primary)
                  : null,
              onTap: () => Navigator.pop(sheetContext, item.id),
            ),
          AppRow(
            key: const ValueKey('connect-create-credential'),
            icon: Icons.add_circle_outline,
            iconColor: AppTints.accent,
            title: sheetContext.l10n.v2SshNewCredential,
            onTap: () => Navigator.pop(sheetContext, '\u0000new'),
          ),
        ],
      );
    },
  );

  Future<void> _pickCredential(FormFieldState<String> field) async {
    final id = widget.ledger.security.credentials.isEmpty
        ? '\u0000new'
        : await _chooseCredential();
    if (id == null || !mounted) {
      return;
    }
    String chosenId = id;
    if (id == '\u0000new') {
      final l10n = context.l10n;
      final kind = await showAppPicker<CredentialKind>(
        context,
        title: l10n.securityAddLoginCredential,
        options: [
          AppPickerOption(
            value: CredentialKind.privateKey,
            title: l10n.securityImportKey,
            icon: credentialIcon(CredentialKind.privateKey),
          ),
          AppPickerOption(
            value: CredentialKind.password,
            title: l10n.securitySaveUsernamePassword,
            icon: credentialIcon(CredentialKind.password),
          ),
        ],
      );
      if (kind == null || !mounted) return;
      final security = widget.ledger.security;
      final beforeIds = security.credentials.map((c) => c.id).toSet();
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => CredentialForm(ledger: widget.ledger, kind: kind),
        ),
      );
      if (!mounted) return;
      final created = security.credentials
          .where((c) => !beforeIds.contains(c.id))
          .firstOrNull;
      if (created == null) return;
      chosenId = created.id;
      if (_username.text.trim().isEmpty && created.defaultUsername.isNotEmpty) {
        _username.text = created.defaultUsername;
      }
    }
    setState(() => _credentialId = chosenId);
    if (field.hasError) {
      field.validate();
    }
  }

  Future<void> _pickProxy() async {
    final choice = await chooseProxy(
      context,
      widget.ledger,
      selectedId: _proxyId,
    );
    if (choice != null && mounted) setState(() => _proxyId = choice.savedId);
  }

  Future<void> _editSavedSettings() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            SshConfigurationPage(ledger: widget.ledger, serverId: _serverId!),
      ),
    );
    if (mounted) {
      setState(() => _selectServer(_serverId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final security = widget.ledger.security;
    final server = widget.ledger.byId(_serverId ?? '');
    final credential = security.credentials
        .where((item) => item.id == _credentialId)
        .firstOrNull;
    final trusted = _hostKeyTrusted;
    final notes = [
      l10n.connectionIdentityFirst,
      if (_serverId != null && !widget.powerMode && _saveToServer)
        l10n.v2SshSaveToServer
      else
        l10n.connectionTemporaryChangesHelp,
    ];
    final canConnect =
        !(_opening ||
            kIsWeb ||
            server?.isDemo == true ||
            security.needsReload ||
            _error != null);
    return AppScaffold(
      title: widget.powerMode
          ? l10n.connectionChoosePowerTarget
          : l10n.sshQuickConnect,
      largeTitle: false,
      bottomBar: _loading
          ? null
          : AppButton(
              key: const ValueKey('connect-start'),
              label: l10n.connectionReviewConnect,
              icon: widget.powerMode
                  ? Icons.power_settings_new_rounded
                  : Icons.terminal_rounded,
              destructive: widget.powerMode,
              expand: true,
              onPressed: canConnect ? _connect : null,
            ),
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.only(top: 80),
            child: Center(child: CupertinoActivityIndicator()),
          )
        else
          Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (kIsWeb)
                  AppBanner(
                    tone: AppTone.amber,
                    icon: Icons.warning_amber_rounded,
                    text: l10n.connectionWebPreviewWarning,
                  ),
                if (widget.powerMode)
                  AppBanner(
                    tone: AppTone.red,
                    icon: Icons.power_settings_new_rounded,
                    text: l10n.connectionPowerAfterConnect,
                  ),
                if (_sessionError != null)
                  ErrorBanner(
                    key: const ValueKey('connect-session-error'),
                    text: _sessionError!.message,
                    details: _sessionError!.details,
                  ),
                if (_error != null) ...[
                  AppBanner(
                    tone: AppTone.red,
                    icon: Icons.error_outline_rounded,
                    text: _error!.messageFor(l10n),
                  ),
                  AppSection(
                    topSpacing: 10,
                    children: [
                      AppRow(
                        title: l10n.connectionReloadDetails,
                        center: true,
                        onTap: _load,
                      ),
                    ],
                  ),
                ],
                AppSection(
                  header: l10n.uiConnTarget,
                  footer: server?.isDemo == true
                      ? l10n.connectionDemoBlocked
                      : null,
                  children: [
                    AppFormRow.pick(
                      key: const ValueKey('connect-target'),
                      label: l10n.connectionTargetServer,
                      value: server == null
                          ? l10n.connectionTemporaryTarget
                          : '${server.name}${server.isDemo ? l10n.connectionDemoSuffix : ''}',
                      onTap: _pickServer,
                    ),
                    ValidatedTextRow(
                      fieldKey: const ValueKey('connect-host'),
                      label: l10n.serverHostAddress,
                      hint: l10n.connectionAddressHint,
                      controller: _host,
                      mono: true,
                      keyboardType: TextInputType.url,
                      onChanged: (_) => setState(() {}),
                      validator: (value) {
                        try {
                          normalizedHost(value);
                          return null;
                        } catch (_) {
                          return l10n.connectionValidHost;
                        }
                      },
                    ),
                    ValidatedTextRow(
                      fieldKey: const ValueKey('connect-port'),
                      label: l10n.connectionPort,
                      controller: _port,
                      mono: true,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      validator: (value) {
                        final port = int.tryParse(value);
                        return port == null || port < 1 || port > 65535
                            ? l10n.connectionPortRange
                            : null;
                      },
                    ),
                    ValidatedTextRow(
                      fieldKey: const ValueKey('connect-user'),
                      label: l10n.connectionUsername,
                      controller: _username,
                      maxLength: 64,
                      validator: (value) =>
                          value.trim().isEmpty ||
                              RegExp(r'[\x00-\x20\x7f]').hasMatch(value.trim())
                          ? l10n.connectionValidUsername
                          : null,
                    ),
                  ],
                ),
                AppSection(
                  header: l10n.uiConnCredential,
                  children: [
                    FormField<String>(
                      validator: (_) =>
                          security.credentials.any(
                            (item) => item.id == _credentialId,
                          )
                          ? null
                          : l10n.connectionChooseCredentials,
                      builder: (field) => AppFormRow.pick(
                        key: ValueKey(
                          'connect-credential-$_serverId-$_credentialId',
                        ),
                        label: l10n.connectionSavedCredentials,
                        value: credential == null
                            ? null
                            : '${credential.name} · ${credentialKind(credential, l10n: l10n)}',
                        placeholder: '—',
                        errorText: field.errorText,
                        onTap: () => _pickCredential(field),
                      ),
                    ),
                    if (credential != null &&
                        credential.defaultUsername.isNotEmpty)
                      AppRow(
                        title: l10n.connectionUseDefaultUsername(
                          credential.defaultUsername,
                        ),
                        center: true,
                        onTap: () => setState(
                          () => _username.text = credential.defaultUsername,
                        ),
                      ),
                    AppRow(
                      title: l10n.connectionManageCredentials,
                      chevron: true,
                      onTap: _manageCredentials,
                    ),
                    if (_serverId != null)
                      AppRow(
                        title: l10n.connectionEditSavedSettings,
                        chevron: true,
                        onTap: _editSavedSettings,
                      ),
                  ],
                ),
                AppSection(
                  footer: _proxyId == null ? null : l10n.r13ProxyRowFooter,
                  children: [
                    AppFormRow.pick(
                      key: const ValueKey('connect-proxy'),
                      label: l10n.r13ProxyRow,
                      value: _proxyId == null
                          ? l10n.r13ProxyDirect
                          : (security.proxyById(_proxyId)?.name ??
                                l10n.r13ProxyMissing),
                      onTap: _pickProxy,
                    ),
                    if (_serverId != null && !widget.powerMode)
                      AppSwitchRow(
                        key: const ValueKey('connect-save-to-server'),
                        title: l10n.v2SshSaveToServer,
                        value: _saveToServer,
                        onChanged: (v) => setState(() => _saveToServer = v),
                      ),
                  ],
                ),
                AppSection(
                  header: l10n.uiConnStatus,
                  footerWidget: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final note in notes)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(note, style: context.footnoteStyle),
                        ),
                    ],
                  ),
                  children: [
                    AppKeyValueRow(
                      label: l10n.uiConnHostKey,
                      valueWidget: trusted == null
                          ? null
                          : StatusPill(
                              trusted
                                  ? l10n.uiConnHostKeyVerified
                                  : l10n.uiConnHostKeyFirstUse,
                              tone: trusted ? AppTone.green : AppTone.amber,
                              dot: true,
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
