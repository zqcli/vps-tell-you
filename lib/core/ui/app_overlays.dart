import 'package:flutter/cupertino.dart'
    show
        CupertinoActionSheet,
        CupertinoActionSheetAction,
        CupertinoAlertDialog,
        CupertinoDialogAction,
        CupertinoMenuAnchor,
        CupertinoMenuItem,
        showCupertinoDialog,
        showCupertinoModalPopup;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/locale_preference.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../l10n/localized_message.dart';
import '../app_palette.dart';
import 'app_glass.dart';
import 'app_list.dart';

/// Modal bottom sheet in the app style: grabber, centred title, ✕ button,
/// scrollable body, safe-area aware, themed background.
///
/// [builder] returns the body – normally one or more [AppSection]s (they
/// bring their own 16 px margin). Close it from inside with
/// `Navigator.pop(context, value)`; the value completes the future. Keyboard
/// insets are handled.
///
/// ```dart
/// final unit = await showAppSheet<String>(
///   context,
///   title: l10n.filter,
///   builder: (context) => AppSection(children: [
///     AppRow(title: 'GiB', onTap: () => Navigator.pop(context, 'GiB')),
///   ]),
/// );
/// ```
///
/// Set [scrollable] to `false` when the body manages its own scrolling
/// (e.g. contains a `ListView` with a bounded height).
Future<T?> showAppSheet<T>(
  BuildContext context, {
  String? title,
  required WidgetBuilder builder,
  bool scrollable = true,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  // iOS 26: the sheet itself is a glass pane with larger corners (the frame
  // paints it); otherwise the plain page colour.
  backgroundColor: context.glassStyle.isLiquid
      ? Colors.transparent
      : context.palette.bg,
  elevation: context.glassStyle.isLiquid ? 0 : null,
  shape: context.glassStyle.isLiquid
      ? const RoundedRectangleBorder(borderRadius: _liquidSheetRadius)
      : null,
  builder: (sheetContext) => _AppSheetFrame(
    title: title,
    scrollable: scrollable,
    child: Builder(builder: builder),
  ),
);

const _liquidSheetRadius = BorderRadius.vertical(top: Radius.circular(26));

class _AppSheetFrame extends StatelessWidget {
  const _AppSheetFrame({
    required this.title,
    required this.scrollable,
    required this.child,
  });

  final String? title;
  final bool scrollable;
  final Widget child;

  static const _maxHeightFactor = .88;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final media = MediaQuery.of(context);
    final closeLabel = MaterialLocalizations.of(context).closeButtonTooltip;
    final liquid = context.glassStyle.isLiquid;
    Widget frame(Widget content) => liquid
        ? AppGlass(
            borderRadius: _liquidSheetRadius,
            tint: p.bg.withValues(alpha: p.isDark ? .90 : .94),
            child: content,
          )
        : content;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 100),
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: (media.size.height - media.padding.top) * _maxHeightFactor,
        ),
        child: frame(
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 5,
                  margin: const EdgeInsets.only(top: 6, bottom: 6),
                  decoration: BoxDecoration(
                    color: p.text3.withValues(alpha: .5),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 12),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 56),
                      child: title == null
                          ? const SizedBox(height: 30)
                          : Semantics(
                              header: true,
                              child: Text(
                                title!,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 17,
                                  height: 1.3,
                                  fontWeight: FontWeight.w600,
                                  color: p.text,
                                ),
                              ),
                            ),
                    ),
                    PositionedDirectional(
                      end: 14,
                      top: 0,
                      child: Tooltip(
                        message: closeLabel,
                        child: Semantics(
                          button: true,
                          label: closeLabel,
                          excludeSemantics: true,
                          onTap: () => Navigator.maybePop(context),
                          child: InkResponse(
                            key: const ValueKey('app-sheet-close'),
                            onTap: () => Navigator.maybePop(context),
                            radius: 20,
                            child: liquid
                                ? AppGlass(
                                    kind: AppGlassKind.control,
                                    borderRadius: AppGlass.capsule,
                                    blur: false,
                                    child: SizedBox(
                                      width: 30,
                                      height: 30,
                                      child: Icon(
                                        Icons.close_rounded,
                                        size: 16,
                                        color: p.text2,
                                      ),
                                    ),
                                  )
                                : Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      color: p.fill,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 16,
                                      color: p.text2,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: scrollable
                    ? SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        padding: EdgeInsets.only(
                          bottom: media.padding.bottom + 16,
                        ),
                        child: child,
                      )
                    : child,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A short, mutually exclusive choice anchored to its current value.
class AppChoiceMenu<T extends Enum> extends StatelessWidget {
  const AppChoiceMenu({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    required this.itemKey,
    this.icon = Icons.unfold_more_rounded,
  });

  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  final Key Function(T) itemKey;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return CupertinoMenuAnchor(
      consumeOutsideTaps: true,
      menuChildren: [
        for (final entry in options.entries)
          CupertinoMenuItem(
            key: itemKey(entry.key),
            leading: value == entry.key
                ? Icon(Icons.check_rounded, color: p.primary, size: 20)
                : null,
            onPressed: () {
              if (value != entry.key) onChanged(entry.key);
            },
            child: Semantics(
              selected: value == entry.key,
              child: Text(entry.value),
            ),
          ),
      ],
      builder: (context, menu, _) => Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => menu.isOpen ? menu.close() : menu.open(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 13, color: p.text2),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(icon, size: 18, color: p.text2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One entry of [showAppActionMenu].
class AppMenuAction<T> {
  const AppMenuAction({
    this.key,
    required this.label,
    this.value,
    this.onPressed,
    this.destructive = false,
    this.isDefault = false,
  });

  /// Key of the rendered button (for tests / lookups).
  final Key? key;

  /// Button text.
  final String label;

  /// Returned by [showAppActionMenu] when chosen.
  final T? value;

  /// Called after the menu has closed, when this entry is chosen.
  final VoidCallback? onPressed;

  /// Red text for delete / archive style actions.
  final bool destructive;

  /// Bold text for the preferred action.
  final bool isDefault;
}

/// iOS action sheet (CupertinoActionSheet) with optional title / message,
/// a list of actions and a separate Cancel button.
///
/// Returns the chosen action's [AppMenuAction.value] (`null` when cancelled);
/// each action may also carry an [AppMenuAction.onPressed] that runs after the
/// sheet closed.
///
/// ```dart
/// await showAppActionMenu<void>(context, title: server.name, actions: [
///   AppMenuAction(label: l10n.copyAddress, onPressed: copy),
///   AppMenuAction(label: l10n.archive, destructive: true, onPressed: archive),
/// ]);
/// ```
Future<T?> showAppActionMenu<T>(
  BuildContext context, {
  String? title,
  String? message,
  required List<AppMenuAction<T>> actions,
  String? cancelLabel,
}) async {
  AppMenuAction<T>? picked;
  await showCupertinoModalPopup<void>(
    context: context,
    builder: (sheetContext) => CupertinoActionSheet(
      title: title == null ? null : Text(title),
      message: message == null ? null : Text(message),
      actions: [
        for (final action in actions)
          CupertinoActionSheetAction(
            key: action.key,
            isDestructiveAction: action.destructive,
            isDefaultAction: action.isDefault,
            onPressed: () {
              picked = action;
              Navigator.pop(sheetContext);
            },
            child: Text(action.label),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.pop(sheetContext),
        child: Text(cancelLabel ?? context.l10n.cancel),
      ),
    ),
  );
  picked?.onPressed?.call();
  return picked?.value;
}

/// Confirmation prompt returning `true` only when the user confirms.
///
/// Same signature and semantics as the legacy `confirmAction`. A
/// [dangerous] confirmation is shown as an action sheet with a red button,
/// everything else as a centred iOS alert. The full [message] is always shown
/// (it scrolls when long). [title], [message] and [action] accept a `String`
/// or a localisation callback like `confirmAction` does.
///
/// ```dart
/// final ok = await showAppConfirm(
///   context,
///   title: l10n.archiveServerTitle,
///   message: l10n.archiveServerBody,
///   action: l10n.archive,
///   dangerous: true,
/// );
/// ```
Future<bool> showAppConfirm(
  BuildContext context, {
  required Object title,
  required Object message,
  required Object action,
  bool dangerous = false,
}) async {
  // Texts are resolved while the overlay builds, so a locale change while it
  // is open re-translates it like the legacy `confirmAction`.
  if (dangerous) {
    // The one place for a heavy tap: right before a destructive confirmation.
    HapticFeedback.heavyImpact();
    var confirmed = false;
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (sheetContext) {
        final l10n = sheetContext.l10n;
        return CupertinoActionSheet(
          title: Text(localizedText(title, l10n)),
          message: Text(localizedText(message, l10n)),
          actions: [
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () {
                confirmed = true;
                Navigator.pop(sheetContext);
              },
              child: Text(localizedText(action, l10n)),
            ),
          ],
          cancelButton: CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(sheetContext),
            child: Text(l10n.cancel),
          ),
        );
      },
    );
    return confirmed;
  }
  return await showCupertinoDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) {
          final l10n = dialogContext.l10n;
          return CupertinoAlertDialog(
            title: Text(localizedText(title, l10n)),
            content: Text(localizedText(message, l10n)),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(l10n.cancel),
              ),
              CupertinoDialogAction(
                isDefaultAction: true,
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(localizedText(action, l10n)),
              ),
            ],
          );
        },
      ) ??
      false;
}

/// One choice of [showAppPicker].
class AppPickerOption<T> {
  const AppPickerOption({
    required this.value,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconColor = AppTints.neutral,
    this.key,
  });

  final T value;
  final String title;
  final String? subtitle;

  /// Optional leading glyph. The check mark indicates selection.
  final IconData? icon;
  final Color iconColor;

  /// Key of the row (for tests).
  final Key? key;
}

/// Single-choice list in a bottom sheet with a check mark on the current
/// value and an optional footnote. Returns the chosen value, or `null` when
/// dismissed (use a sentinel value such as `''` for a "None" option).
/// Use [optionsBuilder] / [footnoteBuilder] when an open picker must follow
/// live language changes; provide either [options] or [optionsBuilder].
///
/// ```dart
/// final cycle = await showAppPicker<int>(
///   context,
///   title: l10n.billingCycle,
///   selected: current,
///   options: [
///     AppPickerOption(value: 1, title: l10n.monthly),
///     AppPickerOption(value: 12, title: l10n.yearly),
///   ],
///   footnote: l10n.cycleHelp,
/// );
/// ```
Future<T?> showAppPicker<T>(
  BuildContext context, {
  String? title,
  List<AppPickerOption<T>>? options,
  List<AppPickerOption<T>> Function(AppLocalizations)? optionsBuilder,
  T? selected,
  String? footnote,
  String Function(AppLocalizations)? footnoteBuilder,
}) {
  assert((options == null) != (optionsBuilder == null));
  return showAppSheet<T>(
    context,
    title: title,
    builder: (sheetContext) {
      final p = sheetContext.palette;
      return AppSection(
        topSpacing: 4,
        footer: footnoteBuilder?.call(sheetContext.l10n) ?? footnote,
        children: [
          for (final option
              in optionsBuilder?.call(sheetContext.l10n) ?? options!)
            AppRow(
              key: option.key,
              selected: option.value == selected,
              icon: option.icon,
              iconColor: option.iconColor,
              title: option.title,
              subtitle: option.subtitle,
              trailing: option.value == selected
                  ? Icon(Icons.check_rounded, size: 22, color: p.primary)
                  : null,
              onTap: () {
                if (option.value != selected) HapticFeedback.selectionClick();
                Navigator.pop(sheetContext, option.value);
              },
            ),
        ],
      );
    },
  );
}

/// Floating dark toast (SnackBar) with an optional action such as "Undo".
///
/// Replaces any toast currently on screen. Messages with an action stay
/// longer (4.5 s) than plain ones (2.2 s).
///
/// ```dart
/// showAppToast(context, l10n.archived,
///     actionLabel: l10n.undo, onAction: () => controller.restore(id));
/// ```
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showAppToast(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Duration? duration,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return null;
  messenger.hideCurrentSnackBar();
  return messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      duration:
          duration ??
          (actionLabel == null
              ? const Duration(milliseconds: 2200)
              : const Duration(milliseconds: 4500)),
      // SnackBar.persist defaults to `action != null` and then ignores
      // `duration`, which would keep every toast with an action on screen.
      persist: false,
      action: actionLabel == null
          ? null
          : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
    ),
  );
}
