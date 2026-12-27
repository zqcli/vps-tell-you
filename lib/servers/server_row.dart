import '../l10n/localized_message.dart';
import '../l10n/locale_preference.dart';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../connections/direct_ssh.dart';
import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../finance/finance_math.dart';
import '../finance/finance_widgets.dart';
import '../finance/payment_pages.dart';
import '../providers/directory_widgets.dart';
import 'ledger_controller.dart';
import 'server_detail.dart';
import 'server_duplicate.dart';
import 'server_record.dart';
import 'server_add.dart';
import 'server_archive.dart';

enum _RowAction { copy, ssh, payment, favorite, duplicate, archive }

/// A ledger row with swipe-to-reveal actions and a long-press action menu.
/// The leading side offers address copy and duplication in the directory,
/// or payment entry in Due. Archive always needs a separate confirmation.
class ServerRow extends StatefulWidget {
  const ServerRow({
    super.key,
    required this.record,
    required this.controller,
    this.agenda = false,
    this.match,
  });
  final bool agenda;
  final ServerSearchHit? match;
  final ServerRecord record;
  final LedgerController controller;
  @override
  State<ServerRow> createState() => _ServerRowState();
}

class _ServerRowState extends State<ServerRow> {
  ServerRecord get s => widget.record;
  LedgerController get c => widget.controller;
  bool get canSsh => !s.isDemo && !s.archived;
  bool get canRecordPayment => c.canMutate && canRenew(s);

  /// A demo row must not seed real data, and nothing is written read-only.
  bool get canDuplicate => c.canMutate && !s.isDemo && !s.archived;

  void openDetail() {
    final page = ServerDetail(controller: c, id: s.id);
    Navigator.push<void>(context, MaterialPageRoute(builder: (_) => page));
  }

  void openSsh() {
    launchSshForServer(context, ledger: c, server: s);
  }

  /// [haptic] is false for the swipe button, which already gave feedback.
  Future<void> toggleFavorite({bool haptic = true}) async {
    if (haptic) HapticFeedback.lightImpact();
    try {
      await c.setFavorite(s, !s.favorite);
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> copyHost() async {
    try {
      await Clipboard.setData(ClipboardData(text: s.primaryAddress));
      if (mounted) showAppToast(context, context.l10n.serverHostCopied);
    } catch (error) {
      if (mounted) {
        showFailure(
          context,
          error,
          fallbackMessage: LocalizedText((l10n) => l10n.serverCopyHostFailed),
        );
      }
    }
  }

  void duplicate() =>
      addServer(context, c, template: duplicateServerTemplate(s, context.l10n));

  void recordPayment() {
    final form = PaymentForm(controller: c, server: s);
    showAppModal<bool>(context, builder: (_) => form);
  }

  Future<void> openMenu() async {
    final l10n = context.l10n;
    final record = s;
    final ledger = c;
    final group = c.groupName(s.groupId, l10n: l10n);
    final provider = serverProviderLabel(context, c, s);
    final identifier = c.rowIdentifier(s);
    final address = s.primaryAddress;
    final action = await showAppActionMenu<_RowAction>(
      context,
      title: address.isEmpty ? s.name : '${s.name} · $address',
      message: [
        if (identifier != null && identifier != address) identifier,
        if (address.isEmpty) l10n.r25RowNoAddress,
        [
          group,
          provider,
          s.region,
          s.purpose,
        ].where((v) => v.isNotEmpty).join(' · '),
        [
          _billingLabel(context),
          if (s.billing == BillingKind.prepaid)
            s.dueDate == null
                ? l10n.serverDueUnknown
                : '${l10n.serverDueDate} ${s.dueDate}',
        ].join(' · '),
      ].join('\n'),
      actions: [
        if (address.isNotEmpty)
          AppMenuAction(label: l10n.serverCopyHost, value: _RowAction.copy),
        if (canSsh)
          AppMenuAction(label: l10n.serverConnectSsh, value: _RowAction.ssh),
        if (canRecordPayment)
          AppMenuAction(
            label: l10n.serverRecordPayment,
            value: _RowAction.payment,
          ),
        if (c.canMutate)
          AppMenuAction(
            label: s.favorite
                ? l10n.serverRemoveFavorite
                : l10n.serverSetFavorite,
            value: _RowAction.favorite,
          ),
        if (canDuplicate)
          AppMenuAction(
            label: l10n.r14ServerDuplicate,
            value: _RowAction.duplicate,
          ),
        if (c.canMutate)
          AppMenuAction(
            label: l10n.uiServersArchive,
            destructive: true,
            value: _RowAction.archive,
          ),
      ],
    );
    if (!mounted || action == null) return;
    // The list may have refreshed, moved or recycled this row underneath
    // the sheet. Never redirect a choice to a different object or value.
    final current = ledger.byId(record.id);
    if (ledger != c ||
        current == null ||
        !identical(current, s) ||
        (!identical(current, record) &&
            !mapEquals(current.toMap(), record.toMap())) ||
        group != c.groupName(s.groupId, l10n: l10n) ||
        provider != serverProviderLabel(context, c, s) ||
        identifier != c.rowIdentifier(s)) {
      showAppToast(context, context.l10n.recordChanged);
      return;
    }
    if (action != _RowAction.copy && action != _RowAction.ssh && !c.canMutate) {
      showAppToast(
        context,
        c.busy ? l10n.serverWaitForOperation : l10n.serverReloadSavedFirst,
      );
      return;
    }
    switch (action) {
      case _RowAction.copy:
        await copyHost();
      case _RowAction.ssh:
        openSsh();
      case _RowAction.payment:
        recordPayment();
      case _RowAction.favorite:
        await toggleFavorite();
      case _RowAction.duplicate:
        duplicate();
      case _RowAction.archive:
        await confirmAndArchiveServer(context, ledger, record);
    }
  }

  String _billingLabel(BuildContext context) {
    final l10n = context.l10n;
    final money = displayServerMoney(
      s,
      c.fx,
      c.currencyDisplayMode,
      l10n,
      includeCurrencyCodeInNonZh: true,
    );
    if (s.billing == BillingKind.unknown) return l10n.billingCostUnknown;
    return formatServerBillingCycle(s, money.primary, l10n);
  }

  Widget _price(BuildContext context) {
    final p = context.palette;
    final l10n = context.l10n;
    if (s.billing == BillingKind.unknown) {
      return Text(
        '—',
        textAlign: TextAlign.end,
        style: TextStyle(
          fontSize: widget.agenda ? 13 : 15,
          fontWeight: widget.agenda ? FontWeight.w400 : FontWeight.w600,
          color: widget.agenda ? p.text2 : p.text,
          fontFeatures: kTabularFigures,
        ),
      );
    }
    final display = displayServerMoney(
      s,
      c.fx,
      c.currencyDisplayMode,
      l10n,
      includeCurrencyCodeInNonZh: true,
    );
    final text = formatServerBillingCycle(s, display.primary, l10n);
    if (widget.agenda) {
      return Text(
        display.secondary == null ? text : '$text (${display.secondary})',
        textAlign: TextAlign.end,
        style: TextStyle(
          fontSize: 13,
          color: p.text2,
          fontFeatures: kTabularFigures,
        ),
      );
    }
    final slash = text.indexOf('/');
    final main = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: p.text,
      fontFeatures: kTabularFigures,
    );
    final primaryWidget = Text.rich(
      TextSpan(
        style: main,
        children: [
          TextSpan(text: slash < 0 ? text : text.substring(0, slash)),
          if (slash >= 0)
            TextSpan(
              text: text.substring(slash),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: p.text2,
              ),
            ),
        ],
      ),
      textAlign: TextAlign.end,
    );
    if (display.secondary == null) return primaryWidget;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        primaryWidget,
        Text(
          display.secondary!,
          textAlign: TextAlign.end,
          style: TextStyle(
            fontSize: 11.5,
            color: p.text3,
            fontFeatures: kTabularFigures,
          ),
        ),
      ],
    );
  }

  Widget _subtitle(
    BuildContext context,
    Set<ServerRowField>? differences,
    bool big,
    TextStyle style,
  ) {
    final hit = widget.match;
    final historical = hit?.field == ServerRowField.historicalVendor;
    final showHit = hit != null && hit.field != ServerRowField.name;
    final l10n = context.l10n;
    // A normal field hit replaces the subtitle. Only history and ambiguous
    // names need the other labels alongside the highlighted value.
    String details() {
      if (showHit && !historical && differences == null) return '';
      final provider = serverProviderLabel(context, c, s);
      final fields = differences ?? const <ServerRowField>{};
      final labels = <String>{
        if (differences != null) ?c.rowIdentifier(s),
        if (historical) provider,
        if (fields.contains(ServerRowField.group))
          c.groupName(s.groupId, l10n: l10n),
        if (fields.contains(ServerRowField.purpose)) s.purpose,
        if (fields.contains(ServerRowField.region)) s.region,
        if (fields.contains(ServerRowField.provider)) provider,
        if (!widget.agenda || (s.region.isEmpty && s.purpose.isEmpty)) provider,
        s.region,
        if (widget.agenda || big) s.purpose,
      }..remove('');
      if (showHit && !historical) labels.remove(hit.value);
      return labels.join(' · ');
    }

    final text = details();
    if (!showHit) {
      return Text(
        text,
        maxLines: differences != null ? null : (big ? 3 : 2),
        overflow: differences != null
            ? TextOverflow.clip
            : TextOverflow.ellipsis,
        style: style,
      );
    }
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: historical
                ? l10n.r25RowHistoricalVendor(hit.value)
                : hit.value,
            style: TextStyle(
              color: context.palette.primary,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (text.isNotEmpty) TextSpan(text: ' · $text'),
        ],
      ),
      style: style,
    );
  }

  Widget _content(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    final days = c.dueIn(s);
    final due = switch (days) {
      null => switch (s.billing) {
        BillingKind.unknown => l10n.serverCostsMissing,
        BillingKind.metered => l10n.serverMeteredBilling,
        BillingKind.prepaid => l10n.serverDueUnknown,
      },
      < 0 => l10n.r20ServerExpiredShort(-days),
      0 => widget.agenda ? l10n.r25RowToday : l10n.serverDueToday,
      1 when widget.agenda => l10n.r25RowTomorrow,
      _ => widget.agenda ? l10n.r25RowInDays(days) : l10n.serverDueInDays(days),
    };
    final dueColor = p.tone(expiryTone(days)).$1;
    final dueTone = expiryTone(days);
    final Widget dueLabel = widget.agenda
        ? Text(
            due,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 15,
              fontWeight: days != null && days >= 0 && days < 7
                  ? FontWeight.w700
                  : FontWeight.w600,
              color: dueColor,
              fontFeatures: kTabularFigures,
            ),
          )
        : ExpiryPill(due, tone: dueTone);
    final big = MediaQuery.textScalerOf(context).scale(14) > 20;
    final provider = c.providerFor(s);
    final price = _price(context);
    final primary = widget.agenda ? dueLabel : price;
    final secondary = widget.agenda ? price : dueLabel;
    final differences = c.nameDifferences(s);
    final hit = widget.match;
    final subtitleStyle = TextStyle(fontSize: 13, color: p.text2);
    final name = TextSpan(
      children: [
        if ((big || widget.agenda) && s.favorite)
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 4),
              child: Icon(Icons.star_rounded, size: 16, color: p.amberSolid),
            ),
          ),
        TextSpan(
          text: s.name,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: hit?.field == ServerRowField.name ? p.primary : p.text,
          ),
        ),
      ],
    );
    Widget title(TextSpan span) =>
        Text.rich(span, maxLines: big ? 2 : 1, overflow: TextOverflow.ellipsis);
    final showPurpose =
        !widget.agenda &&
        !big &&
        differences == null &&
        s.purpose.isNotEmpty &&
        hit?.field != ServerRowField.purpose;
    final titleLine = !showPurpose
        ? title(name)
        : LayoutBuilder(
            builder: (context, constraints) {
              final candidate = TextSpan(
                children: [
                  name,
                  TextSpan(text: '  ${s.purpose}', style: subtitleStyle),
                ],
              );
              final painter = TextPainter(
                text: TextSpan(
                  style: DefaultTextStyle.of(context).style,
                  children: [candidate],
                ),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                maxLines: 1,
              )..layout(maxWidth: constraints.maxWidth);
              final fits = !painter.didExceedMaxLines;
              painter.dispose();
              return title(fits ? candidate : name);
            },
          );
    final subLine = Row(
      children: [
        Flexible(child: _subtitle(context, differences, big, subtitleStyle)),
        if (s.isDemo) ...[
          const SizedBox(width: 6),
          StatusPill(l10n.serverDemo),
        ],
      ],
    );
    final visibleTags = s.tags.take(3).toList();
    final avatar = widget.agenda
        ? AppDateBlock(date: s.dueDate!, today: c.today, color: dueColor)
        : ProviderLogo(
            ledger: c,
            provider: provider,
            mark: provider == null ? null : serverProviderMark(c, s),
            starred: s.favorite,
          );
    Widget body(bool stacked) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (big && widget.agenda)
          Text(
            '${s.dueDate}',
            style: TextStyle(color: dueColor, fontWeight: FontWeight.w600),
          ),
        titleLine,
        const SizedBox(height: 3),
        subLine,
        if (visibleTags.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 5,
            runSpacing: 4,
            children: [
              for (final tag in visibleTags) AppTagChip('#$tag'),
            ],
          ),
        ],
        if (stacked) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [primary, secondary],
          ),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        // Price and status move below the text on narrow rows or when the
        // text is enlarged; at very large sizes the avatar goes as well.
        final stacked =
            big ||
            box.maxWidth < 340 ||
            MediaQuery.textScalerOf(context).scale(14) > 19;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: big
              ? body(true)
              : Row(
                  children: [
                    avatar,
                    const SizedBox(width: 12),
                    Expanded(child: body(stacked)),
                    if (!stacked) ...[
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: (box.maxWidth * .44).clamp(140, 156),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            primary,
                            const SizedBox(height: 5),
                            secondary,
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    return AppSwipeRow(
      leadingKey: const ValueKey('server-swipe-leading'),
      trailingKey: const ValueKey('server-swipe-trailing'),
      leading: [
        if (widget.agenda && canRecordPayment)
          AppSwipeAction(
            key: ValueKey('server-swipe-payment-${s.id}'),
            color: p.primary,
            icon: Icons.receipt_long_outlined,
            label: l10n.r24RecordPaid,
            semanticLabel: l10n.serverRecordPayment,
            onTap: recordPayment,
          ),
        if (s.primaryAddress.isNotEmpty)
          AppSwipeAction(
            key: ValueKey('server-swipe-address-${s.id}'),
            color: widget.agenda ? p.text2 : p.primary,
            icon: Icons.copy_outlined,
            label: l10n.serverCopyHost,
            onTap: copyHost,
          ),
        if (!widget.agenda && canDuplicate)
          AppSwipeAction(
            key: ValueKey('server-swipe-duplicate-${s.id}'),
            color: p.text2,
            icon: Icons.library_add_outlined,
            label: l10n.r14ServerDuplicate,
            onTap: duplicate,
          ),
      ],
      trailing: [
        if (canSsh)
          AppSwipeAction(
            key: ValueKey('server-swipe-ssh-${s.id}'),
            color: p.primary,
            icon: Icons.terminal_rounded,
            label: 'SSH',
            onTap: openSsh,
          ),
        if (c.canMutate)
          AppSwipeAction(
            key: ValueKey('server-swipe-favorite-${s.id}'),
            color: p.amberSolid,
            icon: s.favorite ? Icons.star_rounded : Icons.star_outline_rounded,
            label: s.favorite ? l10n.r24Unstar : l10n.serverFavorites,
            semanticLabel: s.favorite
                ? l10n.serverRemoveFavorite
                : l10n.serverSetFavorite,
            onTap: () => toggleFavorite(haptic: false),
          ),
      ],
      child: InkWell(
        key: ValueKey('server-${s.id}'),
        onTap: openDetail,
        onLongPress: openMenu,
        child: _content(context),
      ),
    );
  }
}
