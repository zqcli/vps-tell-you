import 'package:flutter/material.dart';

import '../l10n/locale_preference.dart';
import '../l10n/generated/app_localizations.dart';
import '../core/ui/ui.dart';
import '../core/value_types.dart';
import '../servers/server_record.dart';
import 'finance_models.dart';
import 'fx_rate_service.dart';

/// Short explanatory text under a group or card (12.5 px, secondary colour).
class FinanceNote extends StatelessWidget {
  const FinanceNote(
    this.text, {
    super.key,
    this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 0),
  });
  final String text;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Text(text, style: context.footnoteStyle),
  );
}

/// Keeps a page-sheet form below the status bar when it is pushed as an
/// ordinary route. Inside `showAppModal` the top padding is already removed,
/// so this is a no-op there.
class FinanceModalFrame extends StatelessWidget {
  const FinanceModalFrame({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.palette.bg,
    child: SafeArea(bottom: false, child: child),
  );
}

/// A committed edit or deletion belongs to its original route. A reminder
/// may have opened another page while the ledger was being reloaded.
void completeFinanceRoute(
  BuildContext context, {
  bool? result,
  ValueChanged<NavigatorState>? onCurrent,
}) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  final navigator = Navigator.of(context);
  if (!route.isCurrent) {
    navigator.removeRoute(route, result);
    return;
  }
  onCurrent?.call(navigator);
  navigator.pop(result);
}

/// Keep an edited payment or rate sheet open until discard is confirmed.
class FinanceDraftFrame extends StatefulWidget {
  const FinanceDraftFrame({
    super.key,
    required this.saving,
    required this.changed,
    required this.child,
  });

  final bool saving;
  final bool Function() changed;
  final Widget child;

  @override
  State<FinanceDraftFrame> createState() => _FinanceDraftFrameState();
}

class _FinanceDraftFrameState extends State<FinanceDraftFrame> {
  final scroll = ScrollController();
  bool confirming = false;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> cancel() async {
    if (widget.saving ||
        confirming ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    if (widget.changed()) {
      confirming = true;
      final l10n = context.l10n;
      final discard = await showAppActionMenu<bool>(
        context,
        title: l10n.r24DiscardFinance,
        cancelLabel: l10n.r22FormContinue,
        actions: [
          AppMenuAction(
            label: l10n.r22FormDiscard,
            destructive: true,
            value: true,
          ),
        ],
      );
      confirming = false;
      if (discard != true || !mounted || widget.saving) return;
    }
    if (ModalRoute.isCurrentOf(context) == true && Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) cancel();
    },
    // Like ServerForm, own the scroll controller: the sheet's controller
    // otherwise pops directly on drag, bypassing PopScope.
    child: PrimaryScrollController(
      controller: scroll,
      child: Listener(
        onPointerUp: (_) {
          if (scroll.hasClients && scroll.offset < -90) cancel();
        },
        child: widget.child,
      ),
    ),
  );
}

/// A validated text input in a grouped form row.
///
/// The row itself is the [FormField] (so `Form.validate()` and
/// `FormFieldState.errorText` keep working with the key given here); the
/// error is drawn under the row instead of inside the field.
class FinanceFieldRow extends FormField<String> {
  FinanceFieldRow({
    super.key,
    required this.controller,
    required this.label,
    String? Function(String text)? check,
    String? hint,
    TextInputType? keyboardType,
    int? maxLength,
    int maxLines = 1,
    ValueChanged<String>? onChanged,
    super.enabled,
    bool stacked = false,
  }) : super(
         validator: check == null ? null : (_) => check(controller.text),
         builder: (state) => AppFormRow(
           label: label,
           stacked: stacked,
           errorText: state.errorText,
           child: AppTextField(
             controller: controller,
             label: label,
             hint: hint,
             keyboardType: keyboardType,
             maxLength: maxLength,
             maxLines: maxLines,
             minLines: stacked ? maxLines : null,
             enabled: enabled,
             textAlign: stacked ? TextAlign.start : TextAlign.end,
             onChanged: (value) {
               state.didChange(value);
               onChanged?.call(value);
             },
           ),
         ),
       );
  final TextEditingController controller;
  final String label;
}

/// A validated date in a grouped form row, picked from the date sheet.
///
/// [controller] holds the ISO date (empty = unknown); the owner changes it
/// from [onTap]. The row redraws whenever the controller changes.
class FinanceDateRow extends FormField<String> {
  factory FinanceDateRow.picker({
    required BuildContext context,
    required Key key,
    required String label,
    required TextEditingController controller,
    required LedgerDate today,
    required bool enabled,
    bool optional = false,
    String? Function(String)? check,
  }) => FinanceDateRow(
    key: key,
    label: label,
    controller: controller,
    check: check,
    onTap: !enabled
        ? null
        : () async {
            final selected = await showAppDateSheet(
              context,
              title: label,
              initial: LedgerDate.tryParse(controller.text) ?? today,
              allowUnknown: optional,
            );
            if (context.mounted && selected != null) controller.text = selected;
          },
  );

  FinanceDateRow({
    super.key,
    required this.controller,
    required this.label,
    String? Function(String text)? check,
    required VoidCallback? onTap,
  }) : super(
         validator: check == null ? null : (_) => check(controller.text),
         builder: (state) => ValueListenableBuilder<TextEditingValue>(
           valueListenable: controller,
           builder: (context, value, _) {
             final p = context.palette;
             final text = value.text.trim();
             return AppFormRow(
               label: label,
               // A corrected wheel selection clears a previous validation error.
               errorText: state.hasError ? check?.call(text) : null,
               onTap: onTap,
               child: Row(
                 mainAxisSize: MainAxisSize.min,
                 children: [
                   Flexible(
                     // Never wrap an ISO date: shrink it instead.
                     child: FittedBox(
                       fit: BoxFit.scaleDown,
                       alignment: AlignmentDirectional.centerEnd,
                       child: Text(
                         text.isEmpty ? context.l10n.financeUnknown : text,
                         maxLines: 1,
                         softWrap: false,
                         style: TextStyle(
                           fontSize: 16,
                           color: text.isEmpty ? p.text3 : p.text,
                           fontFeatures: kTabularFigures,
                         ),
                       ),
                     ),
                   ),
                   const SizedBox(width: 8),
                   Icon(
                     Icons.calendar_today_outlined,
                     size: 18,
                     color: p.text2,
                   ),
                 ],
               ),
             );
           },
         ),
       );
  final TextEditingController controller;
  final String label;
}

/// Label above a value, for read-only facts inside a card.
class FinanceLine extends StatelessWidget {
  const FinanceLine(this.label, this.value, {super.key});
  final String label, value;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: p.text2, fontSize: 12.5)),
          const SizedBox(height: 3),
          SelectableText(
            value,
            style: TextStyle(
              color: p.text,
              fontSize: 15,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

/// The ⓘ sheet of the Costs pages: how the numbers are calculated.
void showFinanceRules(BuildContext context, {bool groupScoped = false}) =>
    showAppSheet<void>(
      context,
      builder: (context) {
        final l10n = context.l10n;
        final p = context.palette;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                l10n.financeRulesTitle,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: p.text,
                ),
              ),
            ),
            AppCard(
              child: Text(
                l10n.financeRulesBody,
                style: TextStyle(fontSize: 14, height: 1.65, color: p.text),
              ),
            ),
            FinanceNote(
              groupScoped
                  ? l10n.financeGroupDistributionNote
                  : l10n.financeDistributionNote,
            ),
            FinanceNote(l10n.financeUnknownZeroNote),
            const SizedBox(height: 16),
          ],
        );
      },
    );

extension CostConversion on FinanceTotal {
  // A covered zero is known. Undated renewals can be absent from the total.
  String? knownPartLabel(
    AppLocalizations l10n, {
    bool eligibilityUnknown = false,
  }) => covered > 0 && (!complete || eligibilityUnknown)
      ? l10n.r21FinanceKnownPart
      : null;

  String coverageLabel(AppLocalizations l10n) =>
      l10n.financeCoverage(covered, total, missingFx);
}

enum FinanceTotalLayout {
  /// Amount with the full coverage explanation (detail pages, lists).
  detail,

  /// Large tabular amount on the Costs summary.
  hero,

  /// Secondary amount on the Costs summary.
  tile,
}

String originalSubtotals(FinanceTotal total) => total.originals.entries
    .map((e) => '${e.key} ${formatRational(e.value)}')
    .join(' · ');

/// A compact figure for the overview. Keep unconverted amounts in their
/// own currencies when there is no display-currency subtotal.
String overviewAmount(FinanceTotal total, {bool emptyIsUnknown = false}) {
  if (emptyIsUnknown && total.total == 0) return '—';
  if (total.covered == 0 && total.originals.isNotEmpty) {
    return originalSubtotals(total);
  }
  return total.formatted;
}

class FinanceTotalView extends StatelessWidget {
  const FinanceTotalView({
    super.key,
    required this.total,
    required this.fx,
    this.emphasize = false,
    this.compact = false,
    this.layout = FinanceTotalLayout.detail,
    this.emptyIsUnknown = false,
  });
  final FinanceTotal total;
  final FxSettings fx;
  final bool emphasize, compact;
  final FinanceTotalLayout layout;

  /// An empty aggregate can omit records whose eligibility is unknown.
  final bool emptyIsUnknown;

  bool get _unknownEmpty => emptyIsUnknown && total.total == 0;
  String get _formatted => _unknownEmpty ? '—' : total.formatted;

  @override
  Widget build(BuildContext context) => switch (layout) {
    FinanceTotalLayout.hero => _hero(context),
    FinanceTotalLayout.tile => _tile(context),
    FinanceTotalLayout.detail => _detail(context),
  };

  Widget _hero(BuildContext context) {
    final p = context.palette;
    final l10n = context.l10n;
    if (total.covered == 0) {
      return Text(
        total.total == 0
            ? l10n.financeNoServersInRange
            : total.missingFx > 0
            ? l10n.r22CostNoFx(total.currency)
            : l10n.r22CostNoMonthly,
        style: TextStyle(
          color: p.text,
          fontWeight: FontWeight.w600,
          fontSize: 22,
        ),
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          _formatted,
          style: TextStyle(
            color: p.text,
            fontSize: 52,
            height: 1.15,
            fontWeight: FontWeight.w700,
            letterSpacing: -1,
            fontFeatures: kTabularFigures,
          ),
        ),
      ),
    );
  }

  Widget _tile(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          overviewAmount(total, emptyIsUnknown: emptyIsUnknown),
          style: TextStyle(
            color: p.text,
            fontSize: 16,
            height: 1.3,
            fontWeight: FontWeight.w600,
            fontFeatures: kTabularFigures,
          ),
        ),
        if (!total.complete)
          Text(
            total.coverageLabel(context.l10n),
            style: TextStyle(color: p.text2, fontSize: 11.5, height: 1.3),
          ),
      ],
    );
  }

  Widget _detail(BuildContext context) {
    final p = context.palette;
    final secondary = TextStyle(fontSize: 12.5, color: p.text2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.financeTotalAmount(
            total.usesRate(fx) ? 'yes' : 'no',
            _formatted,
            total.currency,
          ),
          style: TextStyle(
            fontSize: compact ? 21 : 30,
            fontWeight: FontWeight.w700,
            color: emphasize ? p.primary : p.text,
            fontFeatures: kTabularFigures,
          ),
        ),
        // The compact payment summary already lists the valid record count.
        if (!_unknownEmpty && (!compact || !total.complete)) ...[
          const SizedBox(height: 5),
          Text(total.coverageLabel(context.l10n), style: secondary),
        ],
        if (total.unknown + total.notApplicable > 0)
          Text(
            context.l10n.financeUnknownExcluded(
              total.unknown,
              total.notApplicable,
            ),
            style: secondary,
          ),
        if (total.missingFx > 0)
          Text(
            context.l10n.financeMissingFxExcluded,
            style: secondary.copyWith(color: p.amber),
          ),
        if (total.originals.isNotEmpty &&
            (!compact ||
                total.originals.keys.any((code) => code != total.currency)))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              context.l10n.financeOriginalSubtotals(originalSubtotals(total)),
              style: secondary,
            ),
          ),
      ],
    );
  }
}

/// [convertedAmount], or `null` when the amount is already in the display
/// currency: nothing was converted, so there is no "Approx." line to show.
String? convertedAmountOrNull(
  FinanceAmount amount,
  FxSettings fx, {
  AppLocalizations? l10n,
}) => amount.known && amount.currency == fx.displayCurrency
    ? null
    : convertedAmount(amount, fx, l10n: l10n);

String convertedAmount(
  FinanceAmount amount,
  FxSettings fx, {
  AppLocalizations? l10n,
}) {
  final messages = l10n ?? defaultLocalizations;
  if (!amount.known) {
    return amount.status == AmountStatus.notApplicable
        ? messages.financeNotApplicable
        : messages.financeDataUnknown;
  }
  final converted = fx.convert(amount.minor!, amount.currency);
  return converted == null
      ? messages.financeMissingFxPreserved
      : messages.financeApproxAmount(
          formatMinor(converted.round(), currency: fx.displayCurrency),
          fx.displayCurrency,
        );
}

/// Resolved presentation of a server's renewal / metered price according to
/// [mode]. Missing FX rates always fall back honestly to the original currency.
/// When [includeCurrencyCodeInNonZh] is true (row lists without a separate code
/// caption), non-Chinese locales format amounts as `12.00 USD` to avoid `$`
/// ambiguity across USD/CAD/AUD/HKD/SGD/TWD.
({String primary, String? secondary, String currency, bool approximate})
displayServerMoney(
  ServerRecord s,
  FxSettings fx,
  CurrencyDisplayMode mode,
  AppLocalizations l10n, {
  bool includeCurrencyCodeInNonZh = false,
}) {
  final money = s.money;
  if (money == null) {
    return (
      primary: l10n.serverUnknown,
      secondary: null,
      currency: s.currency,
      approximate: false,
    );
  }
  final useCode =
      includeCurrencyCodeInNonZh && !l10n.localeName.startsWith('zh');
  final originalText = useCode ? s.billingAmountFor(l10n) : money.formatted;
  if (s.currency == fx.displayCurrency ||
      mode == CurrencyDisplayMode.originalOnly) {
    return (
      primary: originalText,
      secondary: null,
      currency: s.currency,
      approximate: false,
    );
  }
  final converted = fx.convert(Rational.of(money.minor), s.currency);
  if (converted == null) {
    return (
      primary: originalText,
      secondary: null,
      currency: s.currency,
      approximate: false,
    );
  }
  final convertedValue = useCode
      ? '${formatMinor(converted.round())} ${fx.displayCurrency}'
      : formatMinor(converted.round(), currency: fx.displayCurrency);
  final formatted = '${l10n.r25CostApprox} $convertedValue';
  return (
    primary: formatted,
    secondary: mode == CurrencyDisplayMode.convertedWithOriginal
        ? originalText
        : null,
    currency: fx.displayCurrency,
    approximate: true,
  );
}

/// Applies [s]'s localized billing cycle suffix to [amountText].
String formatServerBillingCycle(
  ServerRecord s,
  String amountText,
  AppLocalizations l10n,
) {
  if (s.billing == BillingKind.prepaid && s.cycleMonths == 1) {
    return '$amountText${l10n.r25RowMonthly}';
  }
  return switch (s.billing) {
    BillingKind.unknown => l10n.billingCostUnknown,
    BillingKind.metered => l10n.billingMeteredAmount(amountText),
    BillingKind.prepaid =>
      s.cycleMonths == 12
          ? l10n.billingAnnualAmount(amountText)
          : l10n.billingMonthlyAmount(amountText, s.cycleMonths),
  };
}

/// Opens a currency picker over all supported [Money.currencies].
/// When [keyPrefix] is set, each option receives `ValueKey('$keyPrefix$code')`.
Future<String?> showCurrencyPicker(
  BuildContext context, {
  required String title,
  required String selected,
  String? keyPrefix,
}) => showAppPicker<String>(
  context,
  title: title,
  selected: selected,
  options: [
    for (final code in Money.currencies)
      AppPickerOption(
        key: keyPrefix == null ? null : ValueKey('$keyPrefix$code'),
        value: code,
        title: '$code · ${currencySymbol(code)}',
      ),
  ],
);

/// Human-readable label for how the current reference rates were obtained.
String fxOriginLabel(AppLocalizations l10n, FxRateOrigin origin) =>
    switch (origin) {
      FxRateOrigin.publicAuto => l10n.v2FxSourcePublic,
      FxRateOrigin.manual => l10n.v2FxSourceManual,
      FxRateOrigin.none => l10n.v2FxSourceNone,
    };

String _fxStatusText(
  AppLocalizations l10n,
  FxSettings fx,
  FxRateOrigin origin, {
  required String missingDate,
}) {
  if (origin == FxRateOrigin.none || fx.ratesToCny.isEmpty) {
    return l10n.v2FxSourceNone;
  }
  return l10n.v2FxOverviewSource(
    fxOriginLabel(l10n, origin),
    fx.rateDate?.toString() ?? missingDate,
  );
}

/// Short FX origin + date summary for overview and FX status surfaces.
String fxOverviewStatusText(
  AppLocalizations l10n,
  FxSettings fx,
  FxRateOrigin origin,
) => _fxStatusText(l10n, fx, origin, missingDate: l10n.financeNotSet);

/// Accurate FX origin + date summary for copied text and exported PNG cards.
String fxExportSourceText(
  AppLocalizations l10n,
  FxSettings fx,
  FxRateOrigin origin,
) => _fxStatusText(l10n, fx, origin, missingDate: l10n.financeDateNotSet);

/// Localized explanation matching the exact FX sync failure reason.
String fxFailureMessage(AppLocalizations l10n, FxSyncFailureKind kind) =>
    switch (kind) {
      FxSyncFailureKind.staleMirror => l10n.v2FxStaleMirror,
      FxSyncFailureKind.saveFailed => l10n.v2FxSaveFailed,
      FxSyncFailureKind.reloadFailed => l10n.v2FxSavedReloadFailed,
      FxSyncFailureKind.networkNoCache => l10n.v2FxRefreshFailedNoCache,
      FxSyncFailureKind.networkKeptCache ||
      FxSyncFailureKind.none => l10n.v2FxRefreshFailed,
    };
