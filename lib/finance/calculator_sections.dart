import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/locale_preference.dart';
import 'calculation_result_page.dart' show QuoteMode;
import 'finance_models.dart';
import 'finance_widgets.dart';
import 'valuation_draft.dart';

class CalculatorHeroCard extends StatelessWidget {
  const CalculatorHeroCard({
    super.key,
    required this.draft,
    required this.evaluation,
    required this.fx,
    required this.onCopy,
    required this.onSharePng,
  });

  final ValuationDraft draft;
  final ValuationEvaluation evaluation;
  final FxSettings fx;
  final void Function(LiveValuation live) onCopy;
  final void Function(LiveValuation live) onSharePng;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    final live = evaluation.live;
    final converted = live == null
        ? null
        : convertedAmountOrNull(live.valuation.amount, fx, l10n: l10n);

    return AppHeroCard(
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
              if (draft.sourceName != null && draft.referencedPeriods != null)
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
                    draft.sourceName!,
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
              evaluation.problem?.call(l10n) ?? l10n.v2CalcHintEnterPrice,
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
                  value: l10n.financeEveryMonths(draft.cycle),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.textScalerOf(context).scale(1);
                final stack = scale > 1.35 || box.maxWidth < 280 * scale;
                final copyBtn = _HeroActionButton(
                  key: const ValueKey('calc-copy-result'),
                  bg: p.heroSurface,
                  fg: p.heroFg,
                  icon: Icons.copy_rounded,
                  label: l10n.v2Copy,
                  onTap: () => onCopy(live),
                );
                final shareBtn = _HeroActionButton(
                  key: const ValueKey('calc-share-png'),
                  bg: p.primary,
                  fg: p.onPrimary,
                  icon: Icons.image_outlined,
                  label: l10n.financePreviewPng,
                  onTap: () => onSharePng(live),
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
    );
  }
}

class _HeroActionButton extends StatelessWidget {
  const _HeroActionButton({
    super.key,
    required this.bg,
    required this.fg,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Color bg;
  final Color fg;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Material(
      color: bg,
      borderRadius: BorderRadius.circular(11),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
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
}

class CalculatorInputsSection extends StatelessWidget {
  const CalculatorInputsSection({
    super.key,
    required this.draft,
    required this.onChooseCurrency,
    required this.onChooseCycle,
    required this.onPickDue,
    required this.onPickStart,
    required this.onPickAsOf,
  });

  final ValuationDraft draft;
  final VoidCallback onChooseCurrency;
  final VoidCallback onChooseCycle;
  final VoidCallback onPickDue;
  final VoidCallback onPickStart;
  final VoidCallback onPickAsOf;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    final startLabel = draft.referencedPeriods == null
        ? l10n.r22CostStart
        : l10n.r6CalcServiceStart;

    return AppSection(
      topSpacing: 12,
      children: [
        AppFieldBox(
          fieldKey: const ValueKey('calc-price'),
          label: l10n.financeRenewalAmount,
          controller: draft.price,
          hint: '0.00',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          suffix: TextButton(
            key: ValueKey('calc-currency-${draft.currency}'),
            onPressed: onChooseCurrency,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  draft.currency,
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
          key: ValueKey('calc-cycle-${draft.cycle}'),
          label: l10n.financeCycle,
          value: l10n.financeEveryMonths(draft.cycle),
          onTap: onChooseCycle,
        ),
        FinanceDateRow(
          key: const ValueKey('calc-due'),
          controller: draft.due,
          label: l10n.financeServiceDue,
          onTap: onPickDue,
        ),
        AppRow(
          key: const ValueKey('calc-more-dates-toggle'),
          title: l10n.v2CalcMoreDates,
          trailing: AppDisclosureIcon(expanded: draft.moreDatesExpanded),
          onTap: draft.toggleMoreDates,
        ),
        if (draft.moreDatesExpanded) ...[
          FinanceDateRow(
            key: const ValueKey('calc-start'),
            controller: draft.start,
            label: startLabel,
            onTap: onPickStart,
          ),
          FinanceDateRow(
            key: const ValueKey('calc-asof'),
            controller: draft.asOf,
            label: l10n.financeValuationDate,
            onTap: onPickAsOf,
          ),
        ],
      ],
    );
  }
}

class CalculatorTransferSection extends StatelessWidget {
  const CalculatorTransferSection({
    super.key,
    required this.draft,
    required this.fx,
    required this.payerLabel,
    required this.onChooseFeeCurrency,
    required this.onChoosePayer,
  });

  final ValuationDraft draft;
  final FxSettings fx;
  final String payerLabel;
  final VoidCallback onChooseFeeCurrency;
  final VoidCallback onChoosePayer;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;

    return AppSection(
      children: [
        AppRow(
          key: const ValueKey('calc-transfer-toggle'),
          leading: const AppIconSquare(
            icon: Icons.swap_horiz_rounded,
            color: AppTints.indigo,
          ),
          title: l10n.v2CalcTransferExpand,
          trailing: AppDisclosureIcon(expanded: draft.transferExpanded),
          onTap: draft.toggleTransfer,
        ),
        if (draft.transferExpanded) ...[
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
              value: draft.quoteMode,
              onChanged: draft.setQuoteMode,
            ),
          ),
          if (draft.quoteMode != QuoteMode.offer)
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
                value: draft.discount,
                onChanged: draft.setDiscount,
              ),
            ),
          if (draft.quoteMode == QuoteMode.offer)
            AppFieldBox(
              fieldKey: const ValueKey('quote-offer'),
              label: l10n.financeSellerQuote(fx.displayCurrency),
              controller: draft.offer,
              hint: '0.00',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            )
          else if (draft.quoteMode == QuoteMode.premium)
            AppFieldBox(
              fieldKey: const ValueKey('quote-premium'),
              label: l10n.r3FinanceQuotePremiumField(fx.displayCurrency),
              controller: draft.premiumAmount,
              hint: '0.00',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            )
          else
            AppFieldBox(
              fieldKey: const ValueKey('quote-percent'),
              label: l10n.r3FinanceQuotePercentField,
              controller: draft.premiumPercent,
              hint: '10',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
          AppFieldBox(
            fieldKey: const ValueKey('quote-fee'),
            label: l10n.financeTransferFee,
            controller: draft.fee,
            hint: '0',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            suffix: TextButton(
              key: const ValueKey('quote-fee-currency'),
              onPressed: onChooseFeeCurrency,
              child: Text(
                draft.feeCurrency,
                style: TextStyle(fontWeight: FontWeight.w700, color: p.primary),
              ),
            ),
          ),
          AppFormRow.pick(
            key: const ValueKey('quote-payer'),
            label: l10n.financeFeePayer,
            value: payerLabel,
            onTap: onChoosePayer,
          ),
        ],
      ],
    );
  }
}

class CalculatorSettlementSection extends StatelessWidget {
  const CalculatorSettlementSection({super.key, required this.quote});
  final QuoteResult quote;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sign = quote.isDiscount || quote.premiumMinor == BigInt.zero
        ? ''
        : '+';
    final percentPart = quote.premiumPercent == null
        ? ''
        : ' · $sign${quote.premiumPercent}%';

    return AppSection(
      key: const ValueKey('quote-settlement'),
      header: '${l10n.r3FinanceQuoteSettlement} · ${quote.currency}',
      children: [
        AppKeyValueRow(label: l10n.r3FinanceQuoteRef, value: quote.reference),
        AppKeyValueRow(
          label: quote.isDiscount
              ? l10n.r3FinanceQuoteDiscount
              : l10n.r3FinanceQuotePremium,
          value: '$sign${quote.premium}$percentPart',
        ),
        AppKeyValueRow(label: l10n.r3FinanceQuoteDeal, value: quote.offer),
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
    );
  }
}

String quotePayerLabel(AppLocalizations l10n, FeePayer payer) =>
    switch (payer) {
      FeePayer.buyer => l10n.financeBuyerPays,
      FeePayer.seller => l10n.financeSellerPays,
      FeePayer.split => l10n.financeSplitFee,
    };
