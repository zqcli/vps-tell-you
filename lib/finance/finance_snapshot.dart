import '../core/value_types.dart';
import '../l10n/generated/app_localizations.dart';
import '../servers/ledger_controller.dart';
import '../servers/server_record.dart';
import 'finance_math.dart';
import 'finance_models.dart';

/// Look-back window of the payment list, counted in days including today
/// (a "month" is the same 30-day window as the Costs entry).
enum PaymentPeriod {
  week(7),
  month(30),
  quarter(90),
  halfYear(180),
  year(365),
  all(null);

  const PaymentPeriod(this.days);
  final int? days;

  String label(AppLocalizations l10n) => switch (this) {
    week => l10n.r3FinancePeriodWeek,
    month => l10n.r3FinancePeriodMonth,
    quarter => l10n.r3FinancePeriodQuarter,
    halfYear => l10n.r3FinancePeriodHalfYear,
    year => l10n.r3FinancePeriodYear,
    all => l10n.r3FinancePeriodAll,
  };
}

/// Shared date-window predicate used by both the Ledger Payments tab and
/// [PaymentListPage]: excludes future-dated entries and keeps `[0, days)`.
bool paymentInPeriod(
  PaymentRecord payment,
  PaymentPeriod period,
  LedgerDate today,
) {
  final age = payment.paidDate.daysUntil(today);
  if (age < 0) return false;
  final days = period.days;
  return days == null || age < days;
}

/// One slice of the monthly distribution (a provider or a group).
class FinanceSlice {
  const FinanceSlice(this.key, this.servers, this.total);
  final String key;
  final List<ServerRecord> servers;
  final FinanceTotal total;
}

/// Cached filtered payment rows and active total for one scope/filter tuple.
class PaymentProjection {
  const PaymentProjection({required this.rows, required this.total});
  final List<PaymentRecord> rows;
  final FinanceTotal total;

  /// Number of non-voided payments included in [total] (regardless of FX).
  int get validCount => total.total;
}

/// Every figure the Costs pages show for one scope, computed lazily and at
/// most once per ledger revision. The controller also notifies for reminders,
/// the busy flag and the provider directory; none of those
/// change a figure, so the pages rebuild from this cache instead of
/// re-aggregating thousands of periods and payments.
class FinanceScope {
  FinanceScope._(this._data, this.groupId);

  /// The cached scope of [groupId] (null = all groups, '' = ungrouped).
  static FinanceScope of(LedgerController c, String? groupId) {
    final cached = _caches[c];
    final today = c.today;
    final data =
        cached != null &&
            identical(cached.records, c.records) &&
            identical(cached.periods, c.periods) &&
            identical(cached.payments, c.payments) &&
            identical(cached.fx, c.fx) &&
            cached.today == today
        ? cached
        : _caches[c] = _LedgerData(c, today);
    return data.scopes[groupId] ??= FinanceScope._(data, groupId);
  }

  static final _caches = Expando<_LedgerData>('FinanceScope');

  final _LedgerData _data;
  final String? groupId;
  FxSettings get _fx => _data.fx;
  LedgerDate get _today => _data.today;

  /// Active servers of the scope.
  late final List<ServerRecord> records = [
    for (final s in _data.records)
      if (!s.archived && (groupId == null || (s.groupId ?? '') == groupId)) s,
  ];

  /// [records] of one provider group key, or all of them.
  List<ServerRecord> servers({String? vendor}) => vendor == null
      ? records
      : [
          for (final s in records)
            if (_data.providerKey(s) == vendor) s,
        ];

  /// What is left of [s]'s paid terms (not applicable for metered billing).
  FinanceAmount remaining(ServerRecord s) =>
      _remaining[s.id] ??= s.billing == BillingKind.metered
      ? FinanceAmount.notApplicable(s.currency)
      : serverValuation(s, _data.periodsOf(s.id), _today)?.amount ??
            FinanceAmount.unknown(s.currency);
  late final _remaining = <String, FinanceAmount>{};

  // Review the date first, even when the renewal price is also missing.
  bool _dueForReview(ServerRecord s) =>
      s.billing == BillingKind.prepaid &&
      s.dueDate != null &&
      s.dueDate!.compareTo(_today) <= 0;

  late final List<ServerRecord> dueForReview = records
      .where(_dueForReview)
      .toList(growable: false);

  late final List<ServerRecord> incomplete = records
      .where((s) => !_dueForReview(s) && !monthlyAmount(s, _today).known)
      .toList(growable: false);

  late final List<ServerRecord> expired = dueForReview
      .where((s) => s.dueDate != _today)
      .toList(growable: false);

  late final bool includesMetered = records.any(
    (s) =>
        s.billing == BillingKind.metered &&
        s.money != null &&
        _fx.convert(Rational.of(s.amountMinor!), s.currency) != null,
  );

  late final FinanceTotal monthly = _monthlyOf(records);

  late final FinanceTotal value = aggregateAmounts(records.map(remaining), _fx);

  /// Renewals due within the next 30 days.
  late final List<RenewalEvent> events = renewalEvents(
    records,
    _today,
    _today.addDays(30),
  );

  /// Records for which it is unknown whether a renewal belongs in a forecast.
  late final bool renewalEligibilityUnknown = records.any(
    (s) =>
        s.billing == BillingKind.unknown ||
        (s.billing == BillingKind.prepaid && s.dueDate == null),
  );
  late final FinanceTotal renewals = aggregateAmounts(
    events.map((e) => e.amount),
    _fx,
  );

  late final List<PaymentRecord> payments = recentPayments(
    _data.payments,
    _today,
    records: _data.records,
    groupId: groupId,
  );
  late final FinanceTotal paid = aggregateAmounts(
    payments.map((p) => FinanceAmount.money(p.amount)),
    _fx,
  );

  late final List<ForecastMonth> forecast = sixMonthForecast(
    records,
    _today,
    _fx,
  );

  /// Six-month forecast events indexed by calendar date, cached per revision.
  late final Map<LedgerDate, List<RenewalEvent>> forecastEventsByDay = () {
    final map = <LedgerDate, List<RenewalEvent>>{};
    for (final m in forecast) {
      for (final event in m.events) {
        (map[event.date] ??= []).add(event);
      }
    }
    return {
      for (final entry in map.entries)
        entry.key: List<RenewalEvent>.unmodifiable(entry.value),
    };
  }();

  final _paymentProjections = <(String?, int?, bool), PaymentProjection>{};

  /// Filtered, newest-first payments and active total for this scope.
  /// Cached per ledger revision and filter combination for reuse across the
  /// Ledger Payments tab and full [PaymentListPage].
  PaymentProjection projectPayments({
    String? serverId,
    required PaymentPeriod period,
    required bool showVoided,
  }) {
    final key = (serverId, period.days, showVoided);
    return _paymentProjections[key] ??= () {
      final allowed = groupId == null
          ? null
          : {
              for (final s in _data.records)
                if ((s.groupId ?? '') == groupId) s.id,
            };
      final rows = _data.payments.where((p) {
        if (!showVoided && p.voided) return false;
        if (serverId != null && p.serverId != serverId) return false;
        if (allowed != null &&
            (p.serverId == null || !allowed.contains(p.serverId))) {
          return false;
        }
        return paymentInPeriod(p, period, _today);
      }).toList()..sort((a, b) => b.paidDate.compareTo(a.paidDate));
      return PaymentProjection(
        rows: List<PaymentRecord>.unmodifiable(rows),
        total: aggregateAmounts(
          rows
              .where((p) => !p.voided)
              .map((p) => FinanceAmount.money(p.amount)),
          _fx,
        ),
      );
    }();
  }

  /// Monthly distribution, largest first.
  List<FinanceSlice> slices({required bool byVendor}) =>
      byVendor ? _byVendor : _byGroup;
  late final _byVendor = _slicesBy(_data.providerKey);
  late final _byGroup = _slicesBy((s) => s.groupId ?? '');

  List<FinanceSlice> _slicesBy(String Function(ServerRecord) keyOf) {
    final groups = <String, List<ServerRecord>>{};
    for (final s in records) {
      (groups[keyOf(s)] ??= []).add(s);
    }
    return [
      for (final e in groups.entries)
        FinanceSlice(e.key, e.value, _monthlyOf(e.value)),
    ]..sort((a, b) => b.total.convertedMinor.compareTo(a.total.convertedMinor));
  }

  FinanceTotal _monthlyOf(Iterable<ServerRecord> servers) =>
      aggregateAmounts(servers.map((s) => monthlyAmount(s, _today)), _fx);
}

/// The ledger inputs one cache generation was computed from.
class _LedgerData {
  _LedgerData(LedgerController c, this.today)
    : records = c.records,
      periods = c.periods,
      payments = c.payments,
      fx = c.fx,
      providerKey = c.providerGroupKey;

  final List<ServerRecord> records;
  final List<ServicePeriod> periods;
  final List<PaymentRecord> payments;
  final FxSettings fx;
  final LedgerDate today;
  final String Function(ServerRecord) providerKey;
  final scopes = <String?, FinanceScope>{};

  late final Map<String, List<ServicePeriod>> _periodsByServer = () {
    final map = <String, List<ServicePeriod>>{};
    for (final p in periods) {
      (map[p.serverId] ??= []).add(p);
    }
    return map;
  }();

  List<ServicePeriod> periodsOf(String serverId) =>
      _periodsByServer[serverId] ?? const [];
}
