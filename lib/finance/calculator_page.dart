import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/ui/ui.dart';
import '../core/value_types.dart';
import '../l10n/locale_preference.dart';
import '../l10n/generated/app_localizations.dart';
import '../servers/ledger_controller.dart';
import '../servers/server_picker.dart';
import '../servers/server_record.dart';
import 'calculation_result_page.dart' show QuoteMode;
import 'calculation_share.dart';
import 'finance_math.dart';
import 'finance_models.dart';
import 'finance_widgets.dart';

/// Standalone route wrapper for the live single-page residual value calculator.
class CalculatorPage extends StatelessWidget {
  const CalculatorPage({super.key, required this.controller, this.server});
  final LedgerController controller;
  final ServerRecord? server;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppScaffold(
      title: l10n.remainingValueCalculator,
      largeTitle: false,
      actions: [
        AppHelpButton(
          title: l10n.financeAlgorithmTitle,
          items: [
            l10n.financeEstimatedOnly,
            l10n.financeAlgorithmNote,
            l10n.financeEstimateNoWrite,
          ],
        ),
      ],
      children: [LiveCalculatorBody(controller: controller, server: server)],
    );
  }
}

/// Live, zero-button single-page Residual Value & Transfer Quote calculator.
/// Embeds directly in Ledger's Valuation tab as well as [CalculatorPage].
class LiveCalculatorBody extends StatefulWidget {
  const LiveCalculatorBody({super.key, required this.controller, this.server});
  final LedgerController controller;
  final ServerRecord? server;
  @override
  State<LiveCalculatorBody> createState() => _LiveCalculatorBodyState();
}

class _LiveCalculatorBodyState extends State<LiveCalculatorBody> {
  late final TextEditingController price, start, asOf, due;
  final offer = TextEditingController();
  final premiumAmount = TextEditingController();
  final premiumPercent = TextEditingController();
  final fee = TextEditingController(text: '0');

  late String currency;
  late String feeCurrency;
  late String _quoteDisplayCurrency;
  String? _quoteClearedFromCurrency;
  bool _clearingQuoteDraft = false;
  late int cycle;
  late bool dueAuto;
  List<ServicePeriod>? referencedPeriods;
  String? sourceName, sourceId;
  bool rebuilt = false;

  bool _moreDatesExpanded = false;
  bool _transferExpanded = false;
  QuoteMode quoteMode = QuoteMode.offer;
  bool discount = false;
  FeePayer payer = FeePayer.buyer;

  @override
  void initState() {
    super.initState();
    final today = widget.controller.today;
    price = TextEditingController()..addListener(_liveUpdate);
    start = TextEditingController(text: today.toString())
      ..addListener(_liveUpdate);
    asOf = TextEditingController(text: today.toString())
      ..addListener(_liveUpdate);
    due = TextEditingController(text: today.addMonths(12).toString())
      ..addListener(_liveUpdate);
    offer.addListener(_onQuoteAmountEdited);
    premiumAmount.addListener(_onQuoteAmountEdited);
    premiumPercent.addListener(_liveUpdate);
    fee.addListener(_liveUpdate);

    currency = 'USD';
    _quoteDisplayCurrency = widget.controller.fx.displayCurrency;
    feeCurrency = _quoteDisplayCurrency;
    cycle = 12;
    dueAuto = true;
    widget.controller.addListener(_onControllerChanged);
    if (widget.server != null) {
      final current = widget.controller.byId(widget.server!.id);
      if (current != null &&
          !current.archived &&
          current.billing == BillingKind.prepaid) {
        _applyServer(
          current,
          periods: List<ServicePeriod>.unmodifiable(
            widget.controller.periodsFor(current.id),
          ),
        );
      } else {
        _applyServer(widget.server!, periods: null);
      }
    }
  }

  @override
  void didUpdateWidget(LiveCalculatorBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _onControllerChanged();
    }
  }

  void _onControllerChanged() {
    final next = widget.controller.fx.displayCurrency;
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
        _quoteClearedFromCurrency = prev;
      } else {
        _quoteClearedFromCurrency = null;
      }
    }
    if (mounted) setState(() {});
  }

  void _onQuoteAmountEdited() {
    if (!_clearingQuoteDraft &&
        (offer.text.trim().isNotEmpty ||
            premiumAmount.text.trim().isNotEmpty)) {
      _quoteClearedFromCurrency = null;
    }
    _liveUpdate();
  }

  void _liveUpdate() {
    if (mounted) setState(() {});
  }

  void _applyServer(ServerRecord s, {required List<ServicePeriod>? periods}) {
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
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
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

  void _dropReference() {
    if (referencedPeriods != null) {
      referencedPeriods = null;
      rebuilt = true;
    }
  }

  bool _applyAutoDue() {
    final s = LedgerDate.tryParse(start.text.trim());
    if (s == null || !dueAuto) return false;
    final derived = s.addMonths(cycle).toString();
    if (due.text == derived) return false;
    due.text = derived;
    _dropReference();
    return true;
  }

  Future<void> _chooseReference() async {
    final l10n = context.l10n;
    final prepaid = widget.controller.active
        .where((s) => s.billing == BillingKind.prepaid)
        .toList();
    if (prepaid.isEmpty) {
      showAppToast(context, l10n.financeNoPrepaid);
      return;
    }
    final id = await showServerPicker(
      context,
      title: l10n.financeReferenceTitle,
      selected: referencedPeriods == null ? null : sourceId,
      servers: prepaid,
      footnote: l10n.financeReferenceNote,
      serverKey: (s) => ValueKey('calc-reference-${s.id}'),
      serverSubtitle: (s) => l10n.financeReferenceServerSubtitle(
        s.billingLabelFor(l10n),
        s.dueDate?.toString() ?? l10n.financeUnknown,
      ),
    );
    if (id == null || !mounted) return;
    final current = widget.controller.byId(id);
    if (current == null ||
        current.archived ||
        current.billing != BillingKind.prepaid) {
      showAppToast(context, l10n.serverRecordUnavailable);
      return;
    }
    final periods = List<ServicePeriod>.unmodifiable(
      widget.controller.periodsFor(current.id),
    );
    setState(() => _applyServer(current, periods: periods));
  }

  Future<void> _chooseCurrency(bool forFee) async {
    final picked = await showAppPicker<String>(
      context,
      title: forFee
          ? context.l10n.financeFeeCurrency
          : context.l10n.financeOriginalCurrency,
      selected: forFee ? feeCurrency : currency,
      options: [
        for (final code in Money.currencies)
          AppPickerOption(
            value: code,
            title: '$code · ${currencySymbol(code)}',
          ),
      ],
    );
    if (picked != null && mounted) {
      setState(() {
        if (forFee) {
          feeCurrency = picked;
        } else {
          currency = picked;
        }
      });
    }
  }

  Future<void> _chooseCycle() async {
    final picked = await showAppPicker<int>(
      context,
      title: context.l10n.financeCycle,
      selected: cycle,
      options: [
        for (final c in [1, 3, 6, 12, 24, 36])
          AppPickerOption(
            key: ValueKey('calc-cycle-option-$c'),
            value: c,
            title: context.l10n.financeEveryMonths(c),
          ),
      ],
    );
    if (picked != null && picked != cycle && mounted) {
      setState(() {
        cycle = picked;
        _dropReference();
        _applyAutoDue();
      });
    }
  }

  Future<void> _pickDate(
    TextEditingController field,
    String title,
    LedgerDate fallback,
    void Function(String) apply, {
    bool allowUnknown = false,
  }) async {
    final picked = await showAppDateSheet(
      context,
      title: title,
      initial: LedgerDate.tryParse(field.text.trim()) ?? fallback,
      allowUnknown: allowUnknown,
    );
    if (picked != null && mounted) setState(() => apply(picked));
  }

  Future<void> _choosePayer() async {
    final picked = await showAppPicker<FeePayer>(
      context,
      title: context.l10n.financeFeePayer,
      selected: payer,
      options: [
        for (final item in FeePayer.values)
          AppPickerOption(value: item, title: _payerLabel(item)),
      ],
    );
    if (picked != null && mounted) setState(() => payer = picked);
  }

  String _payerLabel(FeePayer p) => switch (p) {
    FeePayer.buyer => context.l10n.financeBuyerPays,
    FeePayer.seller => context.l10n.financeSellerPays,
    FeePayer.split => context.l10n.financeSplitFee,
  };

  /// Live computation without requiring any button tap.
  ({Valuation valuation, Money renewal, LedgerDate asOf, LedgerDate due})?
  _computeValuation() {
    final minor = Money.parseMinor(price.text);
    final asOfDate = LedgerDate.tryParse(asOf.text.trim());
    final dueDate = LedgerDate.tryParse(due.text.trim());
    if (minor == null || asOfDate == null || dueDate == null) return null;
    final renewal = Money(currency, minor);
    try {
      final periods =
          referencedPeriods ?? calculatorPeriods(asOfDate, dueDate, cycle);
      final valuation = valueOfPeriods(
        renewal: renewal,
        periods: periods,
        asOf: asOfDate,
      );
      if (valuation == null) return null;
      return (
        valuation: valuation,
        renewal: renewal,
        asOf: asOfDate,
        due: dueDate,
      );
    } catch (_) {
      return null;
    }
  }

  QuoteResult? _computeQuote(Valuation v, FxSettings fx) {
    final feeMinor = Money.parseMinor(fee.text.trim().isEmpty ? '0' : fee.text);
    if (feeMinor == null) return null;
    final feeMoney = Money(feeCurrency, feeMinor);
    switch (quoteMode) {
      case QuoteMode.offer:
        final offerMinor = Money.parseMinor(offer.text);
        if (offerMinor == null) return null;
        return calculateQuote(
          offer: Money(fx.displayCurrency, offerMinor),
          fee: feeMoney,
          payer: payer,
          reference: v.amount,
          fx: fx,
        );
      case QuoteMode.premium:
        final premMinor = Money.parseMinor(premiumAmount.text);
        if (premMinor == null) return null;
        final m = BigInt.from(premMinor);
        return calculateQuote(
          premiumMinor: discount ? -m : m,
          fee: feeMoney,
          payer: payer,
          reference: v.amount,
          fx: fx,
        );
      case QuoteMode.percent:
        final pct = parseQuotePercent(premiumPercent.text);
        if (pct == null) return null;
        return calculateQuote(
          premiumPercent: discount ? Rational.zero - pct : pct,
          fee: feeMoney,
          payer: payer,
          reference: v.amount,
          fx: fx,
        );
    }
  }

  CalculationShareData _buildShareData(
    ({Valuation valuation, Money renewal, LedgerDate asOf, LedgerDate due}) live,
  ) {
    final l10n = context.l10n;
    final fx = widget.controller.fx;
    final v = live.valuation;
    final rate = fx.convert(Rational.of(100), live.renewal.currency);
    return CalculationShareData(
      localizations: l10n,
      amount: v.amount.formatted,
      currency: live.renewal.currency,
      converted: convertedAmountOrNull(v.amount, fx, l10n: l10n) ?? '',
      asOf: live.asOf,
      start: v.activePeriod.start,
      end: v.activePeriod.end,
      due: live.due,
      ratio: v.ratio.toDouble(),
      activeRemaining: v.activeRemaining,
      days: v.days,
      remaining: v.remainingDays,
      renewal: l10n.financeRenewalValue(
        live.renewal.formatted,
        live.renewal.currency,
        cycle,
      ),
      daily:
          '${formatRational(v.dailyMinor, digits: 4)} ${live.renewal.currency}',
      futurePeriods: v.futurePeriods,
      fx: rate == null
          ? l10n.financeReferenceRateMissing
          : '1 ${live.renewal.currency} = ${formatRational(rate, digits: 8)} ${fx.displayCurrency}',
      fxSource: fxExportSourceText(
        l10n,
        fx,
        widget.controller.fxOrigin,
      ),
      periodBasis: referencedPeriods != null
          ? l10n.financeKnownPeriodsBasis(v.inferred ? 'yes' : 'no')
          : l10n.financeIndependentBasis,
    );
  }

  Future<void> _copyResult(CalculationShareData data) async {
    HapticFeedback.lightImpact();
    await Clipboard.setData(ClipboardData(text: data.plainText));
    if (mounted) showAppToast(context, context.l10n.financeCopied);
  }

  void _openSharePng(CalculationShareData data) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => CalculationPreview(data: data)),
    );
  }

  String _valuationHint(AppLocalizations l10n) {
    final rawPrice = price.text.trim();
    if (rawPrice.isEmpty) return l10n.v2CalcHintEnterPrice;
    if (Money.parseMinor(rawPrice) == null) return l10n.financeAmountError;
    final asOfDate = LedgerDate.tryParse(asOf.text.trim());
    if (asOfDate == null) return l10n.financeValuationDateError;
    final dueDate = LedgerDate.tryParse(due.text.trim());
    if (dueDate == null) return l10n.financeDueError;
    if (asOfDate.daysUntil(dueDate).abs() > 36600) {
      return l10n.financeDateRangeError;
    }
    if (referencedPeriods != null) {
      return l10n.financeMissingPeriodsError;
    }
    return l10n.financeDateRangeError;
  }

  String? _quoteProblem(Valuation v, FxSettings fx, AppLocalizations l10n) {
    final rawFee = fee.text.trim();
    if (rawFee.isNotEmpty && Money.parseMinor(rawFee) == null) {
      return l10n.financeQuoteFeeError;
    }
    final String activeRaw;
    switch (quoteMode) {
      case QuoteMode.offer:
        activeRaw = offer.text.trim();
        if (activeRaw.isEmpty) return null;
        if (Money.parseMinor(activeRaw) == null) {
          return l10n.financeQuoteAmountError;
        }
      case QuoteMode.premium:
        activeRaw = premiumAmount.text.trim();
        if (activeRaw.isEmpty) return null;
        if (Money.parseMinor(activeRaw) == null) {
          return l10n.financeQuoteAmountError;
        }
      case QuoteMode.percent:
        activeRaw = premiumPercent.text.trim();
        if (activeRaw.isEmpty) return null;
        if (parseQuotePercent(activeRaw) == null) {
          return l10n.r3FinanceQuotePercentError;
        }
    }
    if (_computeQuote(v, fx) != null) return null;
    if (fx.convert(Rational.of(1), v.amount.currency) == null ||
        fx.convert(Rational.of(1), feeCurrency) == null) {
      return l10n.financeQuoteFxError;
    }
    return l10n.r3FinanceQuoteRangeError;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    final fx = widget.controller.fx;
    final live = _computeValuation();
    final quote = live == null ? null : _computeQuote(live.valuation, fx);
    final quoteError = live == null
        ? null
        : _quoteProblem(live.valuation, fx, l10n);
    final converted = live == null
        ? null
        : convertedAmountOrNull(live.valuation.amount, fx, l10n: l10n);

    final startLabel = referencedPeriods == null
        ? l10n.r22CostStart
        : l10n.r6CalcServiceStart;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSection(
          topSpacing: 8,
          footer: referencedPeriods != null
              ? l10n.financeReferenceBasis(sourceName ?? '')
              : rebuilt
              ? l10n.financeIndependentRebuilt
              : null,
          children: [
            AppRow(
              key: const ValueKey('calc-reference'),
              leading: const AppIconSquare(
                icon: Icons.dns_outlined,
                color: AppTints.accent,
              ),
              title: l10n.financeReferenceServer,
              value: referencedPeriods != null ? sourceName : null,
              chevron: true,
              onTap: _chooseReference,
            ),
          ],
        ),
        const SizedBox(height: 10),
        AppHeroCard(
          key: const ValueKey('calc-live-hero'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    l10n.v2CalcLiveTitle,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: p.heroMuted,
                    ),
                  ),
                  if (sourceName != null && referencedPeriods != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: p.heroSurface,
                        borderRadius: AppRadius.pillShape,
                      ),
                      child: Text(
                        sourceName!,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.heroFg,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (live == null)
                Text(
                  _valuationHint(l10n),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: p.heroMuted,
                  ),
                )
              else ...[
                Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      live.valuation.amount.formatted,
                      key: const ValueKey('calc-live-amount'),
                      style: TextStyle(
                        fontSize: 34,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: p.heroFg,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    Text(
                      live.renewal.currency,
                      style: TextStyle(fontSize: 14, color: p.heroMuted),
                    ),
                    if (converted != null && converted.isNotEmpty)
                      Text(
                        converted,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.heroAccent,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                AppProgressBar(
                  value: live.valuation.ratio.toDouble().clamp(0.0, 1.0),
                  tone: AppTone.blue,
                ),
                const SizedBox(height: 12),
                AppMetricStrip(
                  onGradient: true,
                  metrics: [
                    AppMetric(
                      label: l10n.r2DetailMetricDays,
                      value: l10n.financeDaysValue(live.valuation.remainingDays),
                    ),
                    AppMetric(
                      label: l10n.r2DetailMetricDaily,
                      value:
                          '${currencySymbol(live.renewal.currency)}${formatRational(live.valuation.dailyMinor, digits: 4)}',
                    ),
                    AppMetric(
                      label: l10n.financeCycle,
                      value: l10n.financeEveryMonths(cycle),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, box) {
                    final scale = MediaQuery.textScalerOf(context).scale(1);
                    final stack = scale > 1.35 || box.maxWidth < 280 * scale;
                    Widget heroAction({
                      required Key key,
                      required Color bg,
                      required Color fg,
                      required IconData icon,
                      required String label,
                      required VoidCallback onTap,
                    }) => Semantics(
                      button: true,
                      child: Material(
                        color: bg,
                        borderRadius: BorderRadius.circular(11),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: key,
                          onTap: onTap,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(icon, size: 16, color: fg),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    label,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: fg,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                    final copyBtn = heroAction(
                      key: const ValueKey('calc-copy-result'),
                      bg: p.heroSurface,
                      fg: p.heroFg,
                      icon: Icons.copy_rounded,
                      label: l10n.v2Copy,
                      onTap: () => _copyResult(_buildShareData(live)),
                    );
                    final shareBtn = heroAction(
                      key: const ValueKey('calc-share-png'),
                      bg: p.primary,
                      fg: p.onPrimary,
                      icon: Icons.image_outlined,
                      label: l10n.financePreviewPng,
                      onTap: () => _openSharePng(_buildShareData(live)),
                    );
                    if (stack) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          copyBtn,
                          const SizedBox(height: 8),
                          shareBtn,
                        ],
                      );
                    }
                    return IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: copyBtn),
                          const SizedBox(width: 8),
                          Expanded(child: shareBtn),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
        AppSection(
          topSpacing: 12,
          children: [
            AppFieldBox(
              fieldKey: const ValueKey('calc-price'),
              label: l10n.financeRenewalAmount,
              controller: price,
              hint: '0.00',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              suffix: TextButton(
                key: ValueKey('calc-currency-$currency'),
                onPressed: () => _chooseCurrency(false),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      currency,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: p.primary,
                      ),
                    ),
                    const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                  ],
                ),
              ),
            ),
            AppFormRow.pick(
              key: ValueKey('calc-cycle-$cycle'),
              label: l10n.financeCycle,
              value: l10n.financeEveryMonths(cycle),
              onTap: _chooseCycle,
            ),
            FinanceDateRow(
              key: const ValueKey('calc-due'),
              controller: due,
              label: l10n.financeServiceDue,
              onTap: () {
                final from = LedgerDate.tryParse(start.text.trim());
                _pickDate(
                  due,
                  l10n.financeServiceDue,
                  from?.addMonths(cycle) ?? widget.controller.today,
                  (result) {
                    if (result != due.text) _dropReference();
                    due.text = result;
                    dueAuto =
                        result.isEmpty ||
                        (from != null &&
                            from.addMonths(cycle).toString() == result);
                  },
                );
              },
            ),
            AppRow(
              key: const ValueKey('calc-more-dates-toggle'),
              title: l10n.v2CalcMoreDates,
              trailing: AppDisclosureIcon(expanded: _moreDatesExpanded),
              onTap: () =>
                  setState(() => _moreDatesExpanded = !_moreDatesExpanded),
            ),
            if (_moreDatesExpanded) ...[
              FinanceDateRow(
                key: const ValueKey('calc-start'),
                controller: start,
                label: startLabel,
                onTap: () => _pickDate(
                  start,
                  startLabel,
                  widget.controller.today,
                  (result) {
                    start.text = result;
                    if (due.text.isEmpty) dueAuto = true;
                    _applyAutoDue();
                  },
                  allowUnknown: true,
                ),
              ),
              FinanceDateRow(
                key: const ValueKey('calc-asof'),
                controller: asOf,
                label: l10n.financeValuationDate,
                onTap: () => _pickDate(
                  asOf,
                  l10n.financeValuationDate,
                  widget.controller.today,
                  (result) => asOf.text = result,
                ),
              ),
            ],
          ],
        ),
        AppSection(
          children: [
            AppRow(
              key: const ValueKey('calc-transfer-toggle'),
              leading: const AppIconSquare(
                icon: Icons.swap_horiz_rounded,
                color: AppTints.indigo,
              ),
              title: l10n.v2CalcTransferExpand,
              trailing: AppDisclosureIcon(expanded: _transferExpanded),
              onTap: () =>
                  setState(() => _transferExpanded = !_transferExpanded),
            ),
            if (_transferExpanded) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                child: AppSegmented<QuoteMode>(
                  key: const ValueKey('quote-mode'),
                  margin: EdgeInsets.zero,
                  compact: true,
                  options: {
                    QuoteMode.offer: l10n.r3FinanceQuoteModeOffer,
                    QuoteMode.premium: l10n.r3FinanceQuoteModePremium,
                    QuoteMode.percent: l10n.r3FinanceQuoteModePercent,
                  },
                  value: quoteMode,
                  onChanged: (v) => setState(() => quoteMode = v),
                ),
              ),
              if (quoteMode != QuoteMode.offer)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                  child: AppSegmented<bool>(
                    key: const ValueKey('quote-direction'),
                    margin: EdgeInsets.zero,
                    compact: true,
                    options: {
                      false: l10n.r3FinanceQuotePremium,
                      true: l10n.r3FinanceQuoteDiscount,
                    },
                    value: discount,
                    onChanged: (v) => setState(() => discount = v),
                  ),
                ),
              if (quoteMode == QuoteMode.offer)
                AppFieldBox(
                  fieldKey: const ValueKey('quote-offer'),
                  label: l10n.financeSellerQuote(fx.displayCurrency),
                  controller: offer,
                  hint: '0.00',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                )
              else if (quoteMode == QuoteMode.premium)
                AppFieldBox(
                  fieldKey: const ValueKey('quote-premium'),
                  label: l10n.r3FinanceQuotePremiumField(fx.displayCurrency),
                  controller: premiumAmount,
                  hint: '0.00',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                )
              else
                AppFieldBox(
                  fieldKey: const ValueKey('quote-percent'),
                  label: l10n.r3FinanceQuotePercentField,
                  controller: premiumPercent,
                  hint: '10',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              AppFieldBox(
                fieldKey: const ValueKey('quote-fee'),
                label: l10n.financeTransferFee,
                controller: fee,
                hint: '0',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                suffix: TextButton(
                  key: const ValueKey('quote-fee-currency'),
                  onPressed: () => _chooseCurrency(true),
                  child: Text(
                    feeCurrency,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: p.primary,
                    ),
                  ),
                ),
              ),
              AppFormRow.pick(
                key: const ValueKey('quote-payer'),
                label: l10n.financeFeePayer,
                value: _payerLabel(payer),
                onTap: _choosePayer,
              ),
            ],
          ],
        ),
        if (_transferExpanded &&
            _quoteClearedFromCurrency != null &&
            quoteMode != QuoteMode.percent)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: AppBanner(
              key: const ValueKey('quote-currency-reset'),
              tone: AppTone.amber,
              icon: Icons.info_outline_rounded,
              text: l10n.v2CalcQuoteCurrencyReset(
                _quoteClearedFromCurrency!,
                fx.displayCurrency,
              ),
            ),
          ),
        if (_transferExpanded && quoteError != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: AppBanner(
              key: const ValueKey('quote-error'),
              tone: AppTone.amber,
              icon: Icons.warning_amber_rounded,
              text: quoteError,
            ),
          ),
        if (_transferExpanded && quote != null)
          AppSection(
            key: const ValueKey('quote-settlement'),
            header: '${l10n.r3FinanceQuoteSettlement} · ${quote.currency}',
            children: [
              AppKeyValueRow(
                label: l10n.r3FinanceQuoteRef,
                value: quote.reference,
              ),
              AppKeyValueRow(
                label: quote.isDiscount
                    ? l10n.r3FinanceQuoteDiscount
                    : l10n.r3FinanceQuotePremium,
                value:
                    '${quote.isDiscount || quote.premiumMinor == BigInt.zero ? quote.premium : '+${quote.premium}'}'
                    '${quote.premiumPercent == null ? '' : ' · ${quote.isDiscount || quote.premiumMinor == BigInt.zero ? '' : '+'}${quote.premiumPercent}%'}',
              ),
              AppKeyValueRow(
                label: l10n.r3FinanceQuoteDeal,
                value: quote.offer,
              ),
              AppKeyValueRow(
                label: l10n.financeBuyerSellerFee,
                value: '${quote.buyerFee} / ${quote.sellerFee}',
              ),
              AppKeyValueRow(
                label: l10n.financeBuyerEstimate,
                value: quote.buyerTotal,
              ),
              AppKeyValueRow(
                label: l10n.financeSellerEstimate,
                value: quote.sellerNet,
              ),
            ],
          ),
        const SizedBox(height: 16),
      ],
    );
  }
}
