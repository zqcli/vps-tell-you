part of 'ledger_controller.dart';

/// Coordinates public downloads with manual edits and ledger restores.
mixin FxSyncCoordinator on LedgerMutations {
  FxRateSource? get fxRateSource;
  bool get canRefreshFx =>
      fxRateSource != null && canMutate && fxSyncState != FxSyncState.syncing;
  FxSettings fx = const FxSettings();
  CurrencyDisplayMode currencyDisplayMode =
      CurrencyDisplayMode.convertedWithOriginal;
  bool fxAutoUpdate = true;
  FxRateOrigin fxOrigin = FxRateOrigin.none;
  DateTime? fxLastSyncedAt;
  String? fxSourceHost;
  FxSyncState fxSyncState = FxSyncState.idle;
  FxSyncFailureKind fxFailureKind = FxSyncFailureKind.none;
  String? fxLastError;
  bool _fxAutoStarted = false;
  int _fxRevision = 0, _displayRevision = 0, _autoRevision = 0;
  // Display-only writes must not invalidate a pending public rate download.
  int _fxRatesRevision = 0;

  (int, int, int) get _fxRevisions =>
      (_fxRevision, _displayRevision, _autoRevision);

  void _onFxRestore({required bool replacedFx}) {
    _fxRevision++;
    if (!replacedFx) return;
    _fxRatesRevision++;
    _clearFailure(FxSyncState.idle);
  }

  void _loadFx(
    (int, int, int) revision,
    FxSettings loadedFx,
    Map<String, String> preferences,
  ) {
    final (fxRevision, displayRevision, autoRevision) = revision;
    if (displayRevision == _displayRevision) {
      currencyDisplayMode = CurrencyDisplayMode.parse(
        preferences['fx_display_mode'],
      );
    }
    if (autoRevision == _autoRevision) {
      fxAutoUpdate = preferences['fx_auto_update'] != 'false';
    }
    if (fxRevision == _fxRevision) {
      final origin = preferences['fx_rate_origin'];
      final loadedOrigin = origin == null && loadedFx.ratesToCny.isNotEmpty
          ? FxRateOrigin.manual
          : FxRateOrigin.parse(origin);
      _publishFx(loadedFx, loadedOrigin);
      fxLastSyncedAt = DateTime.tryParse(preferences['fx_last_synced_at'] ?? '')
          ?.toUtc();
      fxSourceHost = preferences['fx_source_host'];
      if (fxFailureKind == FxSyncFailureKind.reloadFailed) {
        _setFxState(FxSyncState.ready);
      }
    }
  }

  Future<void> setCurrencyDisplayMode(CurrencyDisplayMode mode) async {
    if (_disposed) return;
    await store.setPreference('fx_display_mode', mode.storageValue);
    if (_disposed) return;
    _displayRevision++;
    currencyDisplayMode = mode;
    notifyListeners();
  }

  Future<void> setFxAutoUpdate(bool enabled) async {
    if (_disposed) return;
    await store.setPreference('fx_auto_update', enabled.toString());
    if (_disposed) return;
    _autoRevision++;
    fxAutoUpdate = enabled;
    notifyListeners();
  }

  Future<void> saveFx(FxSettings settings, {bool markManual = true}) =>
      _writeFx(
        settings,
        origin: !markManual
            ? null
            : settings.ratesToCny.isEmpty
            ? FxRateOrigin.none
            : FxRateOrigin.manual,
      );

  void _publishFx(
    FxSettings settings,
    FxRateOrigin origin, {
    bool manualSave = false,
  }) {
    final ratesChanged =
        manualSave ||
        origin != fxOrigin ||
        settings.rateDate != fx.rateDate ||
        !mapEquals(settings.ratesToCny, fx.ratesToCny);
    if (ratesChanged) {
      _fxRatesRevision++;
    }
    fx = settings;
    fxOrigin = origin;
    if (ratesChanged) _clearFailure(_cachedState);
  }

  FxSyncState get _cachedState =>
      fx.ratesToCny.isEmpty ? FxSyncState.idle : FxSyncState.ready;

  void _clearFailure(FxSyncState state) {
    if (fxSyncState == FxSyncState.failed &&
        fxFailureKind != FxSyncFailureKind.reloadFailed) {
      _setFxState(state);
    }
  }

  void _setFxState(
    FxSyncState state, {
    FxSyncFailureKind failure = FxSyncFailureKind.none,
    Object? error,
  }) {
    fxSyncState = state;
    fxFailureKind = failure;
    fxLastError = error?.toString();
  }

  bool _failFx(FxSyncFailureKind failure, Object error) {
    _setFxState(FxSyncState.failed, failure: failure, error: error);
    return false;
  }

  Future<void> _writeFx(
    FxSettings settings, {
    FxRateOrigin? origin,
    DateTime? syncedAt,
    String? host,
  }) => _mutate(
    () {
      _fxRevision++;
      return store.saveFx(
        settings,
        preferences: {
          'fx_rate_origin': ?origin?.storageValue,
          'fx_last_synced_at': ?syncedAt?.toIso8601String(),
          'fx_source_host': ?host,
        },
      );
    },
    () async {
      final saved = await store.fxSettings();
      _fxRevision++;
      _publishFx(
        saved,
        origin ?? fxOrigin,
        manualSave:
            origin == FxRateOrigin.manual || origin == FxRateOrigin.none,
      );
      if (syncedAt != null) fxLastSyncedAt = syncedAt;
      if (host != null) fxSourceHost = host;
    },
  );

  Future<void> startFxAutoUpdate() async {
    if (_fxAutoStarted) return;
    _fxAutoStarted = true;
    await refreshFxRates(manual: false);
  }

  bool _obsoleteRequest(int revision, {required bool manual}) =>
      _disposed ||
      refreshFailed ||
      revision != _fxRatesRevision ||
      (!manual && !fxAutoUpdate);

  Future<bool> refreshFxRates({bool manual = true}) async {
    final source = fxRateSource;
    if (_disposed ||
        source == null ||
        refreshFailed ||
        fxSyncState == FxSyncState.syncing) {
      return false;
    }
    if (!manual) {
      if (!fxAutoUpdate) return false;
      final rates = fx.ratesToCny;
      if (fxOrigin == FxRateOrigin.manual && rates.isNotEmpty) return false;
      final last = fxLastSyncedAt;
      if (rates.length >= Money.currencies.length - 1 &&
          last != null &&
          clock().toUtc().difference(last) < const Duration(hours: 12)) {
        return false;
      }
    }
    final startRatesRev = _fxRatesRevision;
    final minDate =
        fxOrigin == FxRateOrigin.publicAuto && fx.ratesToCny.isNotEmpty
        ? fx.rateDate
        : null;
    _setFxState(FxSyncState.syncing);
    notifyListeners();
    try {
      FxFetchResult? result;
      Object? fetchError;
      try {
        result = await source.fetchLatest(today: today, minDate: minDate);
      } catch (error) {
        fetchError = error;
      }
      // Check both success and failure after pending mutations have published.
      // Do not yield between the last gate check and starting the write.
      while (!_disposed && _mutationDone != null) {
        await _mutationDone!.future;
      }
      if (_obsoleteRequest(startRatesRev, manual: manual)) {
        _setFxState(_cachedState);
        return false;
      }
      if (result == null) {
        return _failFx(
          fx.ratesToCny.isEmpty
              ? FxSyncFailureKind.networkNoCache
              : FxSyncFailureKind.networkKeptCache,
          fetchError!,
        );
      }
      if (minDate != null && result.rateDate.compareTo(minDate) < 0) {
        return _failFx(
          FxSyncFailureKind.staleMirror,
          'Older quote: ${result.rateDate} < $minDate',
        );
      }
      try {
        await _writeFx(
          FxSettings(
            displayCurrency: fx.displayCurrency,
            ratesToCny: result.ratesToCny,
            rateDate: result.rateDate,
          ),
          origin: FxRateOrigin.publicAuto,
          syncedAt: clock().toUtc(),
          host: result.sourceHost,
        );
      } catch (error) {
        return _failFx(FxSyncFailureKind.saveFailed, error);
      }
      if (refreshFailed) {
        return _failFx(
          FxSyncFailureKind.reloadFailed,
          'Could not reload saved rates',
        );
      }
      _setFxState(FxSyncState.ready);
      return true;
    } finally {
      if (!_disposed) notifyListeners();
    }
  }
}
