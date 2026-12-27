import 'package:flutter/foundation.dart' show mapEquals;

import '../data/ledger_store.dart';
import '../security/host_trust.dart';
import '../security/proxy_models.dart';
import '../security/security_models.dart';
import '../servers/ledger_controller.dart';
import 'ssh_service.dart';

/// Metadata reviewed before opening a saved SSH target. A later refresh must
/// not substitute another endpoint, credential or proxy for this session.
class SavedSshSnapshot {
  const SavedSshSnapshot._(this.config, this.credential, this.proxy);

  final SshConfiguration config;
  final CredentialMetadata credential;
  final ProxyRecord? proxy;

  static SavedSshSnapshot? capture(LedgerController ledger, String id) {
    final security = ledger.security;
    final config = security.configFor(id);
    if (config == null || config.credentialId == null) return null;
    final credential = security.credentials
        .where((c) => c.id == config.credentialId)
        .firstOrNull;
    final proxy = security.proxyById(config.proxyId);
    if (credential == null || proxy?.id != config.proxyId) return null;
    return SavedSshSnapshot._(config, credential, proxy);
  }

  bool matches(SshTarget target) =>
      config.serverId == target.serverId &&
      normalizedHost(config.host) == normalizedHost(target.host) &&
      config.port == target.port &&
      config.username == target.username &&
      credential.id == target.credentialId &&
      config.proxyId == target.proxyId;

  Future<bool> isCurrent(LedgerController ledger) async {
    final id = config.serverId;
    final store = ledger.store;
    final route = proxy;
    if (!await store.isCredentialCurrent(credential) ||
        (route != null && !await store.isProxyCurrent(route))) {
      return false;
    }
    final saved = (await store.sshConfigurations())
        .where((c) => c.serverId == id)
        .firstOrNull;
    if (!mapEquals(saved?.toMap(), config.toMap()) ||
        !await store.isConnectableServer(id)) {
      return false;
    }
    final server = ledger.byId(id);
    final security = ledger.security;
    final latest = capture(ledger, id);
    return server != null &&
        !server.archived &&
        !server.isDemo &&
        security.loaded &&
        !security.needsReload &&
        latest != null &&
        mapEquals(latest.config.toMap(), config.toMap()) &&
        mapEquals(latest.credential.toMap(), credential.toMap()) &&
        mapEquals(latest.proxy?.toMap(), route?.toMap());
  }
}
