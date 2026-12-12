import 'package:flutter/material.dart';

import '../l10n/locale_preference.dart';
import '../l10n/generated/app_localizations.dart';
import '../core/ui/ui.dart';
import 'finance_models.dart';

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
  FinanceDateRow({
    super.key,
    required this.controller,
    required this.label,
    String? Function(String text)? check,
    required VoidCallback onTap,
  }) : super(
         validator: check == null ? null : (_) => check(controller.text),
         builder: (state) => ValueListenableBuilder<TextEditingValue>(
           valueListenable: controller,
           builder: (context, value, _) {
             final p = context.palette;
             final text = value.text.trim();
             return AppFormRow(
               label: label,
               errorText: state.errorText,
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
    final complete = total.covered == total.total;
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
        if (!complete)
          Text(
            context.l10n.financeCoverage(
              total.covered,
              total.total,
              total.missingFx,
            ),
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
            // "Approx." only when something was converted into this currency.
            total.covered > 0 &&
                    total.originals.keys.any(
                      (c) =>
                          c != total.currency &&
                          fx.convert(Rational.of(1), c, to: total.currency) !=
                              null,
                    )
                ? 'yes'
                : 'no',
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
        if (!_unknownEmpty) ...[
          const SizedBox(height: 5),
          Text(
            context.l10n.financeCoverage(
              total.covered,
              total.total,
              total.missingFx,
            ),
            style: secondary,
          ),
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
        if (total.originals.isNotEmpty)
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
