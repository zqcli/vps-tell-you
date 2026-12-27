import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/finance_models.dart';
import 'package:vps_tell_you/finance/fx_rate_service.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';

import 'support/legacy_ledger_fixture.dart' show openRawLedger;
import 'support/provider_fixture.dart' show removeV15Schema;

const today = LedgerDate(2026, 12, 27);
const payload = '''
{"Date":"2026-12-26","CNY":{"USD":1.38e-1,"eur":"1.25E-1","hkd":1.1,
"gbp":0.11,"jpy":21.5,"cad":0.2,"aud":0.21,"sgd":0.18,"twd":4.5}}
''';
const rates = {
  'USD': '7.246377',
  'EUR': '8',
  'HKD': '0.909091',
  'GBP': '9.090909',
  'JPY': '0.046512',
  'CAD': '5',
  'AUD': '4.761905',
  'SGD': '5.555556',
  'TWD': '0.222222',
};
FxFetchResult parse(String body) => HttpFxRateSource.parseCnyPayload(
  body,
  today: today,
  sourceHost: 'rates.example',
);

class _Source implements FxRateSource {
  int calls = 0;
  bool fail = false;
  Completer<void>? gate;
  @override
  Future<FxFetchResult> fetchLatest({
    required LedgerDate today,
    LedgerDate? minDate,
  }) async {
    calls++;
    await gate?.future;
    if (fail) throw const FxFetchException('offline');
    return parse(payload);
  }
}

void main() {
  test('rates are exact inverse decimals rounded once, half up', () {
    final result = parse(payload);
    expect(result.ratesToCny, rates);
    expect(result.rateDate, const LedgerDate(2026, 12, 26));
    expect(
      parse(payload.replaceFirst('21.5', '128')).ratesToCny['JPY'],
      '0.007813',
    );
    expect(
      parse(payload.replaceFirst('21.5', '128.0000000000000001'))
          .ratesToCny['JPY'],
      '0.007812',
    );
  });

  test('generic rates require a CNY base; dates cannot exceed today', () {
    final quotes = jsonDecode(payload)['CNY'];
    for (final field in ['base', 'Base_Code']) {
      final result = parse(
        jsonEncode({field: 'cNy', 'rates': quotes, 'date': today.toString()}),
      );
      expect(result.ratesToCny, rates);
      expect(result.rateDate, today);
    }
    for (final invalid in [
      {'rates': quotes},
      {'base': null, 'rates': quotes},
      {'base': 'USD', 'rates': quotes},
      {'base': 'USD', 'cny': quotes},
      {'base': 'CNY', 'base_code': 'GBP', 'cny': quotes},
    ]) {
      expect(
        () => parse(jsonEncode({...invalid, 'date': today.toString()})),
        throwsA(isA<FxFetchException>()),
      );
    }
  });

  test(
    'missing, invalid or future rate dates fall back to the mirror',
    () async {
      for (final invalid in [
        payload.replaceFirst('"Date":"2026-12-26",', ''),
        payload.replaceFirst('2026-12-26', 'not-a-date'),
        payload.replaceFirst('2026-12-26', '2026-02-29'),
        payload.replaceFirst('2026-12-26', '2026-12-28'),
      ]) {
        expect(
          () => parse(invalid),
          throwsA(
            isA<FxFetchException>().having(
              (e) => e.detail,
              'reason',
              'Missing or invalid rate date',
            ),
          ),
        );
        var requests = 0;
        final source = HttpFxRateSource(
          client: MockClient(
            (_) async =>
                http.Response(++requests == 1 ? invalid : payload, 200),
          ),
        );
        final result = await source.fetchLatest(today: today);
        expect(requests, 2);
        expect(result.sourceHost, 'latest.currency-api.pages.dev');
        expect(result.rateDate, today.addDays(-1));
      }
    },
  );

  test(
    'a stale primary tries the mirror and retains the newest quote',
    () async {
      for (final second in [today, today.addDays(-2)]) {
        var requests = 0;
        final source = HttpFxRateSource(
          client: MockClient(
            (_) async => http.Response(
              ++requests == 1
                  ? payload
                  : payload.replaceFirst('2026-12-26', second.toString()),
              200,
            ),
          ),
        );
        final result = await source.fetchLatest(today: today, minDate: today);
        expect(requests, 2);
        expect(result.rateDate, second == today ? today : today.addDays(-1));
      }
    },
  );

  test('a non-CNY rates table falls through to the next mirror', () async {
    final wrong = jsonEncode({
      'base': 'USD',
      'date': today.toString(),
      'rates': jsonDecode(payload)['CNY'],
    });
    var calls = 0;
    final source = HttpFxRateSource(
      client: MockClient(
        (_) async => http.Response(++calls == 1 ? wrong : payload, 200),
      ),
    );
    final result = await source.fetchLatest(today: today);
    expect(result.sourceHost, 'latest.currency-api.pages.dev');
    expect(result.ratesToCny, rates);
    expect(calls, 2);
  });

  test(
    'rejects malformed JSON, missing, non-positive and unrepresentable rates',
    () {
      for (final body in [
        '{',
        '[]',
        '{}',
        payload.replaceFirst(',"twd":4.5', ''),
        for (final quote in [
          '0',
          '-1',
          'null',
          'true',
          '"NaN"',
          '"Infinity"',
          '1e999999',
          '1e-20',
          '1e9',
        ])
          payload.replaceFirst('4.5', quote),
      ]) {
        expect(
          () => parse(body),
          throwsA(isA<FxFetchException>()),
          reason: body,
        );
      }
    },
  );

  test('insecure and credential-bearing URLs never reach the client', () async {
    final source = HttpFxRateSource(
      endpoints: [
        Uri.parse('http://rates.example'),
        Uri.parse('https://user@rates.example'),
      ],
      client: MockClient((_) async => fail('Unexpected request')),
    );
    await expectLater(
      source.fetchLatest(today: today),
      throwsA(isA<FxFetchException>()),
    );
  });

  test('anonymous HTTPS fallback uses only the successful host', () async {
    final urls = <String>[];
    final source = HttpFxRateSource(
      client: MockClient((request) async {
        urls.add(request.url.toString());
        expect(request.method, 'GET');
        expect(request.headers.keys.map((k) => k.toLowerCase()), ['accept']);
        expect(request.followRedirects, isFalse);
        return urls.length == 1
            ? http.Response('', 503)
            : http.Response(payload, 200);
      }),
    );
    final result = await source.fetchLatest(today: today);
    expect(urls, kDefaultFxEndpoints);
    expect(result.sourceHost, 'latest.currency-api.pages.dev');
    expect(result.ratesToCny, rates);
  });

  test('invalid primary and failed mirror surface one fetch failure', () async {
    var calls = 0;
    final source = HttpFxRateSource(
      client: MockClient(
        (request) async =>
            ++calls == 1 ? http.Response('{}', 200) : http.Response('', 500),
      ),
    );
    await expectLater(
      source.fetchLatest(today: today),
      throwsA(isA<FxFetchException>()),
    );
    expect(calls, 2);
  });

  test('timing out signals the underlying abortable request', () async {
    final aborted = Completer<void>();
    final source = HttpFxRateSource(
      timeout: Duration.zero,
      endpoints: [Uri.https('rates.example')],
      client: MockClient.streaming((request, _) async {
        final trigger = (request as http.AbortableRequest).abortTrigger!;
        await trigger;
        aborted.complete();
        throw http.RequestAbortedException(request.url);
      }),
    );
    await expectLater(
      source.fetchLatest(today: today),
      throwsA(isA<FxFetchException>()),
    );
    await expectLater(aborted.future, completes);
  });

  test('oversized Content-Length rejects even a small valid body', () async {
    final bytes = utf8.encode(payload);
    final source = HttpFxRateSource(
      maxBytes: bytes.length,
      endpoints: [Uri.https('rates.example')],
      client: MockClient.streaming(
        (_, _) async => http.StreamedResponse(
          Stream.value(bytes),
          200,
          contentLength: bytes.length + 1,
        ),
      ),
    );
    await expectLater(
      source.fetchLatest(today: today),
      throwsA(
        isA<FxFetchException>().having(
          (e) => e.detail,
          'reason',
          contains('Too large'),
        ),
      ),
    );
  });

  test('undeclared oversized response cancels before the next chunk', () async {
    var readPastLimit = false;
    Stream<List<int>> chunks() async* {
      yield [1, 2];
      yield [3, 4];
      readPastLimit = true;
    }

    final source = HttpFxRateSource(
      maxBytes: 3,
      endpoints: [Uri.https('rates.example')],
      client: MockClient.streaming(
        (request, body) async => http.StreamedResponse(chunks(), 200),
      ),
    );
    await expectLater(
      source.fetchLatest(today: today),
      throwsA(isA<FxFetchException>()),
    );
    expect(readPastLimit, isFalse);
  });

  group('ledger', () {
    late Directory dir;
    String path() => '${dir.path}/ledger.db';
    late DateTime now;
    late LedgerStore store;
    late LedgerController ledger;
    late _Source source;
    Future<LedgerStore> open() => LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path(),
      clock: () => now,
    );
    Future<void> load([FxRateSource? override]) async {
      ledger = LedgerController(
        store,
        clock: () => now,
        fxRateSource: override ?? source,
      );
      await ledger.refresh();
    }

    setUpAll(sqfliteFfiInit);
    setUp(() async {
      now = DateTime.utc(2026, 12, 27);
      source = _Source();
      dir = await Directory.systemTemp.createTemp('fx-ledger-');
      store = await open();
      await load();
    });
    tearDown(() async {
      ledger.dispose();
      await store.close();
      await dir.delete(recursive: true);
    });

    test(
      'one launch, persistent 12 hour throttle and disabled switch',
      () async {
        await ledger.startFxAutoUpdate();
        expect(ledger.fxSyncState, FxSyncState.ready);
        expect(ledger.fxLastSyncedAt, now);
        now = now.add(const Duration(hours: 12));
        await ledger.startFxAutoUpdate();
        expect(source.calls, 1);
        now = now.subtract(const Duration(seconds: 1));
        ledger.dispose();
        await load();
        expect(await ledger.refreshFxRates(manual: false), isFalse);
        now = now.add(const Duration(seconds: 1));
        expect(await ledger.refreshFxRates(manual: false), isTrue);
        await ledger.setFxAutoUpdate(false);
        ledger.dispose();
        await load();
        now = now.add(const Duration(days: 1));
        await ledger.startFxAutoUpdate();
        expect(source.calls, 2);
        expect(await ledger.refreshFxRates(), isTrue);
      },
    );

    test(
      'a single manual rate survives restart and background updates',
      () async {
        await ledger.saveFx(const FxSettings(usdToCny: '7', rateDate: today));
        ledger.dispose();
        await load();
        await ledger.startFxAutoUpdate();
        expect(source.calls, 0);
        expect((await store.fxSettings()).ratesToCny, {'USD': '7'});
        expect(await ledger.refreshFxRates(), isTrue);
        expect(ledger.fxOrigin, FxRateOrigin.publicAuto);
        expect(ledger.fx.ratesToCny, rates);
      },
    );

    test('v14 USD and EUR survive migration and first launch', () async {
      await store.saveFx(
        const FxSettings(usdToCny: '7', eurToCny: '8.5', rateDate: today),
      );
      ledger.dispose();
      await store.close();
      final db = await openRawLedger(path());
      await removeV15Schema(db);
      await db.setVersion(14);
      await db.close();
      store = await open();
      await load();
      await ledger.startFxAutoUpdate();
      expect(source.calls, 0);
      expect(ledger.fxOrigin, FxRateOrigin.manual);
      expect((await store.fxSettings()).ratesToCny, {'USD': '7', 'EUR': '8.5'});
    });

    test('legacy and edited complete rates require explicit refresh', () async {
      const manual = FxSettings(ratesToCny: rates, rateDate: today);
      await store.saveFx(manual);
      await ledger.refresh();
      expect(ledger.fxOrigin, FxRateOrigin.manual);
      await ledger.startFxAutoUpdate();
      expect(source.calls, 0);
      expect(await ledger.refreshFxRates(), isTrue);
      expect(ledger.fxOrigin, FxRateOrigin.publicAuto);
      await ledger.saveFx(manual);
      now = now.add(const Duration(days: 1));
      expect(await ledger.refreshFxRates(manual: false), isFalse);
      expect(source.calls, 1);
      await ledger.saveFx(const FxSettings());
      expect(ledger.fxOrigin, FxRateOrigin.none);
      expect(await ledger.refreshFxRates(manual: false), isTrue);
    });

    test(
      'failure with no cache and successful retry publish distinct states',
      () async {
        source.fail = true;
        expect(await ledger.refreshFxRates(), isFalse);
        expect(ledger.fxFailureKind, FxSyncFailureKind.networkNoCache);
        expect(ledger.fxSyncState, FxSyncState.failed);
        expect(ledger.fx.ratesToCny, isEmpty);
        source.fail = false;
        expect(await ledger.refreshFxRates(), isTrue);
        expect(ledger.fxFailureKind, FxSyncFailureKind.none);
        expect(ledger.fxLastError, isNull);
      },
    );

    test('a manual save clears the previous no-cache failure', () async {
      source.fail = true;
      expect(await ledger.refreshFxRates(), isFalse);
      expect(ledger.fxFailureKind, FxSyncFailureKind.networkNoCache);
      await ledger.saveFx(const FxSettings(usdToCny: '6.88', rateDate: today));
      expect(ledger.fxSyncState, FxSyncState.ready);
      expect(ledger.fxFailureKind, FxSyncFailureKind.none);
      expect(ledger.fxLastError, isNull);
      expect(ledger.fxOrigin, FxRateOrigin.manual);
      expect((await store.fxSettings()).ratesToCny, {'USD': '6.88'});
      expect(source.calls, 1);
    });

    test('a late network error cannot invalidate newer manual rates', () async {
      source.gate = Completer<void>();
      final fetch = ledger.refreshFxRates();
      expect(ledger.fxSyncState, FxSyncState.syncing);
      await ledger.saveFx(const FxSettings(usdToCny: '6.88', rateDate: today));
      source.gate!.completeError(const FxFetchException('offline'));
      expect(await fetch, isFalse);
      expect(ledger.fxSyncState, FxSyncState.ready);
      expect(ledger.fxFailureKind, FxSyncFailureKind.none);
      expect(ledger.fxLastError, isNull);
      expect(ledger.fxOrigin, FxRateOrigin.manual);
      expect(ledger.fx.ratesToCny, {'USD': '6.88'});
    });

    test(
      'two stale mirrors cannot roll back public rates or extend the throttle',
      () async {
        expect(await ledger.refreshFxRates(), isTrue);
        final syncedAt = now;
        final before = await store.preferences();
        now = now.add(const Duration(hours: 12));
        var requests = 0;
        var recovered = false;
        final mirrors = HttpFxRateSource(
          client: MockClient((_) async {
            requests++;
            final date = recovered
                ? today
                : today.addDays(requests.isOdd ? -3 : -2);
            return http.Response(
              payload.replaceFirst('2026-12-26', date.toString()),
              200,
            );
          }),
        );
        ledger.dispose();
        await load(mirrors);
        for (final manual in [true, false]) {
          expect(await ledger.refreshFxRates(manual: manual), isFalse);
          expect(ledger.fxFailureKind, FxSyncFailureKind.staleMirror);
          expect(ledger.fxSyncState, FxSyncState.failed);
          expect(ledger.fx.rateDate, today.addDays(-1));
          expect((await store.fxSettings()).rateDate, today.addDays(-1));
          expect(ledger.fxLastSyncedAt, syncedAt);
          expect(await store.preferences(), before);
        }
        expect(requests, 4);
        recovered = true;
        expect(await ledger.refreshFxRates(manual: false), isTrue);
        expect(ledger.fx.rateDate, today);
        expect(ledger.fxLastSyncedAt, now);
        expect(requests, 5);
      },
    );

    test('failed view preferences leave mutations available and retry the same snapshot', () async {
      final db = await openRawLedger(path());
      await db.execute(
        '''CREATE TRIGGER abort_list BEFORE INSERT ON app_preferences
        WHEN NEW.key='server_list_grouped' BEGIN SELECT RAISE(ABORT, 'grouping failure'); END''',
      );
      final reported = Completer<FlutterErrorDetails>();
      final previous = FlutterError.onError;
      FlutterError.onError = reported.complete;
      try {
        ledger.listState.toggleGrouping();
        expect(
          (await reported.future).exceptionAsString(),
          contains('grouping failure'),
        );
      } finally {
        FlutterError.onError = previous;
      }
      expect(ledger.viewPreferencesSaveFailed, isTrue);
      expect(ledger.refreshFailed, isFalse);
      expect(ledger.canMutate, isTrue);
      expect((await store.preferences())['server_list_grouped'], isNull);
      await ledger.mutate(() => store.saveGroup('New group'));
      expect(ledger.groups.single.name, 'New group');
      expect(ledger.listState.grouped, isTrue);
      await db.execute('DROP TRIGGER abort_list');
      await ledger.retryViewPreferences();
      expect(ledger.viewPreferencesSaveFailed, isFalse);
      expect((await store.preferences())['server_list_grouped'], 'true');
    });

    test(
      'failure writing the last preference rolls back the entire snapshot',
      () async {
        await ledger.saveFx(const FxSettings(usdToCny: '6', rateDate: today));
        final before = await store.preferences();
        final db = await openRawLedger(path());
        await db.execute(
          '''CREATE TRIGGER abort_fx_metadata BEFORE INSERT ON app_preferences
        WHEN NEW.key='fx_source_host' BEGIN SELECT RAISE(ABORT, 'metadata failure'); END''',
        );
        expect(await ledger.refreshFxRates(), isFalse);
        expect(ledger.fxLastError, contains('metadata failure'));
        expect(ledger.fxFailureKind, FxSyncFailureKind.saveFailed);
        expect(ledger.fxSyncState, FxSyncState.failed);
        expect(ledger.refreshFailed, isFalse);
        expect(await store.preferences(), before);
        final saved = await store.fxSettings();
        expect(saved.rateDate, today);
        expect(saved.ratesToCny, {'USD': '6'});
        expect(ledger.fxOrigin, FxRateOrigin.manual);
        expect(ledger.fx.ratesToCny, saved.ratesToCny);
      },
    );

    test(
      'committed rates with a failed read require reload, not another fetch',
      () async {
        final db = await openRawLedger(path());
        // Inject an unreadable extra row only after all valid rows are written.
        await db.execute(
          '''CREATE TRIGGER corrupt_read AFTER INSERT ON app_preferences
        WHEN NEW.key='fx_source_host' BEGIN INSERT INTO fx_rates VALUES ('BAD', X'FF'); END''',
        );
        expect(await ledger.refreshFxRates(), isFalse);
        expect(ledger.fxFailureKind, FxSyncFailureKind.reloadFailed);
        expect(ledger.fxSyncState, FxSyncState.failed);
        expect(ledger.refreshFailed, isTrue);
        expect(ledger.fx.ratesToCny, isEmpty);
        expect((await store.preferences())['fx_rate_origin'], 'public');
        await db.delete('fx_rates', where: "currency='BAD'");
        await ledger.refresh();
        expect(ledger.refreshFailed, isFalse);
        expect(ledger.fxFailureKind, FxSyncFailureKind.none);
        expect(ledger.fxSyncState, FxSyncState.ready);
        expect(ledger.fx.ratesToCny, rates);
        expect(source.calls, 1);
      },
    );

    test(
      'display change and network failure keep public cache and metadata',
      () async {
        await ledger.refreshFxRates();
        await ledger.saveFx(
          FxSettings(
            displayCurrency: 'JPY',
            ratesToCny: ledger.fx.ratesToCny,
            rateDate: ledger.fx.rateDate,
          ),
          markManual: false,
        );
        ledger.dispose();
        await load();
        source.fail = true;
        expect(await ledger.refreshFxRates(), isFalse);
        expect(ledger.fxSyncState, FxSyncState.failed);
        expect(ledger.fxFailureKind, FxSyncFailureKind.networkKeptCache);
        expect(ledger.fxLastError, contains('offline'));
        expect(ledger.fx.ratesToCny, rates);
        expect(ledger.fx.displayCurrency, 'JPY');
        expect(ledger.fxOrigin, FxRateOrigin.publicAuto);
        expect(ledger.fxSourceHost, 'rates.example');
        expect(ledger.fxLastSyncedAt, now);
      },
    );

    test(
      'turning off automatic updates cancels an outstanding background result',
      () async {
        source.gate = Completer<void>();
        final fetch = ledger.refreshFxRates(manual: false);
        await ledger.setFxAutoUpdate(false);
        source.gate!.complete();
        expect(await fetch, isFalse);
        expect(ledger.fxSyncState, FxSyncState.idle);
        expect((await store.fxSettings()).ratesToCny, isEmpty);
      },
    );

    test(
      'commit waits for another ledger mutation to release its gate',
      () async {
        source.gate = Completer<void>();
        final fetch = ledger.refreshFxRates();
        final release = Completer<void>();
        final mutation = ledger.mutate(() => release.future);
        source.gate!.complete();
        expect((await store.fxSettings()).ratesToCny, isEmpty);
        expect(ledger.fxSyncState, FxSyncState.syncing);
        release.complete();
        await mutation;
        expect(await fetch, isTrue);
        expect((await store.fxSettings()).ratesToCny, rates);
      },
    );

    test('display modes persist independently of ledger refresh', () async {
      for (final mode in CurrencyDisplayMode.values) {
        final refresh = ledger.refresh();
        await ledger.setCurrencyDisplayMode(mode);
        await refresh;
        expect(ledger.currencyDisplayMode, mode);
        ledger.dispose();
        await load();
        expect(ledger.currencyDisplayMode, mode);
      }
    });

    for (final manual in [false, true]) {
      test(
        'new manual rates take precedence over fetch (manual=$manual)',
        () async {
          source.gate = Completer<void>();
          final fetch = ledger.refreshFxRates(manual: manual);
          expect(ledger.busy, isFalse);
          expect(ledger.canRefreshFx, isFalse);
          expect(await ledger.refreshFxRates(), isFalse);
          await ledger.saveFx(
            FxSettings(
              displayCurrency: manual ? 'EUR' : 'USD',
              usdToCny: '5',
              rateDate: today,
            ),
          );
          source.gate!.complete();
          expect(await fetch, isFalse);
          expect(ledger.fx.displayCurrency, manual ? 'EUR' : 'USD');
          expect(ledger.fx.usdToCny, '5');
          expect((await store.fxSettings()).usdToCny, '5');
          expect(ledger.fxOrigin, FxRateOrigin.manual);
        },
      );

      test('display-only save merges with fetch (manual=$manual)', () async {
        source.gate = Completer<void>();
        final fetch = ledger.refreshFxRates(manual: manual);
        await ledger.saveFx(
          const FxSettings(displayCurrency: 'EUR'),
          markManual: false,
        );
        await ledger.refresh();
        source.gate!.complete();
        expect(await fetch, isTrue);
        final saved = await store.fxSettings();
        expect(saved.displayCurrency, 'EUR');
        expect(saved.ratesToCny, rates);
        expect(ledger.fxOrigin, FxRateOrigin.publicAuto);
      });
    }

    test(
      'explicit re-save of unchanged manual rates supersedes a request',
      () async {
        await ledger.saveFx(const FxSettings(usdToCny: '5', rateDate: today));
        source.gate = Completer<void>();
        final fetch = ledger.refreshFxRates();
        await ledger.saveFx(ledger.fx);
        source.gate!.complete();
        expect(await fetch, isFalse);
        expect((await store.fxSettings()).ratesToCny, {'USD': '5'});
      },
    );

    test('a changed rate date is not a display-only write', () async {
      await ledger.refreshFxRates();
      source.gate = Completer<void>();
      final fetch = ledger.refreshFxRates();
      await ledger.saveFx(
        const FxSettings(ratesToCny: rates, rateDate: today),
        markManual: false,
      );
      source.gate!.complete();
      expect(await fetch, isFalse);
      expect((await store.fxSettings()).rateDate, today);
    });

    test(
      'reloading a new origin invalidates a fetch even for identical rates',
      () async {
        await ledger.refreshFxRates();
        source.gate = Completer<void>();
        final fetch = ledger.refreshFxRates();
        await store.setPreference('fx_rate_origin', 'manual');
        await ledger.refresh();
        source.gate!.complete();
        expect(await fetch, isFalse);
        expect(ledger.fxOrigin, FxRateOrigin.manual);
        expect((await store.preferences())['fx_rate_origin'], 'manual');
      },
    );

    for (final mode in [BackupRestoreMode.overwrite, BackupRestoreMode.merge]) {
      test(
        'identical ${mode.name} restore invalidates a fetch only if it replaces rates',
        () async {
          await ledger.saveFx(const FxSettings(usdToCny: '5', rateDate: today));
          final backup = await store.exportLedgerBackup();
          source.gate = Completer<void>();
          final fetch = ledger.refreshFxRates();
          expect(ledger.fxSyncState, FxSyncState.syncing);
          final result = await ledger.restoreLedgerBackup(backup, mode: mode);
          final overwrite = mode == BackupRestoreMode.overwrite;
          expect(result.replacedFx, overwrite);
          expect(ledger.fxOrigin, FxRateOrigin.manual);
          expect(ledger.fx.rateDate, today);
          expect(ledger.fx.ratesToCny, {'USD': '5'});
          source.gate!.complete();
          expect(await fetch, !overwrite);
          expect(
            ledger.fxOrigin,
            overwrite ? FxRateOrigin.manual : FxRateOrigin.publicAuto,
          );
          final saved = await store.fxSettings();
          expect(saved.ratesToCny, overwrite ? {'USD': '5'} : rates);
          expect(saved.rateDate, overwrite ? today : today.addDays(-1));
          expect(ledger.fx.ratesToCny, saved.ratesToCny);
        },
      );
    }

    test('restoring a backup supersedes an earlier explicit request', () async {
      await ledger.saveFx(const FxSettings(usdToCny: '5', rateDate: today));
      final backup = await store.exportLedgerBackup();
      await ledger.refreshFxRates();
      source.gate = Completer<void>();
      final fetch = ledger.refreshFxRates();
      await ledger.restoreLedgerBackup(
        backup,
        mode: BackupRestoreMode.overwrite,
      );
      source.gate!.complete();
      expect(await fetch, isFalse);
      expect(ledger.fxOrigin, FxRateOrigin.manual);
      expect((await store.fxSettings()).ratesToCny, {'USD': '5'});
      expect(ledger.fxLastSyncedAt, isNull);
    });

    test(
      'restore clears public metadata only if it replaces the rates',
      () async {
        await ledger.saveFx(
          const FxSettings(ratesToCny: rates, rateDate: today),
        );
        final backup = await store.exportLedgerBackup();
        await ledger.refreshFxRates();
        await store.restoreLedgerBackup(backup, mode: BackupRestoreMode.merge);
        await ledger.refresh();
        expect(ledger.fxOrigin, FxRateOrigin.publicAuto);
        await store.restoreLedgerBackup(
          backup,
          mode: BackupRestoreMode.overwrite,
        );
        await ledger.refresh();
        expect(ledger.fxOrigin, FxRateOrigin.manual);
        expect(ledger.fxLastSyncedAt, isNull);
        expect(ledger.fxSourceHost, isNull);
      },
    );
  });
}
