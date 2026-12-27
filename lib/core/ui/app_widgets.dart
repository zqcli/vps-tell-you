import 'package:flutter/material.dart';

import '../app_palette.dart';
import 'app_list.dart';
import 'app_metrics.dart';
import 'app_overlays.dart';
import 'app_press.dart';

/// Rounded surface block (radius 14, no border) for free-form content such as
/// the cost summary on the detail page. For lists of rows use [AppSection].
///
/// ```dart
/// AppCard(child: Column(children: […]))
/// AppCard(onTap: open, margin: EdgeInsets.zero, child: …)
/// ```
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
    this.onTap,
    this.color,
    this.subtle = false,
  });

  final Widget child;

  /// Inner padding (default 16).
  final EdgeInsetsGeometry padding;

  /// Outer margin (default 16 horizontally, matching the page margin).
  final EdgeInsetsGeometry margin;

  /// Makes the whole card tappable with a pressed highlight.
  final VoidCallback? onTap;

  /// Background override (defaults to the surface colour).
  final Color? color;

  /// Uses [AppPalette.surfaceSubtle] without drop shadow (ideal for nested blocks).
  final bool subtle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final radius = BorderRadius.circular(AppRadius.card);
    final content = Padding(padding: padding, child: child);
    final card = Container(
      decoration: BoxDecoration(
        color: color ?? (subtle ? p.surfaceSubtle : p.surface),
        borderRadius: radius,
        border: Border.all(color: p.border, width: 1),
        boxShadow: subtle ? const [] : p.cardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? content : InkWell(onTap: onTap, child: content),
      ),
    );
    return Padding(
      padding: margin,
      child: onTap == null
          ? card
          : AppPressable(pressedScale: .985, child: card),
    );
  }
}

/// Tone of an expiry label for [days] until due (negative = overdue): red
/// when overdue, amber when due within 30 days, otherwise neutral.
AppTone expiryTone(int? days) => days == null
    ? AppTone.neutral
    : days < 0
    ? AppTone.red
    : days < 30
    ? AppTone.amber
    : AppTone.neutral;

/// Due / expiry label. Calm by default: a normal state ([AppTone.neutral]) is
/// plain secondary text without a pill; due soon ([AppTone.amber]) and overdue
/// ([AppTone.red]) are soft pills with a dot and an explicit text. All states
/// share the same height, radius and weight so rows do not jump.
///
/// ```dart
/// ExpiryPill('Due in 12 days', tone: expiryTone(12))
/// ```
class ExpiryPill extends StatelessWidget {
  const ExpiryPill(this.text, {super.key, this.tone = AppTone.neutral});

  final String text;
  final AppTone tone;

  @override
  Widget build(BuildContext context) {
    if (tone != AppTone.neutral && tone != AppTone.blue) {
      return StatusPill(text, tone: tone, dot: true);
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 22),
      child: Center(
        widthFactor: 1,
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.end,
          style: TextStyle(
            fontSize: 12,
            height: 1.35,
            fontWeight: FontWeight.w600,
            color: context.palette.text2,
            fontFeatures: kTabularFigures,
          ),
        ),
      ),
    );
  }
}

/// Small rounded status label.
///
/// ```dart
/// StatusPill('Expired 2 days', tone: AppTone.red, dot: true)
/// StatusPill('30 days', tone: AppTone.amber)
/// ```
class StatusPill extends StatelessWidget {
  const StatusPill(
    this.text, {
    super.key,
    this.tone = AppTone.neutral,
    this.dot = false,
    this.icon,
  });

  final String text;
  final AppTone tone;

  /// Shows a 6 px dot before the text (used for red / amber urgency).
  final bool dot;

  /// Optional small leading glyph (12 px).
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = context.palette.tone(tone);
    return Container(
      constraints: const BoxConstraints(minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: AppRadius.pillShape),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
          ],
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 3),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: fg,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Thin rounded progress bar (service-period / usage).
///
/// ```dart
/// AppProgressBar(value: .92, tone: AppTone.amber)
/// ```
class AppProgressBar extends StatelessWidget {
  const AppProgressBar({
    super.key,
    required this.value,
    this.tone = AppTone.blue,
    this.height = 8,
  });

  /// 0–1.
  final double value;
  final AppTone tone;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = switch (tone) {
      AppTone.amber => p.amberSolid,
      AppTone.red => p.red,
      AppTone.green => p.green,
      AppTone.neutral => p.text3,
      AppTone.blue => p.primary,
    };
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: ColoredBox(
          color: p.fill,
          child: FractionallySizedBox(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: value.clamp(0.0, 1.0),
            child: ColoredBox(color: color),
          ),
        ),
      ),
    );
  }
}

/// Inline notice (amber warning, info). Tappable banners show a chevron.
///
/// ```dart
/// AppBanner(tone: AppTone.amber, icon: Icons.warning_amber_rounded,
///     text: l10n.missingRates, onTap: openRates)
/// ```
class AppBanner extends StatelessWidget {
  const AppBanner({
    super.key,
    required this.text,
    this.icon,
    this.tone = AppTone.neutral,
    this.onTap,
    this.action,
    this.margin = const EdgeInsets.fromLTRB(16, 10, 16, 0),
  });

  final String text;
  final IconData? icon;
  final AppTone tone;
  final VoidCallback? onTap;

  /// Trailing control with its own tap target (e.g. an ⓘ button); it sits
  /// where the chevron would be, so give it a 44 pt box.
  final Widget? action;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = context.palette.tone(tone);
    return Padding(
      padding: margin,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.banner),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              12,
              action == null ? 10 : 0,
              action == null ? 12 : 2,
              action == null ? 10 : 0,
            ),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: fg),
                  const SizedBox(width: 9),
                ],
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: action == null ? 0 : 10,
                    ),
                    child: Text(
                      text,
                      style: TextStyle(fontSize: 13.5, height: 1.35, color: fg),
                    ),
                  ),
                ),
                ?action,
                if (onTap != null && action == null) ...[
                  const SizedBox(width: 8),
                  AppChevron(color: fg.withValues(alpha: .7), size: 13),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What an [AppEmptyState] reports.
enum AppEmptyKind {
  /// "Nothing here yet" – a first-run / empty collection. Offer the action
  /// that fills it.
  nothing(Icons.inbox_outlined),

  /// "No results" for a search or filter. Offer to clear the filter.
  noResults(Icons.search_off_rounded),

  /// Something failed to load or connect. Red glyph, retry as the action.
  failed(Icons.error_outline_rounded);

  const AppEmptyKind(this.icon);

  /// Default glyph of the kind.
  final IconData icon;
}

/// The one empty-state look of the app: a neutral glyph in a soft round well,
/// a title, ONE sentence and at most two actions – a primary / tonal one and a
/// plain one.
///
/// * [AppEmptyKind.nothing] – nothing yet (neutral glyph).
/// * [AppEmptyKind.noResults] – a search / filter matched nothing.
/// * [AppEmptyKind.failed] – a load / connection failed (red glyph).
///
/// `compact: true` is the smaller variant for a section or card inside a page
/// (e.g. under a list header); the default fills a whole page body.
///
/// ```dart
/// AppEmptyState(
///   icon: Icons.dns_outlined,
///   title: l10n.firstServerTitle,
///   message: l10n.firstServerBody,
///   actions: [AppButton(label: l10n.addManually, onPressed: add),
///             AppButton(label: l10n.viewDemo, kind: AppButtonKind.plain, onPressed: demo)],
/// )
/// AppEmptyState(kind: AppEmptyKind.noResults, compact: true, title: l10n.noMatches)
/// ```
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    this.icon,
    this.kind = AppEmptyKind.nothing,
    this.title,
    this.message,
    this.messageAccessory,
    this.actions = const [],
    this.compact = false,
  }) : assert(title != null || message != null);

  /// Overrides the glyph of [kind].
  final IconData? icon;
  final AppEmptyKind kind;

  /// Headline; may be omitted when [message] alone says it (one sentence).
  final String? title;
  final String? message;

  /// Small control after the message (e.g. an ⓘ button, 44 pt).
  final Widget? messageAccessory;

  /// At most two: primary / tonal first, plain second.
  final List<Widget> actions;

  /// Smaller variant for use inside a page section.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    assert(actions.length <= 2, 'one primary + one plain action at most');
    final p = context.palette;
    final failed = kind == AppEmptyKind.failed;
    final well = compact ? 56.0 : 80.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(30, compact ? 24 : 40, 30, compact ? 16 : 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: well,
                height: well,
                decoration: BoxDecoration(
                  color: failed ? p.redSoft : p.fill,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon ?? kind.icon,
                  size: compact ? 26 : 38,
                  color: failed ? p.red : p.text2,
                ),
              ),
              SizedBox(height: compact ? 12 : 20),
              if (title != null)
                Semantics(
                  header: true,
                  child: Text(
                    title!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: compact ? 17 : 20,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: p.text,
                    ),
                  ),
                ),
              if (message != null) ...[
                if (title != null) const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        message!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: compact ? 14 : 15,
                          height: 1.45,
                          color: title == null ? p.text : p.text2,
                        ),
                      ),
                    ),
                    ?messageAccessory,
                  ],
                ),
              ],
              if (actions.isNotEmpty) SizedBox(height: compact ? 14 : 24),
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: actions[i]),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Footnote-style "ⓘ label" link that opens the long explanation in a sheet,
/// so rarely needed detail does not take page space.
///
/// ```dart
/// AppInfoLink(label: l10n.credentialHandling, title: l10n.credentialHandling,
///     message: l10n.credentialHandlingBody)
/// ```
class AppInfoLink extends StatelessWidget {
  const AppInfoLink({
    super.key,
    required this.label,
    required this.message,
    this.title,
    this.padding = const EdgeInsets.fromLTRB(32, 8, 32, 0),
  });

  /// Text next to the ⓘ icon.
  final String label;

  /// Explanation shown in the sheet.
  final String message;

  /// Sheet title (defaults to [label]).
  final String? title;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: padding,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Semantics(
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => showAppSheet<void>(
              context,
              title: title ?? label,
              builder: (sheetContext) => Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                child: Text(
                  message,
                  style: TextStyle(fontSize: 15, height: 1.5, color: p.text),
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.info_outline_rounded, size: 15, color: p.primary),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: p.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
