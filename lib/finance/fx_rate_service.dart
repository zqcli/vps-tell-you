import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/value_types.dart';
import 'finance_models.dart';

enum CurrencyDisplayMode {
  convertedWithOriginal('converted_with_original'),
  convertedOnly('converted_only'),
  originalOnly('original_only');

  const CurrencyDisplayMode(this.storageValue);
  final String storageValue;
  static CurrencyDisplayMode parse(String? raw) => values.firstWhere(
    (mode) => mode.storageValue == raw,
    orElse: () => convertedWithOriginal,
  );
}

enum FxSyncState { idle, syncing, ready, failed }

enum FxSyncFailureKind {
  none,
  networkNoCache,
  networkKeptCache,
  staleMirror,
  saveFailed,
  reloadFailed,
}

enum FxRateOrigin {
  none('none'),
  publicAuto('public'),
  manual('manual');

  const FxRateOrigin(this.storageValue);
  final String storageValue;
  static FxRateOrigin parse(String? raw) => values.firstWhere(
    (origin) => origin.storageValue == raw,
    orElse: () => none,
  );
}

class FxFetchResult {
  const FxFetchResult({
    required this.ratesToCny,
    required this.rateDate,
    required this.sourceHost,
  });
  final Map<String, String> ratesToCny;
  final LedgerDate rateDate;
  final String sourceHost;
}

class FxFetchException implements Exception {
  const FxFetchException(this.detail);
  final String detail;
  @override
  String toString() => 'FxFetchException: $detail';
}

abstract interface class FxRateSource {
  /// Try alternate mirrors for quotes older than [minDate]. If all mirrors
  /// lag behind, return the newest valid quote so callers can report staleness.
  Future<FxFetchResult> fetchLatest({
    required LedgerDate today,
    LedgerDate? minDate,
  });
}

const kDefaultFxEndpoints = [
  'https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/cny.min.json',
  'https://latest.currency-api.pages.dev/v1/currencies/cny.min.json',
];
const _override = String.fromEnvironment('VPS_FX_BASE');

class HttpFxRateSource implements FxRateSource {
  HttpFxRateSource({
    List<Uri>? endpoints,
    this._client,
    this.timeout = const Duration(seconds: 10),
    this.maxBytes = 256 * 1024,
  }) : endpoints =
           endpoints ??
           [
             for (final url
                 in _override.isEmpty ? kDefaultFxEndpoints : [_override])
               Uri.parse(url),
           ];

  final http.Client? _client;
  final List<Uri> endpoints;
  final Duration timeout;
  final int maxBytes;

  @override
  Future<FxFetchResult> fetchLatest({
    required LedgerDate today,
    LedgerDate? minDate,
  }) async {
    final client = _client ?? http.Client();
    final errors = <String>[];
    FxFetchResult? newest;
    try {
      for (final uri in endpoints) {
        final abort = Completer<void>();
        try {
          final body = await _read(client, uri, abort.future).timeout(timeout);
          final quote = parseCnyPayload(
            body,
            today: today,
            sourceHost: uri.host,
          );
          if (minDate == null || quote.rateDate.compareTo(minDate) >= 0) {
            return quote;
          }
          if (newest == null || quote.rateDate.compareTo(newest.rateDate) > 0) {
            newest = quote;
          }
        } on Exception catch (error) {
          abort.complete();
          errors.add('${uri.host}: $error');
        }
      }
      if (newest != null) return newest;
      throw FxFetchException(
        errors.isEmpty ? 'No endpoints' : errors.join('; '),
      );
    } finally {
      if (_client == null) client.close();
    }
  }

  Future<String> _read(http.Client client, Uri uri, Future<void> abort) async {
    if (!uri.isScheme('https') || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw const FxFetchException('Expected public HTTPS endpoint');
    }
    final request = http.AbortableRequest('GET', uri, abortTrigger: abort)
      ..followRedirects = false
      ..headers['Accept'] = 'application/json';
    final response = await client.send(request);
    if (response.statusCode != 200 ||
        (response.contentLength ?? 0) > maxBytes) {
      await response.stream.listen(null).cancel();
      throw FxFetchException(
        response.statusCode == 200
            ? 'Too large'
            : 'HTTP ${response.statusCode}',
      );
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > maxBytes) {
        throw const FxFetchException('Too large');
      }
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes());
  }

  // Preserve the original decimal digits before jsonDecode can round a number
  // to a double. Skip complete JSON strings (including escaped quotes).
  static final _tokens = RegExp(
    r'"(?:[^"\\]|\\.)*"|(:\s*)(-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?)',
  );

  static FxFetchResult parseCnyPayload(
    String body, {
    required LedgerDate today,
    required String sourceHost,
  }) {
    final Object? decoded;
    try {
      decoded = jsonDecode(
        body.replaceAllMapped(
          _tokens,
          (m) => m[2] == null ? m[0]! : '${m[1]}"${m[2]}"',
        ),
      );
    } on FormatException {
      throw const FxFetchException('Invalid JSON');
    }
    final root = _lowerKeys(decoded);
    // An unlabelled rates table could be quoted against any currency. Even a
    // named CNY table cannot be trusted if its explicit base contradicts it.
    final bases = ['base', 'base_code'].where(root.containsKey);
    if ((root['cny'] == null && bases.isEmpty) ||
        bases.any(
          (key) =>
              root[key] is! String ||
              (root[key] as String).toUpperCase() != 'CNY',
        )) {
      throw const FxFetchException('Missing or conflicting CNY base');
    }
    final quotes = _lowerKeys(root['cny'] ?? root['rates']);
    final date = LedgerDate.tryParse('${root['date']}');
    if (date == null || date.compareTo(today) > 0) {
      throw const FxFetchException('Missing or invalid rate date');
    }
    return FxFetchResult(
      ratesToCny: Map.unmodifiable({
        for (final currency in Money.currencies)
          if (currency != 'CNY')
            currency: _inverse(quotes[currency.toLowerCase()], currency),
      }),
      rateDate: date,
      sourceHost: sourceHost,
    );
  }

  static Map<String, dynamic> _lowerKeys(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FxFetchException('Expected currency object');
    }
    return value.map((key, value) => MapEntry(key.toLowerCase(), value));
  }

  static final _decimal = RegExp(r'^\+?(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$');

  static String _inverse(Object? value, String currency) {
    final invalid = FxFetchException('Missing or invalid $currency rate');
    // Bound arbitrary-precision work even on a hostile scientific exponent.
    if (value is! String || value.length > 128) throw invalid;
    final match = _decimal.firstMatch(value.trim());
    if (match == null) throw invalid;
    final fraction = match[2] ?? '';
    final exponent = int.tryParse(match[3] ?? '0');
    if (exponent == null || exponent < -256 || exponent > 256) throw invalid;
    final digits = BigInt.parse('${match[1]}$fraction');
    if (digits == BigInt.zero) throw invalid;
    final scale = fraction.length - exponent;
    final factor = BigInt.from(10).pow(scale.abs());
    final perCny = scale < 0
        ? Rational(digits * factor)
        : Rational(digits, factor);
    final rate = formatRational(
      Rational.of(100) / perCny,
      digits: 6,
    ).replaceFirst(RegExp(r'\.?0+$'), '');
    if (FxSettings.parseRate(rate) == null) throw invalid;
    return rate;
  }
}
