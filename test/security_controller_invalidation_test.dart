import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/security/security_controller.dart';
import 'package:vps_tell_you/security/security_models.dart';
import 'package:vps_tell_you/security/security_status.dart';

class _Store extends Fake implements LedgerStore {}

class _Read {
  final started = Completer<void>();
  final result = Completer<SecurityMetadata>();

  void finish(String host) {
    final SecurityMetadata snapshot = (
      credentials: const [],
      configurations: [
        SshConfiguration(serverId: 'edge', host: host, username: 'ops'),
      ],
      proxies: const [],
      trusts: const [],
      cleanupCount: 0,
    );
    result.complete(snapshot);
  }
}

class _Security extends SecurityController {
  _Security(this.reads) : super(store: _Store());
  final List<_Read> reads;
  int count = 0;

  @override
  Future<SecurityMetadata> queryMetadata() {
    final read = reads[count++];
    read.started.complete();
    return read.result.future;
  }
}

void main() {
  test(
    'restore discards an in-flight metadata snapshot and coalesces reloads',
    () async {
      final old = _Read();
      final latest = _Read();
      final security = _Security([old, latest]);
      addTearDown(security.dispose);
      final published = <String?>[];
      security.addListener(() {
        if (security.status == SecurityStatus.ready) {
          published.add(security.configFor('edge')?.host);
        }
      });

      final first = security.initialize();
      await old.started.future;
      expect(security.status, SecurityStatus.loading);
      security.invalidate();
      final restore = security.reload();
      final retry = security.reload();
      old.finish('old.example');
      await latest.started.future;
      expect(await first, isFalse);
      expect(security.configFor('edge'), isNull);
      expect(security.loaded, isFalse);
      expect(security.needsReload, isTrue);
      expect(security.status, SecurityStatus.loading);
      expect(published, isEmpty);

      latest.finish('latest.example');
      expect(await restore, isTrue);
      expect(await retry, isTrue);
      expect(security.needsReload, isFalse);
      expect(security.status, SecurityStatus.ready);
      expect(published, ['latest.example']);
      expect(security.count, 2);
    },
  );

  test(
    'first load failure and retry stay distinct from ready metadata',
    () async {
      final first = _Read();
      final retry = _Read();
      final security = _Security([first, retry]);
      addTearDown(security.dispose);
      final load = security.initialize();
      await first.started.future;
      first.result.completeError(StateError('synthetic read failure'));
      expect(await load, isFalse);
      expect(security.status, SecurityStatus.failed);
      final recovery = security.reload();
      await retry.started.future;
      expect(security.status, SecurityStatus.loading);
      retry.finish('valid.example');
      expect(await recovery, isTrue);
      expect(security.status, SecurityStatus.ready);
      security.invalidate();
      expect(security.status, SecurityStatus.failed);
    },
  );
}
