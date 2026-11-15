import '../l10n/localized_message.dart';
import '../l10n/locale_preference.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';
import '../core/net_address.dart';
import '../core/ui/ui.dart';
import '../core/value_types.dart';
import '../connections/connection_pages.dart';
import '../connections/sftp_connect_page.dart';
import '../connections/ssh_service.dart' show SshServiceFactory;
import '../connections/tcp_test_page.dart';
import '../finance/calculator_page.dart';
import '../finance/finance_math.dart';
import '../finance/finance_models.dart';
import '../finance/payment_pages.dart';
import '../providers/directory_widgets.dart';
import '../security/host_trust.dart' show normalizedHost;
import '../security/host_trust_pages.dart';
import '../security/security_models.dart' show SshConfiguration;
import '../l10n/generated/app_localizations.dart';
import '../security/ssh_configuration_page.dart';
import '../settings/reminder_page.dart';
import 'hardware_information_card.dart';
import 'ledger_controller.dart';
import 'refresh_failure_notice.dart';
import 'server_add.dart';
import 'server_archive.dart';
import 'server_detail_widgets.dart';
import 'server_duplicate.dart';
import 'server_form.dart';
import 'server_record.dart';
import 'server_resources.dart';

class _ConnectionRowIcon extends StatelessWidget implements AppLeading {
  const _ConnectionRowIcon(this.icon);

  final IconData icon;

  @override
  double get leadingExtent => 24;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: leadingExtent,
    height: 24,
    child: Icon(icon, size: 21, color: context.palette.text2),
  );
}

class ServerDetail extends StatelessWidget {
  const ServerDetail({
    super.key,
    required this.controller,
    required this.id,
    this.sshServiceFactory,
  });
  final LedgerController controller;
  final String id;

  /// Test seam for the SSH/SFTP connection service.
  final SshServiceFactory? sshServiceFactory;

  Future<void> _toggleFavorite(BuildContext context, ServerRecord s) async {
    HapticFeedback.lightImpact();
    try {
      await controller.setFavorite(s, !s.favorite);
    } catch (error) {
      if (context.mounted) {
        showFailure(context, error);
      }
    }
  }

  Future<void> _copyHost(BuildContext context, String address) async {
    try {
      await Clipboard.setData(ClipboardData(text: address));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Builder(
              builder: (context) => Text(context.l10n.serverHostCopied),
            ),
          ),
        );
      }
    } catch (error) {
      if (context.mounted) {
        showFailure(
          context,
          error,
          fallbackMessage: LocalizedText((l10n) => l10n.serverCopyHostFailed),
        );
      }
    }
  }

  Future<void> _openForm(
    BuildContext context,
    ServerRecord s, {
    bool focusHardware = false,
  }) => showAppModal<String>(
    context,
    builder: (_) => ServerForm(
      controller: controller,
      record: s,
      focusHardware: focusHardware,
    ),
  );

  void _push(BuildContext context, Widget page) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: (_) => page));

  void _openCalculator(BuildContext context, ServerRecord s) =>
      _push(context, CalculatorPage(controller: controller, server: s));

  void _openSshConfiguration(BuildContext context, ServerRecord s) =>
      _push(context, SshConfigurationPage(ledger: controller, serverId: s.id));

  Future<void> _offerSshSetup(BuildContext context, ServerRecord s) async {
    final configure = await showAppConfirm(
      context,
      title: LocalizedText((l10n) => l10n.uiDetailNeedSshTitle),
      message: LocalizedText((l10n) => l10n.uiDetailNeedSshMessage(s.name)),
      action: LocalizedText((l10n) => l10n.uiDetailGoConfigure),
    );
    if (configure && context.mounted) {
      _openSshConfiguration(context, s);
    }
  }

  void _showMoreMenu(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final editable = controller.canMutate && !s.archived;
    showAppActionMenu<void>(
      context,
      title: s.name,
      actions: [
        if (s.primaryAddress.isNotEmpty)
          AppMenuAction(
            label: l10n.serverCopyHost,
            onPressed: () => _copyHost(context, s.primaryAddress),
          ),
        if (!s.archived && !s.isDemo)
          AppMenuAction(
            label: l10n.serverConnectSsh,
            onPressed: () => _openSsh(context, s),
          ),
        if (s.billing == BillingKind.prepaid)
          AppMenuAction(
            label: l10n.serverRecordPayment,
            onPressed: () => _recordPayment(context, s),
          ),
        if (editable)
          AppMenuAction(
            label: s.favorite
                ? l10n.serverRemoveFavorite
                : l10n.serverSetFavorite,
            onPressed: () => _toggleFavorite(context, s),
          ),
        if (editable && !s.isDemo)
          AppMenuAction(
            label: l10n.r14ServerDuplicate,
            onPressed: () => addServer(
              context,
              controller,
              template: duplicateServerTemplate(s, l10n),
            ),
          ),
        if (s.billing == BillingKind.prepaid)
          AppMenuAction(
            label: l10n.uiDetailMenuValuation,
            onPressed: () => _openCalculator(context, s),
          ),
        if (editable)
          AppMenuAction(
            label: l10n.serverArchiveLocal,
            destructive: true,
            onPressed: () => confirmAndArchiveServer(
              context,
              controller,
              s,
              popOnSuccess: true,
            ),
          ),
      ],
    );
  }

  /// Share of the current service term that has elapsed, or null when the
  /// term cannot be determined (unknown stays unknown).
  double? _elapsedShare(LedgerDate? start, LedgerDate? due) {
    if (start == null || due == null) return null;
    final total = start.daysUntil(due);
    if (total <= 0) return null;
    return (start.daysUntil(controller.today) / total).clamp(0.0, 1.0);
  }

  String _dueText(BuildContext context, int? days) => days == null
      ? context.l10n.serverDueUnknown
      : days < 0
      ? context.l10n.serverExpiredDays(-days)
      : days == 0
      ? context.l10n.serverDueToday
      : context.l10n.serverDueInDays(days);

  /// Side-by-side layouts need ~300 px of text-scale-normalised width.
  bool _hostShownInHardware(ServerRecord s) {
    final r = s.resources;
    return r != null &&
        (s.host == r.ip || s.host == r.ipv6 || s.host == r.hostname);
  }

  bool _isNarrow(BuildContext context, BoxConstraints box) =>
      box.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 300;

  /// Why a payment cannot be recorded right now, or null when it can.
  String? _paymentBlock(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    if (s.archived) return l10n.uiDetailArchivedUnavailable;
    if (s.billing != BillingKind.prepaid) return l10n.uiDetailNotPrepaid;
    if (!controller.canMutate) return l10n.uiDetailReadOnly;
    if (!canRenew(s)) return l10n.uiDetailCannotRenew;
    return null;
  }

  void _recordPayment(BuildContext context, ServerRecord s) {
    final block = _paymentBlock(context, s);
    if (block != null) {
      showAppToast(context, block);
      return;
    }
    showAppModal<bool>(
      context,
      builder: (_) => PaymentForm(controller: controller, server: s),
    );
  }

  /// Payment records, remaining-value estimate and reminder rows. Recording
  /// a payment is the "+" on the
  /// payment-records row; when it is unavailable it looks dimmed and a tap
  /// explains why.
  Widget? _costRows(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final p = context.palette;
    final rule = controller.reminderFor(s.id);
    final block = _paymentBlock(context, s);
    final rows = <Widget>[
      if (s.billing == BillingKind.prepaid) ...[
        AppRow(
          key: const ValueKey('server-payments'),
          icon: Icons.receipt_long_outlined,
          title: l10n.uiDetailPayments,
          trailing: AppNavButton.icon(
            Icons.add_circle_outline_rounded,
            key: const ValueKey('server-quick-payment'),
            bare: true,
            tooltip: l10n.uiDetailQuickPayment,
            color: block == null ? null : p.text3,
            onPressed: () => _recordPayment(context, s),
          ),
          chevron: true,
          onTap: () => _push(
            context,
            PaymentListPage(controller: controller, serverId: s.id),
          ),
        ),
        AppRow(
          key: const ValueKey('server-valuation'),
          icon: Icons.calculate_outlined,
          title: l10n.uiDetailValuation,
          chevron: true,
          enabled: !controller.refreshFailed,
          onTap: () => _openCalculator(context, s),
        ),
      ],
      if (rule != null)
        AppRow(
          key: const ValueKey('server-reminder'),
          icon: Icons.notifications_none_rounded,
          title: l10n.serverReminderPlan,
          subtitle:
              '${usagePlanLabel(rule.usagePlan, l10n: l10n)} · ${rule.enabled ? '${reminderDaysLabel(rule.leadDays, l10n: l10n)} · ${reminderTime(rule.minuteOfDay)}' : l10n.serverRemindersOff}',
          chevron: true,
          onTap: () => _push(
            context,
            ReminderPage(controller: controller, serverId: s.id),
          ),
        ),
    ];
    return rows.isEmpty ? null : AppSection(topSpacing: 12, children: rows);
  }

  bool _connectionDimmed(ServerRecord s) =>
      s.archived ||
      s.isDemo ||
      (controller.security.configFor(s.id) == null &&
          !controller.security.needsReload);

  bool _readyToConnect(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    if (s.archived || s.isDemo) {
      showAppToast(
        context,
        s.archived ? l10n.uiDetailArchivedUnavailable : l10n.serverDemoWarning,
      );
      return false;
    }
    // While the security store is reloading, let the target page decide.
    if (controller.security.configFor(s.id) == null &&
        !controller.security.needsReload) {
      _offerSshSetup(context, s);
      return false;
    }
    return true;
  }

  void _openSsh(BuildContext context, ServerRecord s, {bool power = false}) {
    if (!_readyToConnect(context, s)) return;
    _push(
      context,
      SshConnectPage(
        ledger: controller,
        initialServerId: s.id,
        powerMode: power,
      ),
    );
  }

  void _openSftp(BuildContext context, ServerRecord s) {
    if (!_readyToConnect(context, s)) return;
    unawaited(
      openSftpForServer(
        context,
        ledger: controller,
        serverId: s.id,
        serviceFactory: sshServiceFactory,
      ),
    );
  }

  Widget _primaryConnections(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final opacity = _connectionDimmed(s) ? .45 : 1.0;
    final ssh = Opacity(
      opacity: opacity,
      child: AppButton(
        key: const ValueKey('server-quick-ssh'),
        label: l10n.uiDetailQuickSsh,
        icon: Icons.terminal_rounded,
        expand: true,
        onPressed: () => _openSsh(context, s),
      ),
    );
    final sftp = Opacity(
      opacity: opacity,
      child: AppButton(
        key: const ValueKey('server-sftp'),
        label: l10n.r3SftpTitle,
        icon: Icons.folder_open_rounded,
        kind: AppButtonKind.tonal,
        expand: true,
        onPressed: () => _openSftp(context, s),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: LayoutBuilder(
        builder: (context, box) => _isNarrow(context, box)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [ssh, const SizedBox(height: 10), sftp],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: ssh),
                  const SizedBox(width: 10),
                  Expanded(child: sftp),
                ],
              ),
      ),
    );
  }

  /// TCP and power remain available alongside the connection settings.
  List<Widget> _controlRows(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final blocked = s.archived || s.isDemo;
    final config = controller.security.configFor(s.id);
    return [
      DetailRowFrame(
        dimmed: blocked,
        child: AppRow(
          key: const ValueKey('server-quick-tcp'),
          icon: Icons.monitor_heart_outlined,
          title: l10n.serverTcpTest,
          chevron: true,
          onTap: () {
            if (blocked) {
              showAppToast(
                context,
                s.archived
                    ? l10n.uiDetailArchivedUnavailable
                    : l10n.serverDemoWarning,
              );
              return;
            }
            _push(
              context,
              TcpTestPage(
                ledger: controller,
                initialHost: s.primaryAddress,
                initialPort: config?.port ?? 22,
              ),
            );
          },
        ),
      ),
      DetailRowFrame(
        dimmed: _connectionDimmed(s),
        child: AppRow(
          key: const ValueKey('server-quick-power'),
          icon: Icons.power_settings_new_rounded,
          iconColor: AppTints.red,
          title: l10n.uiDetailQuickPower,
          destructive: true,
          chevron: true,
          onTap: () => _openSsh(context, s, power: true),
        ),
      ),
    ];
  }

  Widget _costSection(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final p = context.palette;
    final editable = controller.canMutate && !s.archived;
    final money = s.money;
    final TextStyle amountStyle = TextStyle(
      fontSize: 32,
      height: 1.15,
      fontWeight: FontWeight.w700,
      color: p.text,
      fontFeatures: kTabularFigures,
    );
    final unknownAmount = Text(
      l10n.serverUnknown,
      style: amountStyle.copyWith(fontSize: 26, color: p.text3),
    );
    Widget amountBlock(String label) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: p.text2)),
        const SizedBox(height: 4),
        money == null
            ? unknownAmount
            : FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(money.formatted, style: amountStyle),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(
                        s.currency,
                        style: TextStyle(fontSize: 14, color: p.text2),
                      ),
                    ),
                  ],
                ),
              ),
      ],
    );

    final footnotes = <String>[];
    final Widget card;
    switch (s.billing) {
      case BillingKind.unknown:
        final fillIn = AppButton(
          key: const ValueKey('server-fill-costs'),
          label: l10n.uiDetailFillIn,
          kind: AppButtonKind.tonal,
          compact: true,
          onPressed: editable ? () => _openForm(context, s) : null,
        );
        final message = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.serverCostsMissing,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(
              l10n.serverUnknownCostHelp,
              style: TextStyle(fontSize: 13, height: 1.35, color: p.text2),
            ),
          ],
        );
        const icon = AppIconSquare(
          icon: Icons.warning_amber_rounded,
          color: AppTints.amber,
          size: 38,
        );
        card = AppCard(
          child: LayoutBuilder(
            builder: (context, box) => _isNarrow(context, box)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          icon,
                          const SizedBox(width: 12),
                          Expanded(child: message),
                        ],
                      ),
                      const SizedBox(height: 12),
                      fillIn,
                    ],
                  )
                : Row(
                    children: [
                      icon,
                      const SizedBox(width: 12),
                      Expanded(child: message),
                      const SizedBox(width: 10),
                      fillIn,
                    ],
                  ),
          ),
        );
      case BillingKind.metered:
        footnotes.add(l10n.serverMeteredValueHelp);
        card = AppCard(
          child: LayoutBuilder(
            builder: (context, box) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: amountBlock(l10n.serverMonthlyEstimate)),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .5),
                  child: StatusPill(l10n.serverMeteredBilling),
                ),
              ],
            ),
          ),
        );
      case BillingKind.prepaid:
        final valuation = serverValuation(
          s,
          controller.periodsFor(s.id),
          controller.today,
        );
        final days = controller.dueIn(s);
        final tone = expiryTone(days);
        final start = s.startDate ?? valuation?.activePeriod.start;
        final elapsed = _elapsedShare(start, s.dueDate);
        final metrics = <AppMetric>[];
        if (valuation == null) {
          footnotes.add(l10n.serverUnknownValueHelp);
        } else {
          final amount = valuation.amount;
          metrics.addAll([
            AppMetric(label: l10n.r2DetailMetricValue, value: amount.formatted),
            AppMetric(
              label: l10n.r2DetailMetricDays,
              value: l10n.financeDaysValue(valuation.remainingDays),
            ),
            AppMetric(
              label: l10n.r2DetailMetricDaily,
              value:
                  '${currencySymbol(amount.currency)}'
                  '${formatRational(valuation.dailyMinor, digits: 4)}',
            ),
          ]);
          if (valuation.futurePeriods > 0) {
            footnotes.add(
              l10n.financeFuturePeriodsNote(valuation.futurePeriods),
            );
          }
          if (valuation.inferred) footnotes.add(l10n.financeInferredPeriods);
        }
        footnotes.insert(0, l10n.serverRenewalValueHelp);
        final dateStyle = TextStyle(
          fontSize: 13,
          color: p.text2,
          fontFeatures: kTabularFigures,
        );
        final amount = amountBlock(
          '${l10n.serverRenewalAmount} · ${l10n.serverMonths(s.cycleMonths)}',
        );
        final duePill = ExpiryPill(_dueText(context, days), tone: tone);
        final dueLabel = Text(
          l10n.uiDetailDueOn(s.dueDate?.toString() ?? l10n.serverUnknown),
          style: dateStyle,
        );
        final startLabel = Text(
          start?.toString() ?? l10n.serverUnknown,
          style: dateStyle,
        );
        card = AppCard(
          child: LayoutBuilder(
            builder: (context, box) {
              final narrow = _isNarrow(context, box);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (narrow) ...[
                    amount,
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: duePill,
                    ),
                  ] else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: amount),
                        const SizedBox(width: 8),
                        // Not Flexible: a flex sibling would split the row
                        // evenly and leave the pill floating mid-card.
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * .5,
                          ),
                          child: duePill,
                        ),
                      ],
                    ),
                  const SizedBox(height: 14),
                  if (elapsed != null) ...[
                    AppProgressBar(
                      value: elapsed,
                      tone: tone == AppTone.neutral ? AppTone.blue : tone,
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (narrow)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        startLabel,
                        const SizedBox(height: 2),
                        dueLabel,
                      ],
                    )
                  else
                    Row(
                      children: [
                        Expanded(child: startLabel),
                        const SizedBox(width: 8),
                        dueLabel,
                      ],
                    ),
                  if (metrics.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Divider(height: 1, thickness: .5, color: p.separator),
                    const SizedBox(height: 12),
                    AppMetricStrip(metrics: metrics),
                  ],
                ],
              );
            },
          ),
        );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DetailSectionHeader(l10n.serverCostExpiry),
        card,
        if (footnotes.isNotEmpty)
          DetailFootnote(footnotes.join('\n'), top: 7, padding: 32),
        OrphanTermBanner(controller: controller, server: s),
      ],
    );
  }

  /// Host-trust key of a stored address (any spelling of one IPv6 matches).
  static String _trustKey(String host) {
    try {
      return normalizedHost(host);
    } catch (_) {
      return host.toLowerCase();
    }
  }

  String _sshSubtitle(AppLocalizations l10n, SshConfiguration config) {
    final base = formatUserHostPort(config.username, config.host, config.port);
    final proxy = controller.security.proxyById(config.proxyId);
    return proxy == null ? base : '$base · ${l10n.r13ProxyVia(proxy.name)}';
  }

  Widget _basicInfoSection(BuildContext context, ServerRecord s, String group) {
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, box) {
        Widget field(String label, String value, {String? placeholder}) {
          if (!_isNarrow(context, box)) {
            return AppKeyValueRow(
              label: label,
              value: value,
              placeholder: placeholder,
            );
          }
          final p = context.palette;
          final empty = value.isEmpty;
          return AppRow.custom(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(fontSize: 16, height: 1.3, color: p.text),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    empty ? (placeholder ?? '—') : value,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      color: empty ? p.text3 : p.text2,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return AppSection(
          header: l10n.serverBasicInfo,
          children: [
            field(
              l10n.serverOperatingSystem,
              s.os,
              placeholder: l10n.serverNotEntered,
            ),
            field(l10n.serverGroup, group),
            field(
              l10n.uiDetailPurpose,
              s.purpose,
              placeholder: l10n.serverNotEntered,
            ),
            field(
              l10n.uiDetailRegion,
              s.region,
              placeholder: l10n.serverNotEntered,
            ),
          ],
        );
      },
    );
  }

  Widget _connectionSection(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final config = controller.security.configFor(s.id);
    final trusted =
        config != null &&
        controller.security.hostTrusts.any(
          (t) => t.port == config.port && t.host == _trustKey(config.host),
        );
    return LayoutBuilder(
      builder: (context, box) {
        Widget connectionRow({
          required Key key,
          required IconData icon,
          required String title,
          String? subtitle,
          String? value,
          int valueMaxLines = 1,
          VoidCallback? onTap,
        }) {
          if (!_isNarrow(context, box)) {
            return AppRow(
              key: key,
              icon: icon,
              title: title,
              subtitle: subtitle,
              value: value,
              valueMaxLines: valueMaxLines,
              chevron: true,
              onTap: onTap,
            );
          }
          final p = context.palette;
          return AppRow.custom(
            key: key,
            leading: _ConnectionRowIcon(icon),
            chevron: true,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(fontSize: 16, height: 1.3, color: p.text),
                  ),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: p.text2,
                        ),
                      ),
                    ),
                  if (value != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        value,
                        style: TextStyle(fontSize: 15, color: p.text2),
                      ),
                    ),
                ],
              ),
            ),
          );
        }

        return AppSection(
          header: l10n.serverConnectionsControl,
          footer: l10n.serverConnectionSafety,
          children: [
            connectionRow(
              key: const ValueKey('server-ssh-settings'),
              icon: Icons.terminal_rounded,
              title: l10n.serverSshSettings,
              subtitle: config == null
                  ? l10n.serverSshSettingsDescription
                  : _sshSubtitle(l10n, config),
              value: config == null ? l10n.uiDetailNotConfigured : null,
              onTap: s.archived
                  ? null
                  : () => _openSshConfiguration(context, s),
            ),
            connectionRow(
              key: const ValueKey('server-host-key'),
              icon: Icons.shield_outlined,
              title: l10n.uiDetailHostKey,
              value: trusted
                  ? l10n.uiDetailHostKeyTrusted
                  : l10n.uiDetailHostKeyFirstUse,
              valueMaxLines: 2,
              onTap: () => _push(context, HostTrustPage(ledger: controller)),
            ),
            ..._controlRows(context, s),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, controller.security]),
    builder: (context, _) {
      final l10n = context.l10n;
      final s = controller.byId(id);
      if (s == null) {
        return AppScaffold(
          title: l10n.serverDetails,
          largeTitle: false,
          children: [
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(child: Text(l10n.serverRecordUnavailable)),
            ),
          ],
        );
      }
      final p = context.palette;
      final editable = controller.canMutate && !s.archived;
      final provider = controller.providers
          .where((x) => x.id == s.providerId)
          .firstOrNull;
      final groupName = controller.groupName(s.groupId, l10n: l10n);
      final subtitle = [
        s.purpose,
        serverProviderLabel(context, controller, s),
        s.region,
      ].where((e) => e.isNotEmpty).join(' · ');
      return AppScaffold(
        title: s.name,
        largeTitle: false,
        revealTitleOnScroll: true,
        actions: [
          AppNavButton.icon(
            s.favorite ? Icons.star_rounded : Icons.star_outline_rounded,
            tooltip: s.favorite
                ? l10n.serverRemoveFavorite
                : l10n.serverSetFavorite,
            color: s.favorite ? p.amberSolid : null,
            onPressed: editable ? () => _toggleFavorite(context, s) : null,
          ),
          AppNavButton.text(
            l10n.serverEdit,
            onPressed: editable ? () => _openForm(context, s) : null,
          ),
          AppNavButton.icon(
            Icons.more_horiz_rounded,
            tooltip: l10n.serverMoreActions,
            onPressed: editable ? () => _showMoreMenu(context, s) : null,
          ),
        ],
        children: [
          if (controller.refreshFailed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: RefreshFailureNotice(controller: controller),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ProviderLogo(
                  ledger: controller,
                  provider: provider,
                  mark: provider == null
                      ? null
                      : serverProviderMark(controller, s),
                  size: 60,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 26,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          color: p.text,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.3,
                            color: p.text2,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (s.isDemo)
            AppBanner(
              tone: AppTone.amber,
              icon: Icons.info_outline_rounded,
              text: l10n.serverDemoWarning,
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            ),
          Padding(
            key:
                s.host.isNotEmpty &&
                    s.host == s.primaryAddress &&
                    !_hostShownInHardware(s)
                ? const ValueKey('server-saved-address')
                : const ValueKey('server-primary-address'),
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (s.host.isNotEmpty &&
                          s.host == s.primaryAddress &&
                          !_hostShownInHardware(s))
                        Text(
                          l10n.r7DetailSavedAddress,
                          style: TextStyle(fontSize: 13, color: p.text2),
                        ),
                      Text(
                        s.primaryAddress.isEmpty
                            ? l10n.serverNotEntered
                            : s.primaryAddress,
                        style: kMonoTextStyle.copyWith(
                          fontSize: 15,
                          color: s.primaryAddress.isEmpty ? p.text3 : p.text,
                        ),
                      ),
                    ],
                  ),
                ),
                if (s.primaryAddress.isNotEmpty)
                  IconButton(
                    key: s.host == s.primaryAddress && !_hostShownInHardware(s)
                        ? const ValueKey('server-saved-address-copy')
                        : const ValueKey('server-copy-host'),
                    tooltip: l10n.serverCopyHost,
                    icon: const Icon(Icons.copy_outlined),
                    color: p.primary,
                    onPressed: () => _copyHost(context, s.primaryAddress),
                  ),
              ],
            ),
          ),
          _primaryConnections(context, s),
          _costSection(context, s),
          _HardwareSection(
            resources: s.resources,
            onEdit: editable
                ? () => _openForm(context, s, focusHardware: true)
                : null,
          ),
          ?_costRows(context, s),
          _connectionSection(context, s),
          // A different legacy host is still accessible alongside the primary
          // address and the complete hardware fields.
          if (s.host.isNotEmpty &&
              s.host != s.primaryAddress &&
              !_hostShownInHardware(s))
            AppCard(
              key: const ValueKey('server-saved-address'),
              margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
              child: LayoutBuilder(
                builder: (context, box) {
                  final label = Text(
                    l10n.r7DetailSavedAddress,
                    style: TextStyle(fontSize: 13, color: p.text2),
                  );
                  final host = Text(
                    s.host,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: kMonoTextStyle.copyWith(fontSize: 15, color: p.text),
                  );
                  final copy = Tooltip(
                    message: l10n.serverCopyHost,
                    child: AppButton(
                      key: const ValueKey('server-saved-address-copy'),
                      label: l10n.uiDetailCopy,
                      icon: Icons.copy_outlined,
                      kind: AppButtonKind.tonal,
                      compact: true,
                      onPressed: () => _copyHost(context, s.host),
                    ),
                  );
                  if (_isNarrow(context, box)) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: label),
                            const SizedBox(width: 8),
                            copy,
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6, right: 8),
                          child: host,
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      label,
                      const SizedBox(width: 10),
                      Expanded(child: host),
                      const SizedBox(width: 8),
                      copy,
                    ],
                  );
                },
              ),
            ),
          _basicInfoSection(context, s, groupName),
          ServerProviderCard(controller: controller, server: s),
          if (s.notes.isNotEmpty) ...[
            DetailSectionHeader(l10n.serverNotes),
            AppCard(
              child: SelectableText(
                s.notes,
                style: const TextStyle(fontSize: 15, height: 1.5),
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
            child: Text(
              l10n.serverSavedMetadata(
                (s.updatedAt.toLocal().toString().substring(0, 16)).toString(),
                (s.id).toString(),
              ),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.5, color: p.text3),
            ),
          ),
        ],
      );
    },
  );
}

/// The compact summary is always visible; the complete optional hardware and
/// address fields remain available in place without opening another route.
class _HardwareSection extends StatefulWidget {
  const _HardwareSection({required this.resources, required this.onEdit});
  final ServerResources? resources;
  final VoidCallback? onEdit;

  @override
  State<_HardwareSection> createState() => _HardwareSectionState();
}

class _HardwareSectionState extends State<_HardwareSection> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    final data = widget.resources;
    String bytes(int? value) => value == null
        ? l10n.serverNotEntered
        : ServerResources.formatBytes(value);
    final parts = [
      data?.vcpu == null ? 'vCPU —' : '${data!.vcpu} vCPU',
      '${l10n.resourceMemoryCapacity} ${bytes(data?.ramBytes)}',
      '${l10n.resourceDiskCapacity} ${bytes(data?.diskBytes)}',
    ];
    final period = ServerResources.trafficPeriodsFor(
      l10n,
    )[data?.trafficPeriodMonths];
    final traffic = data?.trafficUnlimited == true
        ? l10n.resourceUnlimitedTraffic
        : data?.trafficBytes == null
        ? '${l10n.resourceTrafficQuotaLabel} ${l10n.serverNotEntered}'
        : '${l10n.resourceTrafficQuota(bytes(data?.trafficBytes))} / '
              '${period ?? l10n.resourcePeriodNotSet}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DetailSectionHeader(
          l10n.resourceHardware,
          action: TextButton(
            key: const ValueKey('server-hardware-expand'),
            onPressed: () => setState(() => expanded = !expanded),
            child: Text(expanded ? l10n.uiFormCollapse : l10n.uiFormExpand),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: LayoutBuilder(
            builder: (context, box) => Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                for (final part in parts)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth),
                    child: Text(
                      part,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: p.text),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Text(traffic, style: context.footnoteStyle),
        ),
        if (expanded) ...[
          DetailSectionHeader(
            l10n.resourceHardware,
            action: AppLinkButton(
              label: l10n.serverEditHardware,
              onPressed: widget.onEdit,
            ),
          ),
          HardwareInformationCard(data),
        ],
      ],
    );
  }
}
