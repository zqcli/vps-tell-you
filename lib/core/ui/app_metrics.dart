import 'package:flutter/material.dart';

import 'dart:math' as math;

import '../app_palette.dart';

/// Corner-radius tokens. Nested corners are **concentric**: the radius of a
/// shape inside another one is the outer radius minus the gap between them
/// ([inner]); when the gap is bigger than the outer radius the inner shape
/// keeps a small standalone radius.
///
/// ```dart
/// // a summary tile inside a card with 18 px padding
/// BorderRadius.circular(AppRadius.inner(AppRadius.card, 18))
/// ```
abstract final class AppRadius {
  /// Grouped sections, cards, summary blocks, tool tiles.
  static const double card = 16;

  /// Banners and notices (a lighter block than a card).
  static const double banner = 14;

  /// Standard / compact [AppButton] corners.
  static const double button = 14;
  static const double buttonCompact = 10;

  /// Smallest radius of a shape nested in another (never square).
  static const double innerMin = 10;

  /// Fully rounded: pills, chips, progress bars, bar capsules.
  static const double pill = 999;

  /// Pill shape.
  static const BorderRadius pillShape = BorderRadius.all(Radius.circular(pill));

  /// Concentric inner radius for a shape inset by [padding] inside [outer].
  static double inner(double outer, double padding, {double min = innerMin}) =>
      math.max(outer - padding, min);

  /// Rounded tile of an icon square of [size] (30 → 8.1).
  static double iconTile(double size) => size * .27;

  /// Logo / initials tile of a provider avatar of [size] (42 → 10.9).
  static double logoTile(double size) => size * .26;
}

/// One figure of an [AppMetricStrip]: a short [label] above a [value].
class AppMetric {
  const AppMetric({
    required this.label,
    required this.value,
    this.valueColor,
    this.semanticLabel,
    this.onTap,
  });

  /// Short caption (one word or two, e.g. "Days left").
  final String label;

  /// Pre-formatted figure ("$12.40", "7 days"). Never an empty string: render
  /// unknown figures as "—" so columns stay aligned.
  final String value;

  /// Overrides the primary text colour (for example red for "overdue").
  final Color? valueColor;

  /// Complete spoken label, including the value. Defaults to [label] and
  /// [value] together when the visible caption needs no expansion.
  final String? semanticLabel;

  /// Makes the column tappable (filters, drill-down). Keep the column's
  /// semantics as a button.
  final VoidCallback? onTap;
}

/// A row of 2–4 small KPIs, the iOS "summary strip" used by Health, Stocks and
/// Wallet. This is the rule for *every* "several small figures side by side"
/// situation – do not hand-roll `Row`s of `Column`s.
///
/// * Equal-width columns separated by 0.5 px hairlines.
/// * Every column is **centered**: caption (13, secondary) above the figure
///   (17, semibold, tabular digits), so captions and figures share baselines
///   across columns.
/// * Text-scale / narrow-screen fallback, measured with the real text metrics:
///   one row → rows of two columns → a single column of
///   caption-left / figure-right lines. A figure is never clipped or wrapped.
///
/// Put it inside an [AppCard] (it has no surface or margin of its own). On a
/// gradient hero use `onGradient: true` (white text, translucent hairlines).
/// Columns with [AppMetric.onTap] get a pressed highlight and button semantics.
///
/// ```dart
/// AppMetricStrip(metrics: [
///   AppMetric(label: l10n.remainingValue, value: r'$12.40'),
///   AppMetric(label: l10n.daysLeft, value: l10n.days(7)),
///   AppMetric(label: l10n.daily, value: r'$0.1370'),
/// ])
/// ```
class AppMetricStrip extends StatelessWidget {
  const AppMetricStrip({
    super.key,
    required this.metrics,
    this.onGradient = false,
    this.keepRow = false,
  });

  final List<AppMetric> metrics;

  /// Always lay the figures out as ONE row of equal columns (2–4 metrics).
  /// Captions may wrap to two lines and a figure that is too wide scales
  /// down instead of the grid reflowing. Use it for the page-level summary
  /// where a re-flowed grid would look broken; the default measures and
  /// falls back to rows of two / a single column.
  final bool keepRow;

  /// White-on-gradient colours instead of the palette's text colours.
  final bool onGradient;

  static const _gutter = 12.0;
  // Symmetric so centred text sits in the middle of every column.
  static const _cellPad = 8.0;
  static const _labelSize = 13.0;
  static const _valueSize = 17.0;

  TextStyle _labelStyle(AppPalette p) => TextStyle(
    fontSize: _labelSize,
    height: 1.3,
    color: onGradient ? Colors.white.withValues(alpha: .85) : p.text2,
  );

  TextStyle _valueStyle(AppPalette p, Color? color) => TextStyle(
    fontSize: _valueSize,
    height: 1.3,
    fontWeight: FontWeight.w600,
    color: onGradient ? Colors.white : (color ?? p.text),
    fontFeatures: kTabularFigures,
  );

  @override
  Widget build(BuildContext context) {
    assert(metrics.isNotEmpty);
    final p = context.palette;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final base = DefaultTextStyle.of(context).style;

    double measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      // 2 % head-room for font-fallback differences between measure and paint.
      return width * 1.02;
    }

    final labels = [for (final m in metrics) measure(m.label, _labelStyle(p))];
    final values = [
      for (final m in metrics) measure(m.value, _valueStyle(p, m.valueColor)),
    ];

    return LayoutBuilder(
      builder: (context, box) {
        bool fits(int columns) {
          if (columns == 1) return true;
          final rowCount = (metrics.length / columns).ceil();
          for (var row = 0; row < rowCount; row++) {
            final cells = metrics.length - row * columns < columns
                ? metrics.length - row * columns
                : columns;
            // Equal columns, even for a short last row.
            final cell = (box.maxWidth - (columns - 1) * .5) / columns;
            for (var i = 0; i < cells; i++) {
              final index = row * columns + i;
              final inner = cell - 2 * _cellPad;
              if (labels[index] > inner || values[index] > inner) return false;
            }
          }
          return true;
        }

        final candidates = <int>{
          if (metrics.length <= 4) metrics.length,
          if (metrics.length > 2) 2,
        };
        final columns = keepRow && metrics.length <= 4
            ? metrics.length
            : [
                for (final c
                    in candidates.toList()..sort((a, b) => b.compareTo(a)))
                  if (fits(c)) c,
              ].firstOrNull;
        // keepRow: captions that do not fit on one line wrap (two lines), and
        // every column reserves the same caption height so figures align.
        final cellInner = columns == null
            ? 0.0
            : (box.maxWidth - (columns - 1) * .5) / columns - 2 * _cellPad;
        final wrapsLabel = keepRow && labels.any((w) => w > cellInner);
        final labelLines = wrapsLabel ? 2 : 1;

        Widget hairline(Axis axis) => SizedBox(
          width: axis == Axis.vertical ? .5 : null,
          height: axis == Axis.horizontal ? .5 : null,
          child: ColoredBox(
            color: onGradient
                ? Colors.white.withValues(alpha: .28)
                : p.separator,
          ),
        );

        Widget semantic(AppMetric m, Widget child) => Semantics(
          container: true,
          button: m.onTap != null,
          label: m.semanticLabel ?? '${m.label} ${m.value}',
          excludeSemantics: true,
          onTap: m.onTap,
          child: m.onTap == null
              ? child
              : Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: m.onTap, child: child),
                ),
        );

        if (columns == null) {
          // Single column: caption left, figure right.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < metrics.length; i++) ...[
                if (i > 0) hairline(Axis.horizontal),
                semantic(
                  metrics[i],
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(
                          child: Text(metrics[i].label, style: _labelStyle(p)),
                        ),
                        const SizedBox(width: _gutter),
                        // Figure first (non-flex) so the caption wraps, never
                        // the figure.
                        // An extreme figure wraps inside 65 % of the width
                        // instead of overflowing.
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * .65,
                          ),
                          child: Text(
                            metrics[i].value,
                            textAlign: TextAlign.end,
                            style: _valueStyle(p, metrics[i].valueColor),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          );
        }

        Widget cell(int index, int column) => Expanded(
          child: semantic(
            metrics[index],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _cellPad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: wrapsLabel
                          ? scaler.scale(_labelSize) * 1.3 * labelLines
                          : 0,
                    ),
                    child: Text(
                      metrics[index].label,
                      textAlign: TextAlign.center,
                      maxLines: labelLines,
                      overflow: TextOverflow.ellipsis,
                      style: _labelStyle(p),
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (keepRow)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        metrics[index].value,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        style: _valueStyle(p, metrics[index].valueColor),
                      ),
                    )
                  else
                    Text(
                      metrics[index].value,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _valueStyle(p, metrics[index].valueColor),
                    ),
                ],
              ),
            ),
          ),
        );

        final rowCount = (metrics.length / columns).ceil();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var row = 0; row < rowCount; row++) ...[
              if (row > 0) const SizedBox(height: 12),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var c = 0; c < columns; c++) ...[
                      if (c > 0) hairline(Axis.vertical),
                      if (row * columns + c < metrics.length)
                        cell(row * columns + c, c)
                      else
                        const Expanded(child: SizedBox.shrink()),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
