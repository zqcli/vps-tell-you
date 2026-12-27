import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/ui/ui.dart';
import '../core/value_types.dart';
import '../l10n/locale_preference.dart';
import '../servers/ledger_controller.dart';
import '../servers/server_picker.dart';
import '../servers/server_record.dart';
import 'calculation_result_page.dart' show QuoteMode;
import 'calculation_share.dart';
import 'calculator_sections.dart';
import 'finance_models.dart';
import 'finance_widgets.dart';
import 'valuation_draft.dart';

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
/// Embeds directly in Ledger's Valuation tab (with an externally managed
/// [draft] that survives sub-tab switches) as well as [CalculatorPage].
class LiveCalculatorBody extends StatefulWidget {
  const LiveCalculatorBody({
    super.key,
    required this.controller,
    this.server,
    this.draft,
  });
  final LedgerController controller;
  final ServerRecord? server;
  final ValuationDraft? draft;
  @override
  State<LiveCalculatorBody> createState() => _LiveCalculatorBodyState();
}

class _LiveCalculatorBodyState extends State<LiveCalculatorBody> {
  ValuationDraft? _ownedDraft;

  ValuationDraft get _draft => widget.draft ?? _ownedDraft!;

  @override
  void initState() {
    super.initState();
    if (widget.draft == null) {
      _ownedDraft = ValuationDraft(
        widget.controller,
        initialServer: widget.server,
      );
    }
  }

  @override
  void didUpdateWidget(LiveCalculatorBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.draft == null && _ownedDraft == null) {
      _ownedDraft = ValuationDraft(
        widget.controller,
        initialServer: widget.server,
      );
    } else if (widget.draft != null && _ownedDraft != null) {
      _ownedDraft!.dispose();
      _ownedDraft = null;
    }
    _ownedDraft?.attachController(widget.controller);
  }

  @override
  void dispose() {
    _ownedDraft?.dispose();
    super.dispose();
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
      selected: _draft.referencedPeriods == null ? null : _draft.sourceId,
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
    _draft.applyServer(current, periods: periods);
  }

  Future<void> _chooseCurrency(bool forFee) async {
    final picked = await showCurrencyPicker(
      context,
      title: forFee
          ? context.l10n.financeFeeCurrency
          : context.l10n.financeOriginalCurrency,
      selected: forFee ? _draft.feeCurrency : _draft.currency,
    );
    if (picked != null && mounted) {
      _draft.setCurrency(picked, forFee: forFee);
    }
  }

  Future<void> _chooseCycle() async {
    final picked = await showAppPicker<int>(
      context,
      title: context.l10n.financeCycle,
      selected: _draft.cycle,
      options: [
        for (final c in [1, 3, 6, 12, 24, 36])
          AppPickerOption(
            key: ValueKey('calc-cycle-option-$c'),
            value: c,
            title: context.l10n.financeEveryMonths(c),
          ),
      ],
    );
    if (picked != null && mounted) _draft.setCycle(picked);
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
    if (picked != null && mounted) apply(picked);
  }

  Future<void> _choosePayer() async {
    final l10n = context.l10n;
    final picked = await showAppPicker<FeePayer>(
      context,
      title: l10n.financeFeePayer,
      selected: _draft.payer,
      options: [
        for (final item in FeePayer.values)
          AppPickerOption(value: item, title: quotePayerLabel(l10n, item)),
      ],
    );
    if (picked != null && mounted) _draft.setPayer(picked);
  }

  CalculationShareData _buildShareData(LiveValuation live) {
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
        _draft.cycle,
      ),
      daily:
          '${formatRational(v.dailyMinor, digits: 4)} ${live.renewal.currency}',
      futurePeriods: v.futurePeriods,
      fx: rate == null
          ? l10n.financeReferenceRateMissing
          : '1 ${live.renewal.currency} = ${formatRational(rate, digits: 8)} ${fx.displayCurrency}',
      fxSource: fxExportSourceText(l10n, fx, widget.controller.fxOrigin),
      periodBasis: _draft.referencedPeriods != null
          ? l10n.financeKnownPeriodsBasis(v.inferred ? 'yes' : 'no')
          : l10n.financeIndependentBasis,
    );
  }

  Future<void> _copyResult(LiveValuation live) async {
    HapticFeedback.lightImpact();
    await Clipboard.setData(ClipboardData(text: _buildShareData(live).plainText));
    if (mounted) showAppToast(context, context.l10n.financeCopied);
  }

  void _openSharePng(LiveValuation live) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => CalculationPreview(data: _buildShareData(live)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _draft,
    builder: (context, _) {
      final l10n = context.l10n;
      final fx = widget.controller.fx;
      final draft = _draft;
      final evaluation = draft.evaluateValuation();
      final live = evaluation.live;
      final quoteEval = live == null
          ? (quote: null, error: null)
          : draft.evaluateQuote(live.valuation, fx);
      final quoteError = quoteEval.error?.call(l10n);
      final startLabel = draft.referencedPeriods == null
          ? l10n.r22CostStart
          : l10n.r6CalcServiceStart;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSection(
            topSpacing: 8,
            footer: draft.referencedPeriods != null
                ? l10n.financeReferenceBasis(draft.sourceName ?? '')
                : draft.rebuilt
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
                value: draft.referencedPeriods != null ? draft.sourceName : null,
                chevron: true,
                onTap: _chooseReference,
              ),
            ],
          ),
          const SizedBox(height: 10),
          CalculatorHeroCard(
            draft: draft,
            evaluation: evaluation,
            fx: fx,
            onCopy: _copyResult,
            onSharePng: _openSharePng,
          ),
          CalculatorInputsSection(
            draft: draft,
            onChooseCurrency: () => _chooseCurrency(false),
            onChooseCycle: _chooseCycle,
            onPickDue: () {
              final from = LedgerDate.tryParse(draft.start.text.trim());
              _pickDate(
                draft.due,
                l10n.financeServiceDue,
                from?.addMonths(draft.cycle) ?? widget.controller.today,
                draft.setDueDate,
              );
            },
            onPickStart: () => _pickDate(
              draft.start,
              startLabel,
              widget.controller.today,
              draft.setStartDate,
              allowUnknown: true,
            ),
            onPickAsOf: () => _pickDate(
              draft.asOf,
              l10n.financeValuationDate,
              widget.controller.today,
              draft.setAsOfDate,
            ),
          ),
          CalculatorTransferSection(
            draft: draft,
            fx: fx,
            payerLabel: quotePayerLabel(l10n, draft.payer),
            onChooseFeeCurrency: () => _chooseCurrency(true),
            onChoosePayer: _choosePayer,
          ),
          if (draft.transferExpanded &&
              draft.quoteClearedFromCurrency != null &&
              draft.quoteMode != QuoteMode.percent)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: AppBanner(
                key: const ValueKey('quote-currency-reset'),
                tone: AppTone.amber,
                icon: Icons.info_outline_rounded,
                text: l10n.v2CalcQuoteCurrencyReset(
                  draft.quoteClearedFromCurrency!,
                  fx.displayCurrency,
                ),
              ),
            ),
          if (draft.transferExpanded && quoteError != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: AppBanner(
                key: const ValueKey('quote-error'),
                tone: AppTone.amber,
                icon: Icons.warning_amber_rounded,
                text: quoteError,
              ),
            ),
          if (draft.transferExpanded && quoteEval.quote != null)
            CalculatorSettlementSection(quote: quoteEval.quote!),
          const SizedBox(height: 16),
        ],
      );
    },
  );
}
