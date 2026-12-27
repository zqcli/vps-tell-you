import 'package:flutter/widgets.dart';

import '../core/value_types.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/localized_message.dart';
import '../servers/ledger_controller.dart';
import '../servers/server_record.dart';
import 'calculation_result_page.dart' show QuoteMode;
import 'finance_math.dart';
import 'finance_models.dart';

typedef LiveValuation = ({
  Valuation valuation,
  Money renewal,
  LedgerDate asOf,
  LedgerDate due,
});

typedef ValuationEvaluation = ({
  LiveValuation? live,
  String Function(AppLocalizations)? problem,
});

typedef QuoteEvaluation = ({
  QuoteResult? quote,
  String Function(AppLocalizations)? error,
});

/// Persistent, self-contained draft state for the live residual value and
/// transfer quote calculator. Owned by [FinancePageState] inside the Ledger
/// tab (preserving inputs across sub-tab switches) and owned locally by a
/// standalone [CalculatorPage] route (released on pop).
class ValuationDraft extends ChangeNotifier {
  ValuationDraft(this._controller, {ServerRecord? initialServer})
    : _quoteDisplayCurrency = _controller.fx.displayCurrency,
      feeCurrency = _controller.fx.displayCurrency {
    final today = _controller.today;
    price = TextEditingController()..addListener(_notifyIfAlive);
    start = TextEditingController(text: today.toString())
      ..addListener(_notifyIfAlive);
    asOf = TextEditingController(text: today.toString())
      ..addListener(_notifyIfAlive);
    due = TextEditingController(text: today.addMonths(12).toString())
      ..addListener(_notifyIfAlive);
    offer = TextEditingController()..addListener(_onQuoteAmountEdited);
    premiumAmount = TextEditingController()..addListener(_onQuoteAmountEdited);
    premiumPercent = TextEditingController()..addListener(_notifyIfAlive);
    fee = TextEditingController(text: '0')..addListener(_notifyIfAlive);

    _controller.addListener(_onControllerChanged);
    if (initialServer != null) {
      final current = _controller.byId(initialServer.id);
      if (current != null &&
          !current.archived &&
          current.billing == BillingKind.prepaid) {
        applyServer(
          current,
          periods: List<ServicePeriod>.unmodifiable(
            _controller.periodsFor(current.id),
          ),
        );
      } else {
        applyServer(initialServer, periods: null);
      }
    }
  }

  LedgerController _controller;
  LedgerController get controller => _controller;

  late final TextEditingController price;
  late final TextEditingController start;
  late final TextEditingController asOf;
  late final TextEditingController due;
  late final TextEditingController offer;
  late final TextEditingController premiumAmount;
  late final TextEditingController premiumPercent;
  late final TextEditingController fee;

  String currency = 'USD';
  String feeCurrency;
  String _quoteDisplayCurrency;
  String? quoteClearedFromCurrency;
  bool _clearingQuoteDraft = false;
  int cycle = 12;
  bool dueAuto = true;
  List<ServicePeriod>? referencedPeriods;
  String? sourceName;
  String? sourceId;
  bool rebuilt = false;

  bool moreDatesExpanded = false;
  bool transferExpanded = false;
  QuoteMode quoteMode = QuoteMode.offer;
  bool discount = false;
  FeePayer payer = FeePayer.buyer;

  bool _disposed = false;

  void attachController(LedgerController next) {
    if (identical(_controller, next)) return;
    _controller.removeListener(_onControllerChanged);
    _controller = next;
    _controller.addListener(_onControllerChanged);
    _onControllerChanged();
  }

  void _notifyIfAlive() {
    if (!_disposed) notifyListeners();
  }

  void _onControllerChanged() {
    final next = _controller.fx.displayCurrency;
    if (next != _quoteDisplayCurrency) {
      final prev = _quoteDisplayCurrency;
      _quoteDisplayCurrency = next;
      final hadAmountDraft =
          offer.text.trim().isNotEmpty ||
          premiumAmount.text.trim().isNotEmpty;
      if (hadAmountDraft) {
        _clearingQuoteDraft = true;
        try {
          offer.clear();
          premiumAmount.clear();
        } finally {
          _clearingQuoteDraft = false;
        }
        quoteClearedFromCurrency = prev;
      } else {
        quoteClearedFromCurrency = null;
      }
    }
    _notifyIfAlive();
  }

  void _onQuoteAmountEdited() {
    if (!_clearingQuoteDraft &&
        (offer.text.trim().isNotEmpty ||
            premiumAmount.text.trim().isNotEmpty)) {
      quoteClearedFromCurrency = null;
    }
    _notifyIfAlive();
  }

  void applyServer(
    ServerRecord s, {
    required List<ServicePeriod>? periods,
  }) {
    price.text = s.money?.decimal ?? '';
    start.text = s.startDate?.toString() ?? '';
    due.text = s.dueDate?.toString() ?? '';
    currency = s.currency;
    cycle = s.cycleMonths;
    final from = s.startDate;
    dueAuto =
        s.dueDate == null ||
        (from != null && from.addMonths(cycle) == s.dueDate);
    referencedPeriods = periods;
    sourceName = periods == null ? null : s.name;
    sourceId = periods == null ? null : s.id;
    rebuilt = false;
    _notifyIfAlive();
  }

  void dropReference() {
    if (referencedPeriods != null) {
      referencedPeriods = null;
      rebuilt = true;
    }
  }

  bool applyAutoDue() {
    final s = LedgerDate.tryParse(start.text.trim());
    if (s == null || !dueAuto) return false;
    final derived = s.addMonths(cycle).toString();
    if (due.text == derived) return false;
    due.text = derived;
    dropReference();
    return true;
  }

  void setCurrency(String value, {required bool forFee}) {
    if (forFee) {
      feeCurrency = value;
    } else {
      currency = value;
    }
    _notifyIfAlive();
  }

  void setCycle(int value) {
    if (value == cycle) return;
    cycle = value;
    dropReference();
    applyAutoDue();
    _notifyIfAlive();
  }

  void setDueDate(String result) {
    final from = LedgerDate.tryParse(start.text.trim());
    if (result != due.text) dropReference();
    due.text = result;
    dueAuto =
        result.isEmpty ||
        (from != null && from.addMonths(cycle).toString() == result);
    _notifyIfAlive();
  }

  void setStartDate(String result) {
    start.text = result;
    if (due.text.isEmpty) dueAuto = true;
    applyAutoDue();
    _notifyIfAlive();
  }

  void setAsOfDate(String result) {
    asOf.text = result;
    _notifyIfAlive();
  }

  void toggleMoreDates() {
    moreDatesExpanded = !moreDatesExpanded;
    _notifyIfAlive();
  }

  void toggleTransfer() {
    transferExpanded = !transferExpanded;
    _notifyIfAlive();
  }

  void setQuoteMode(QuoteMode value) {
    quoteMode = value;
    _notifyIfAlive();
  }

  void setDiscount(bool value) {
    discount = value;
    _notifyIfAlive();
  }

  void setPayer(FeePayer value) {
    payer = value;
    _notifyIfAlive();
  }

  /// Single-pass valuation evaluation returning either a valid [LiveValuation]
  /// or the exact localized validation hint without hiding unexpected errors.
  ValuationEvaluation evaluateValuation() {
    final rawPrice = price.text.trim();
    if (rawPrice.isEmpty) {
      return (live: null, problem: (l10n) => l10n.v2CalcHintEnterPrice);
    }
    final minor = Money.parseMinor(rawPrice);
    if (minor == null) {
      return (live: null, problem: (l10n) => l10n.financeAmountError);
    }
    final asOfDate = LedgerDate.tryParse(asOf.text.trim());
    if (asOfDate == null) {
      return (live: null, problem: (l10n) => l10n.financeValuationDateError);
    }
    final dueDate = LedgerDate.tryParse(due.text.trim());
    if (dueDate == null) {
      return (live: null, problem: (l10n) => l10n.financeDueError);
    }
    if (asOfDate.daysUntil(dueDate).abs() > 36600) {
      return (live: null, problem: (l10n) => l10n.financeDateRangeError);
    }
    final List<ServicePeriod> periods;
    if (referencedPeriods != null) {
      periods = referencedPeriods!;
    } else {
      try {
        periods = calculatorPeriods(asOfDate, dueDate, cycle);
      } on LocalizedArgumentError catch (error) {
        return (live: null, problem: error.messageFor);
      }
    }
    if (periods.isEmpty) {
      return (
        live: null,
        problem: referencedPeriods != null
            ? (l10n) => l10n.financeMissingPeriodsError
            : (l10n) => l10n.financeDateRangeError,
      );
    }
    final renewal = Money(currency, minor);
    final valuation = valueOfPeriods(
      renewal: renewal,
      periods: periods,
      asOf: asOfDate,
    );
    if (valuation == null) {
      return (
        live: null,
        problem: referencedPeriods != null
            ? (l10n) => l10n.financeMissingPeriodsError
            : (l10n) => l10n.financeDateRangeError,
      );
    }
    return (
      live: (
        valuation: valuation,
        renewal: renewal,
        asOf: asOfDate,
        due: dueDate,
      ),
      problem: null,
    );
  }

  /// Single-pass transfer quote evaluation so [calculateQuote] runs at most
  /// once per build and distinguishes parse, FX and range failures cleanly.
  QuoteEvaluation evaluateQuote(Valuation v, FxSettings fx) {
    final rawFee = fee.text.trim();
    final feeMinor = Money.parseMinor(rawFee.isEmpty ? '0' : rawFee);
    if (feeMinor == null) {
      return (quote: null, error: (l10n) => l10n.financeQuoteFeeError);
    }
    final feeMoney = Money(feeCurrency, feeMinor);
    QuoteResult? result;
    switch (quoteMode) {
      case QuoteMode.offer:
        final raw = offer.text.trim();
        if (raw.isEmpty) return (quote: null, error: null);
        final offerMinor = Money.parseMinor(raw);
        if (offerMinor == null) {
          return (quote: null, error: (l10n) => l10n.financeQuoteAmountError);
        }
        result = calculateQuote(
          offer: Money(fx.displayCurrency, offerMinor),
          fee: feeMoney,
          payer: payer,
          reference: v.amount,
          fx: fx,
        );
      case QuoteMode.premium:
        final raw = premiumAmount.text.trim();
        if (raw.isEmpty) return (quote: null, error: null);
        final premMinor = Money.parseMinor(raw);
        if (premMinor == null) {
          return (quote: null, error: (l10n) => l10n.financeQuoteAmountError);
        }
        final m = BigInt.from(premMinor);
        result = calculateQuote(
          premiumMinor: discount ? -m : m,
          fee: feeMoney,
          payer: payer,
          reference: v.amount,
          fx: fx,
        );
      case QuoteMode.percent:
        final raw = premiumPercent.text.trim();
        if (raw.isEmpty) return (quote: null, error: null);
        final pct = parseQuotePercent(raw);
        if (pct == null) {
          return (
            quote: null,
            error: (l10n) => l10n.r3FinanceQuotePercentError,
          );
        }
        result = calculateQuote(
          premiumPercent: discount ? Rational.zero - pct : pct,
          fee: feeMoney,
          payer: payer,
          reference: v.amount,
          fx: fx,
        );
    }
    if (result != null) return (quote: result, error: null);
    final missingFx =
        fx.convert(Rational.of(1), v.amount.currency) == null ||
        fx.convert(Rational.of(1), feeCurrency) == null;
    return (
      quote: null,
      error: missingFx
          ? (l10n) => l10n.financeQuoteFxError
          : (l10n) => l10n.r3FinanceQuoteRangeError,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _controller.removeListener(_onControllerChanged);
    price.dispose();
    start.dispose();
    asOf.dispose();
    due.dispose();
    offer.dispose();
    premiumAmount.dispose();
    premiumPercent.dispose();
    fee.dispose();
    super.dispose();
  }
}
