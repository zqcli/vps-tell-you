import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/localized_message.dart';
import '../app_palette.dart';
import 'app_list.dart';
import 'app_metrics.dart';
import 'app_overlays.dart';
import 'app_press.dart';

/// Signature dark-slate gradient focal card for hero metrics, server identity
/// cockpits and live valuation summaries.
class AppHeroCard extends StatelessWidget {
  const AppHeroCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final radius = BorderRadius.circular(18);
    final inner = Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.heroBg, p.heroBgEnd],
        ),
        border: Border.all(color: p.heroBorder, width: 1),
        boxShadow: p.floatingShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: DefaultTextStyle.merge(
          style: TextStyle(color: p.heroFg),
          child: onTap == null
              ? Padding(padding: padding, child: child)
              : InkWell(
                  onTap: onTap,
                  splashColor: p.primary.withValues(
                    alpha: p.isDark ? .14 : .08,
                  ),
                  highlightColor: p.primary.withValues(
                    alpha: p.isDark ? .10 : .06,
                  ),
                  child: Padding(padding: padding, child: child),
                ),
        ),
      ),
    );
    return Padding(
      padding: margin,
      child: onTap == null
          ? inner
          : AppPressable(pressedScale: .985, child: inner),
    );
  }
}

/// Tappable monospace chip (IPv4, IPv6, hostname, URL, fingerprint).
/// Copies [copyValue] (defaults to [text]) to clipboard with haptic + toast.
class AppMonoChip extends StatelessWidget {
  const AppMonoChip({
    super.key,
    required this.text,
    this.copyValue,
    this.copiedMessage,
    this.onHero = false,
    this.icon,
    this.onTap,
    this.maxLines,
  });

  final String text;
  final String? copyValue;
  final Object? copiedMessage;
  final bool onHero;
  final IconData? icon;
  final VoidCallback? onTap;
  final int? maxLines;

  Future<void> _copy(BuildContext context) async {
    HapticFeedback.lightImpact();
    try {
      await Clipboard.setData(ClipboardData(text: copyValue ?? text));
      if (context.mounted) {
        showAppToast(
          context,
          copiedMessage ?? LocalizedText((l10n) => l10n.serverHostCopied),
        );
      }
    } catch (_) {
      if (context.mounted) {
        showAppToast(
          context,
          LocalizedText((l10n) => l10n.serverCopyHostFailed),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bg = onHero ? p.heroSurface : p.surfaceSubtle;
    final fg = onHero ? p.heroFg : p.text;
    final muted = onHero ? p.heroMuted : p.text2;
    final border = onHero ? p.heroHairline : p.border;
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: border, width: .8),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap ?? () => _copy(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: muted),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  text,
                  maxLines: maxLines,
                  overflow: maxLines == null
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                  textDirection: TextDirection.ltr,
                  style: kMonoTextStyle.copyWith(
                    fontSize: 13,
                    height: 1.3,
                    color: fg,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.copy_rounded, size: 13.5, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Subtle circular ⓘ button that reveals boundary notes / calculation rules
/// in a clean bottom sheet instead of cluttering the main viewport.
class AppHelpButton extends StatelessWidget {
  const AppHelpButton({
    super.key,
    required this.title,
    required this.items,
    this.onHero = false,
    this.tooltip,
  });

  final String title;
  final List<String> items;
  final bool onHero;
  final String? tooltip;

  void _open(BuildContext context) {
    final p = context.palette;
    showAppSheet<void>(
      context,
      title: title,
      builder: (_) => AppSection(
        topSpacing: 4,
        children: [
          for (final item in items)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: p.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.5,
                        color: p.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = onHero ? p.heroMuted : p.text2;
    return Semantics(
      button: true,
      label: tooltip ?? title,
      child: Tooltip(
        message: tooltip ?? title,
        child: InkResponse(
          radius: 18,
          onTap: () => _open(context),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(Icons.info_outline_rounded, size: 18, color: color),
          ),
        ),
      ),
    );
  }
}

/// Modern tinted action card used in the Ops Workbench and quick launch grids.
class AppActionTile extends StatelessWidget {
  const AppActionTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.badge,
    this.tint = AppTints.accent,
    this.destructive = false,
    this.compact = false,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? badge;
  final Color tint;
  final bool destructive;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final radius = BorderRadius.circular(AppRadius.card);
    final effectiveTint = destructive ? AppTints.red : tint;
    final tile = Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: radius,
        border: Border.all(
          color: destructive ? p.red.withValues(alpha: .28) : p.border,
          width: 1,
        ),
        boxShadow: p.cardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.all(compact ? 12 : 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    AppIconSquare(
                      icon: icon,
                      color: effectiveTint,
                      size: compact ? 34 : 38,
                    ),
                    const Spacer(),
                    if (badge != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceSubtle,
                          borderRadius: AppRadius.pillShape,
                        ),
                        child: Text(
                          badge!,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: p.text2,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      )
                    else
                      const AppChevron(size: 13),
                  ],
                ),
                SizedBox(height: compact ? 10 : 12),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: compact ? 14.5 : 15.5,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: destructive ? p.red : p.text,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: p.text2,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return Semantics(
      button: onTap != null,
      enabled: onTap != null,
      child: AppPressable(enabled: onTap != null, child: tile),
    );
  }
}

/// Compact modern KPI metric item for [AppKpiStrip].
class AppKpiItem {
  const AppKpiItem({
    required this.label,
    required this.value,
    this.dotColor,
    this.valueColor,
    this.semanticLabel,
    this.highlighted = false,
    this.onTap,
  });

  final String label;
  final String value;
  final Color? dotColor;
  final Color? valueColor;
  final String? semanticLabel;
  final bool highlighted;
  final VoidCallback? onTap;
}

/// Crisp 3-column summary card strip with status dots and active highlight.
class AppKpiStrip extends StatelessWidget {
  const AppKpiStrip({
    super.key,
    required this.items,
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
  });

  final List<AppKpiItem> items;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Padding(
      padding: margin,
      child: LayoutBuilder(
        builder: (context, box) {
          final stacked =
              items.isNotEmpty &&
              (scale >= 1.5 || box.maxWidth / items.length < 86 * scale);
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _tile(context, p, items[i], horizontal: true),
                ],
              ],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: _tile(context, p, items[i])),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    AppPalette p,
    AppKpiItem item, {
    bool horizontal = false,
  }) {
    final radius = BorderRadius.circular(14);
    final bg = item.highlighted ? p.primarySoft : p.surface;
    final borderColor = item.highlighted ? p.primary : p.border;
    final labelRow = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: horizontal ? MainAxisSize.min : MainAxisSize.max,
      children: [
        if (item.dotColor != null) ...[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: item.dotColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            item.label,
            style: TextStyle(
              fontSize: 12,
              height: 1.25,
              fontWeight: FontWeight.w500,
              color: item.highlighted ? p.onPrimarySoft : p.text2,
            ),
          ),
        ),
      ],
    );
    final valueText = Text(
      item.value,
      maxLines: 1,
      style: TextStyle(
        fontSize: 18,
        height: 1.15,
        fontWeight: FontWeight.w700,
        color:
            item.valueColor ?? (item.highlighted ? p.onPrimarySoft : p.text),
        fontFeatures: kTabularFigures,
      ),
    );
    final card = Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: Border.all(color: borderColor, width: item.highlighted ? 1.2 : 1),
        boxShadow: item.highlighted ? null : p.cardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: item.onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontal ? 14 : 10,
              vertical: 10,
            ),
            child: horizontal
                ? Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [labelRow, valueText],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      labelRow,
                      const SizedBox(height: 5),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: valueText,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
    return Semantics(
      button: item.onTap != null,
      selected: item.highlighted,
      label: item.semanticLabel ?? '${item.label} ${item.value}',
      excludeSemantics: true,
      onTap: item.onTap,
      child: AppPressable(enabled: item.onTap != null, child: card),
    );
  }
}

/// Interactive pill for horizontal filter bars with optional dropdown chevron.
class AppFilterPill extends StatelessWidget {
  const AppFilterPill({
    super.key,
    required this.label,
    this.icon,
    this.selected = false,
    this.dropdown = false,
    this.onTap,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final bool dropdown;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bg = selected ? p.primary : p.surface;
    final fg = selected ? p.onPrimary : p.text;
    final border = selected ? p.primary : p.border;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.pillShape,
          side: BorderSide(color: border, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap?.call();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 34),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 15, color: selected ? fg : p.text2),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.2,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                  if (dropdown) ...[
                    const SizedBox(width: 3),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: selected ? fg : p.text2,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal scrolling filter bar with an optional pinned trailing control
/// (e.g., flat vs grouped view toggle).
class AppFilterBar extends StatelessWidget {
  const AppFilterBar({
    super.key,
    required this.children,
    this.trailing,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  final List<Widget> children;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scroll = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      padding: trailing == null
          ? padding
          : const EdgeInsetsDirectional.only(start: 16, end: 8),
      child: Row(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            children[i],
          ],
        ],
      ),
    );
    if (trailing == null) return scroll;
    return Row(
      children: [
        Expanded(child: scroll),
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 16),
          child: trailing!,
        ),
      ],
    );
  }
}

/// Modern left-aligned form field: clear label on top + subtle filled rounded
/// input box with crisp focus ring and inline error text.
class AppFieldBox extends StatefulWidget {
  const AppFieldBox({
    super.key,
    required this.label,
    required this.controller,
    this.fieldKey,
    this.hint,
    this.required = false,
    this.errorText,
    this.enabled = true,
    this.readOnly = false,
    this.obscureText = false,
    this.mono = false,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.keyboardType,
    this.textInputAction,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.inputFormatters,
    this.prefix,
    this.suffix,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.focusNode,
  });

  final String label;
  final TextEditingController controller;
  final Key? fieldKey;
  final String? hint;
  final bool required;
  final String? errorText;
  final bool enabled;
  final bool readOnly;
  final bool obscureText;
  final bool mono;
  final int? maxLines;
  final int? minLines;
  final int? maxLength;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool autocorrect;
  final bool enableSuggestions;
  final List<TextInputFormatter>? inputFormatters;
  final Widget? prefix;
  final Widget? suffix;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onTap;
  final FocusNode? focusNode;

  @override
  State<AppFieldBox> createState() => _AppFieldBoxState();
}

class _AppFieldBoxState extends State<AppFieldBox> {
  FocusNode? _ownFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(AppFieldBox old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      (old.focusNode ?? _ownFocus)?.removeListener(_onFocus);
      _focus.addListener(_onFocus);
    }
  }

  void _onFocus() {
    if (mounted && _focused != _focus.hasFocus) {
      setState(() => _focused = _focus.hasFocus);
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _ownFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hasError = widget.errorText != null && widget.errorText!.isNotEmpty;
    final borderColor = hasError
        ? p.red
        : _focused
        ? p.primary
        : p.border;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              text: widget.label,
              children: [
                if (widget.required)
                  TextSpan(
                    text: ' *',
                    style: TextStyle(color: p.red),
                  ),
              ],
            ),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: hasError ? p.red : p.text2,
            ),
          ),
          const SizedBox(height: 6),
          AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              color: widget.enabled ? p.surfaceSubtle : p.fill2,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: borderColor,
                width: _focused || hasError ? 1.5 : 1,
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: Row(
              children: [
                if (widget.prefix != null) ...[
                  widget.prefix!,
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Semantics(
                    label: widget.label,
                    child: TextField(
                      key: widget.fieldKey,
                      controller: widget.controller,
                      focusNode: _focus,
                      enabled: widget.enabled,
                      readOnly: widget.readOnly,
                      obscureText: widget.obscureText,
                      maxLines: widget.maxLines,
                      minLines: widget.minLines,
                      maxLength: widget.maxLength,
                      keyboardType: widget.keyboardType,
                      textInputAction: widget.textInputAction,
                      autocorrect: widget.autocorrect,
                      enableSuggestions: widget.enableSuggestions,
                      inputFormatters: widget.inputFormatters,
                      onChanged: widget.onChanged,
                      onSubmitted: widget.onSubmitted,
                      onTap: widget.onTap,
                      cursorColor: p.primary,
                      textAlign: TextAlign.start,
                      style: (widget.mono ? kMonoTextStyle : const TextStyle())
                          .copyWith(
                            fontSize: widget.mono ? 14.5 : 15.5,
                            height: 1.35,
                            color: widget.enabled ? p.text : p.text3,
                          ),
                      decoration: InputDecoration(
                        hintText: widget.hint,
                        hintStyle: TextStyle(fontSize: 15, color: p.text3),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        counterText: '',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.suffix != null) ...[
                  const SizedBox(width: 8),
                  widget.suffix!,
                ],
              ],
            ),
          ),
          if (hasError) ...[
            const SizedBox(height: 5),
            Text(
              widget.errorText!,
              style: TextStyle(fontSize: 12.5, height: 1.3, color: p.red),
            ),
          ],
        ],
      ),
    );
  }
}

/// Horizontal quick-pick preset chips (e.g., `1C`, `2C`, `4C`, `8C`).
class AppQuickPresets<T> extends StatelessWidget {
  const AppQuickPresets({
    super.key,
    required this.options,
    this.selected,
    required this.onSelected,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 8),
  });

  final Map<T, String> options;
  final T? selected;
  final ValueChanged<T> onSelected;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: padding,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final entry in options.entries)
            Material(
              color: entry.key == selected ? p.primarySoft : p.surfaceSubtle,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(
                  color: entry.key == selected ? p.primary : p.border,
                  width: 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onSelected(entry.key);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: Text(
                    entry.value,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: entry.key == selected ? p.onPrimarySoft : p.text2,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Compact tag badge for server labels (`CN2`, `Web`, `Keep`).
class AppTagChip extends StatelessWidget {
  const AppTagChip(
    this.label, {
    super.key,
    this.selected = false,
    this.onTap,
    this.onRemove,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bg = selected ? p.primarySoft : p.surfaceSubtle;
    final fg = selected ? p.onPrimarySoft : p.text2;
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: selected ? p.primary.withValues(alpha: .5) : p.border,
          width: .8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
          if (onRemove != null) ...[
            const SizedBox(width: 4),
            GestureDetector(
              onTap: onRemove,
              child: Icon(Icons.close_rounded, size: 13, color: fg),
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return child;
    return GestureDetector(onTap: onTap, child: child);
  }
}

/// Clean horizontal pill sub-tab strip (for Ledger sub-views & Live Calculator).
class AppSubTabs<T> extends StatelessWidget {
  const AppSubTabs({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
  });

  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    Widget item(MapEntry<T, String> entry, {required bool scrollable}) =>
        Semantics(
          button: true,
          selected: entry.key == value,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (entry.key != value) {
                HapticFeedback.selectionClick();
                onChanged(entry.key);
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.symmetric(
                horizontal: scrollable ? 12 : 6,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: entry.key == value ? p.surface : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
                boxShadow: entry.key == value && !p.isDark
                    ? const [
                        BoxShadow(
                          color: Color(0x100F172A),
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ]
                    : null,
              ),
              child: Text(
                entry.value,
                textAlign: TextAlign.center,
                softWrap: !scrollable,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: entry.key == value
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: entry.key == value ? p.text : p.text2,
                ),
              ),
            ),
          ),
        );
    return Padding(
      padding: margin,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: p.surfaceSubtle,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.border, width: .8),
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final perTab =
                options.isEmpty ? box.maxWidth : box.maxWidth / options.length;
            final scrollable =
                (options.length > 2 && (scale > 1.2 || perTab < 82 * scale)) ||
                (options.length == 2 && scale > 1.5 && perTab < 120 * scale);
            if (scrollable) {
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final entry in options.entries)
                      item(entry, scrollable: true),
                  ],
                ),
              );
            }
            return Row(
              children: [
                for (final entry in options.entries)
                  Expanded(child: item(entry, scrollable: false)),
              ],
            );
          },
        ),
      ),
    );
  }
}
