import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../connections/connection_pages.dart';
import '../connections/sftp_connect_page.dart';
import '../connections/ssh_service.dart' show SshServiceFactory;
import '../connections/tcp_test_page.dart';
import '../core/app_theme.dart';
import '../core/net_address.dart';
import '../core/ui/ui.dart';
import '../finance/calculator_page.dart';
import '../finance/finance_math.dart';
import '../finance/finance_models.dart';
import '../finance/payment_pages.dart';
import '../l10n/locale_preference.dart';
import '../l10n/localized_message.dart';
import '../providers/directory_widgets.dart';
import '../security/host_trust_pages.dart';
import '../security/ssh_configuration_page.dart';
import '../settings/reminder_page.dart';
import '../settings/reminder_scheduler.dart';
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

class ServerDetail extends StatelessWidget {
  const ServerDetail({
    super.key,
    required this.controller,
    required this.id,
    this.sshServiceFactory,
  });
  final LedgerController controller;
  final String id;
  final SshServiceFactory? sshServiceFactory;

  Future<void> _toggleFavorite(BuildContext context, ServerRecord s) async {
    HapticFeedback.lightImpact();
    try {
      await controller.setFavorite(s, !s.favorite);
    } catch (error) {
      if (context.mounted) showFailure(context, error);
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

  void _showMoreMenu(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    showAppActionMenu<void>(
      context,
      title: s.name,
      actions: [
        if (s.primaryAddress.isNotEmpty)
          AppMenuAction(
            label: l10n.serverCopyHost,
            onPressed: () => _copyHost(context, s.primaryAddress),
          ),
        AppMenuAction(
          label: s.favorite
              ? l10n.serverRemoveFavorite
              : l10n.serverSetFavorite,
          onPressed: () => _toggleFavorite(context, s),
        ),
        if (!s.isDemo)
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

  bool _isNarrow(BuildContext context, BoxConstraints box) =>
      box.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 300;

  String _hostKey(String host) =>
      NetAddress.tryParse(host.trim())?.host ?? host;

  Widget _connections(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final p = context.palette;
    final security = controller.security;
    final blocked = s.archived || s.isDemo;
    final config = security.needsReload ? null : security.configFor(s.id);
    final primary = s.primaryAddress;
    final targetHost = config == null ? null : _hostKey(config.host);
    final shared =
        targetHost != null &&
        primary.isNotEmpty &&
        _hostKey(primary) == targetHost;
    final savedHost = s.host.isEmpty ? null : _hostKey(s.host);
    final legacy =
        savedHost != null &&
        ![
          s.resources?.ip,
          s.resources?.ipv6,
          s.resources?.hostname,
        ].whereType<String>().any((a) => _hostKey(a) == savedHost);
    final savedOnly = legacy && s.host == primary;
    final sharedLegacy = legacy && !savedOnly && savedHost == targetHost;
    final sharedLabel = sharedLegacy
        ? '${l10n.r7DetailSavedAddress} · ${l10n.r22DetailTarget}'
        : shared
        ? l10n.r22DetailShared
        : l10n.r22DetailTarget;
    final proxy = security.proxyById(config?.proxyId);
    final route = config?.proxyId == null
        ? l10n.r13ProxyDirect
        : proxy == null
        ? l10n.r13ProxyMissing
        : l10n.r13ProxyVia(proxy.name);
    final credential = security.credentials
        .where((item) => item.id == config?.credentialId)
        .firstOrNull;
    final missingProxy = config?.proxyId != null && proxy == null;
    final target = config == null
        ? null
        : formatUserHostPort(config.username, targetHost!, config.port);
    void configure() => _openSshConfiguration(context, s);

    Widget copy(String host, bool saved) => IconButton(
      key: ValueKey(saved ? 'server-saved-address-copy' : 'server-copy-host'),
      tooltip: l10n.serverCopyHost,
      icon: const Icon(Icons.copy_outlined, size: 19),
      color: p.text2,
      onPressed: () => _copyHost(context, host),
    );
    Widget address(String host, bool saved) => Padding(
      key: ValueKey(saved ? 'server-saved-address' : 'server-primary-address'),
      padding: const EdgeInsets.only(left: 16, right: 4),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 3,
              children: [
                Text(
                  saved && !savedOnly
                      ? l10n.r7DetailSavedAddress
                      : l10n.r22DetailLedger,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  host,
                  style: kMonoTextStyle.copyWith(fontSize: 15, color: p.text),
                ),
              ],
            ),
          ),
          copy(host, saved),
        ],
      ),
    );
    final ssh = AppButton(
      key: const ValueKey('server-quick-ssh'),
      label: l10n.r22DetailSsh,
      icon: Icons.terminal_rounded,
      expand: true,
      onPressed: blocked || config == null
          ? null
          : () => _push(
              context,
              SshConnectPage(ledger: controller, initialServerId: s.id),
            ),
    );
    final sftp = AppButton(
      key: const ValueKey('server-sftp'),
      label: blocked || credential != null
          ? l10n.r22DetailSftp
          : l10n.r22DetailSftpCredential,
      icon: Icons.folder_open_rounded,
      kind: AppButtonKind.tonal,
      expand: true,
      onPressed: blocked || config == null || missingProxy
          ? null
          : credential == null
          ? configure
          : () => openSftpForServer(
              context,
              ledger: controller,
              snapshot: (config: config, credential: credential, proxy: proxy),
              serviceFactory: sshServiceFactory,
            ),
    );
    return AppSection(
      topSpacing: 0,
      children: [
        if (primary.isNotEmpty && !shared) address(primary, savedOnly),
        if (legacy && !savedOnly && !sharedLegacy) address(s.host, true),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (target != null) ...[
                Row(
                  key: shared || sharedLegacy
                      ? ValueKey(
                          savedOnly || sharedLegacy
                              ? 'server-saved-address'
                              : 'server-primary-address',
                        )
                      : null,
                  children: [
                    Expanded(
                      child: InkWell(
                        key: blocked
                            ? null
                            : const ValueKey('server-ssh-settings'),
                        onTap: blocked ? null : configure,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 8,
                              runSpacing: 3,
                              children: [
                                Text(
                                  '$sharedLabel · $route',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: p.text2,
                                  ),
                                ),
                                if (!blocked)
                                  Text(
                                    l10n.r22DetailConfigure,
                                    style: TextStyle(
                                      fontSize: 15,
                                      color: p.primary,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              target,
                              textDirection: TextDirection.ltr,
                              style: kMonoTextStyle.copyWith(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: p.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (shared) copy(primary, savedOnly),
                    if (sharedLegacy) copy(s.host, true),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              if (blocked)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    s.archived
                        ? l10n.uiDetailArchivedUnavailable
                        : l10n.serverDemoWarning,
                    style: context.footnoteStyle,
                  ),
                ),
              if (!blocked && config == null) ...[
                if (security.needsReload) Text(l10n.securityReadFailed),
                AppButton(
                  key: const ValueKey('server-ssh-settings'),
                  label: security.needsReload
                      ? l10n.securityReloadSaved
                      : l10n.r22DetailSetup,
                  icon: Icons.terminal_rounded,
                  expand: true,
                  onPressed: security.needsReload ? security.reload : configure,
                ),
              ] else
                LayoutBuilder(
                  builder: (context, box) =>
                      _isNarrow(context, box) ||
                          (!blocked && credential == null)
                      ? Column(
                          children: [ssh, const SizedBox(height: 10), sftp],
                        )
                      : Row(
                          children: [
                            Expanded(child: ssh),
                            const SizedBox(width: 10),
                            Expanded(child: sftp),
                          ],
                        ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _security(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final security = controller.security;
    final config = security.needsReload ? null : security.configFor(s.id);
    final targetHost = config == null ? null : _hostKey(config.host);
    final trusted =
        config != null &&
        security.hostTrusts.any(
          (t) => t.port == config.port && t.host == targetHost,
        );
    final blocked = s.archived || s.isDemo;
    return AppSection(
      header: l10n.r22DetailSecurity,
      footer: l10n.serverConnectionSafety,
      topSpacing: 14,
      children: [
        AppRow(
          key: const ValueKey('server-host-key'),
          icon: Icons.shield_outlined,
          title: l10n.uiDetailHostKey,
          subtitle: trusted
              ? l10n.uiDetailHostKeyTrusted
              : l10n.uiDetailHostKeyFirstUse,
          chevron: true,
          onTap: () => _push(context, HostTrustPage(ledger: controller)),
        ),
        AppRow(
          key: const ValueKey('server-quick-tcp'),
          icon: Icons.cable_outlined,
          title: l10n.serverTcpTest,
          enabled: !blocked,
          chevron: !blocked,
          onTap: blocked
              ? null
              : () => _push(
                  context,
                  TcpTestPage(
                    ledger: controller,
                    initialHost: s.primaryAddress,
                    initialPort: config?.port ?? 22,
                  ),
                ),
        ),
        AppRow(
          key: const ValueKey('server-quick-power'),
          icon: Icons.power_settings_new_rounded,
          iconColor: AppTints.red,
          title: l10n.uiDetailQuickPower,
          destructive: true,
          subtitle: !blocked && config == null
              ? (security.needsReload
                    ? l10n.securityReadFailed
                    : l10n.r22DetailSetup)
              : null,
          enabled: !blocked && !security.needsReload,
          chevron: !blocked && !security.needsReload,
          onTap: blocked || security.needsReload
              ? null
              : config == null
              ? () => _openSshConfiguration(context, s)
              : () => _push(
                  context,
                  SshConnectPage(
                    ledger: controller,
                    initialServerId: s.id,
                    powerMode: true,
                  ),
                ),
        ),
      ],
    );
  }

  String _dueText(BuildContext context, int days) => days < 0
      ? context.l10n.serverExpiredDays(-days)
      : days == 0
      ? context.l10n.serverDueToday
      : context.l10n.r23DetailDaysLeft(days);

  void _recordPayment(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final reason = s.archived
        ? l10n.uiDetailArchivedUnavailable
        : !controller.canMutate
        ? l10n.uiDetailReadOnly
        : !canRenew(s)
        ? l10n.uiDetailCannotRenew
        : null;
    if (reason != null) {
      showAppToast(context, reason);
      return;
    }
    showAppModal<bool>(
      context,
      builder: (_) => PaymentForm(controller: controller, server: s),
    );
  }

  Widget _termDetails(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final valuation = serverValuation(
      s,
      controller.periodsFor(s.id),
      controller.today,
    );
    final start = s.startDate ?? valuation?.activePeriod.start;
    final due = s.dueDate;
    final notes = [
      l10n.serverRenewalValueHelp,
      if (valuation == null) l10n.serverUnknownValueHelp,
      if (valuation != null && valuation.futurePeriods > 0)
        l10n.financeFuturePeriodsNote(valuation.futurePeriods),
      if (valuation?.inferred == true) l10n.financeInferredPeriods,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${l10n.serverStartDate} · ${start ?? l10n.serverUnknown}',
                style: context.footnoteStyle,
              ),
              if (start != null && due != null && start.daysUntil(due) > 0) ...[
                const SizedBox(height: 8),
                AppProgressBar(
                  value:
                      (start.daysUntil(controller.today) / start.daysUntil(due))
                          .clamp(0.0, 1.0),
                  tone: AppTone.blue,
                ),
              ],
              if (valuation != null) ...[
                const SizedBox(height: 12),
                AppMetricStrip(
                  metrics: [
                    AppMetric(
                      label: l10n.r2DetailMetricValue,
                      value: valuation.amount.formatted,
                    ),
                    AppMetric(
                      label: l10n.r2DetailMetricDays,
                      value: l10n.financeDaysValue(valuation.remainingDays),
                    ),
                    AppMetric(
                      label: l10n.r2DetailMetricDaily,
                      value:
                          '${currencySymbol(valuation.amount.currency)}${formatRational(valuation.dailyMinor, digits: 4)}',
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Text(notes.join('\n'), style: context.footnoteStyle),
            ],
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
    );
  }

  Widget _costSection(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final p = context.palette;
    if (s.billing == BillingKind.unknown) {
      final editable = controller.canMutate && !s.archived;
      return AppSection(
        children: [
          AppRow(
            key: const ValueKey('server-fill-costs'),
            title: l10n.serverCostsMissing,
            subtitle: l10n.serverUnknownCostHelp,
            value: editable ? l10n.uiDetailFillIn : null,
            valueMaxLines: 2,
            chevron: editable,
            onTap: editable ? () => _openForm(context, s) : null,
          ),
        ],
      );
    }
    final prepaid = s.billing == BillingKind.prepaid;
    final days = controller.dueIn(s);
    final money = s.money;
    return AppSection(
      header: prepaid ? l10n.r22DetailTerm : l10n.serverMeteredBilling,
      topSpacing: 16,
      headerAction: prepaid
          ? Text(
              s.cycleMonths == 12
                  ? l10n.serverEveryYear
                  : l10n.serverEveryMonths(s.cycleMonths),
              style: context.footnoteStyle,
            )
          : null,
      footer: prepaid ? null : l10n.serverMeteredValueHelp,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (prepaid)
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 5,
                  children: [
                    Text(
                      s.dueDate == null
                          ? l10n.serverDueUnknown
                          : l10n.uiDetailDueOn(s.dueDate.toString()),
                      style: TextStyle(
                        fontSize: 15,
                        color: p.text2,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    if (days != null)
                      ExpiryPill(
                        _dueText(context, days),
                        tone: expiryTone(days),
                      ),
                  ],
                ),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    money?.formatted ?? l10n.serverUnknown,
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: p.text,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  if (money != null)
                    Text(s.currency, style: context.footnoteStyle),
                  Text(
                    prepaid
                        ? l10n.serverRenewalAmount
                        : l10n.serverMonthlyEstimate,
                    style: TextStyle(fontSize: 14, color: p.text2),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (prepaid) ...[
          AppRow.custom(
            key: const ValueKey('server-quick-payment'),
            chevron: true,
            onTap: () => _recordPayment(context, s),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                l10n.serverRecordPayment,
                style: TextStyle(
                  color: p.primary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          DetailDisclosure(
            rowKey: const ValueKey('server-term-expand'),
            title: l10n.r22DetailValuation,
            builder: (context) => _termDetails(context, s),
          ),
          AppRow(
            key: const ValueKey('server-payments'),
            title: l10n.uiDetailPayments,
            chevron: true,
            onTap: () => _push(
              context,
              PaymentListPage(controller: controller, serverId: s.id),
            ),
          ),
        ],
      ],
    );
  }

  String? _reminderIssue(BuildContext context, ServerRecord s) {
    final scheduler = controller.reminders;
    final l10n = context.l10n;
    if (s.archived ||
        s.isDemo ||
        s.billing != BillingKind.prepaid ||
        s.dueDate == null) {
      return null;
    }
    switch (scheduler.state) {
      case ReminderSyncState.denied:
        return l10n.r22DetailDenied;
      case ReminderSyncState.failed:
        return l10n.r22DetailFailed;
      case ReminderSyncState.unsupported:
        return l10n.r22DetailUnsupported;
      case ReminderSyncState.ready:
        final uncovered = scheduler.notCovered
            .where((item) => item.serverId == s.id)
            .length;
        if (uncovered == 0) return null;
        return l10n.r22DetailCoverage(
          scheduler.planned.where((item) => item.serverId == s.id).length,
          uncovered,
        );
      case ReminderSyncState.idle:
      case ReminderSyncState.syncing:
        return null;
    }
  }

  String _reminderDays(BuildContext context, List<int> days) {
    final l10n = context.l10n;
    final before = days.where((day) => day > 0);
    if (before.length < 2) return reminderDaysLabel(days, l10n: l10n);
    final separator = l10n.localeName.startsWith('zh') ? '、' : ', ';
    return [
      l10n.r23DetailDaysBefore(before.join(separator)),
      if (days.contains(0)) l10n.reminderOnDueDate,
    ].join(' · ');
  }

  Widget _resources(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final rule = controller.reminderFor(s.id);
    final issue = rule?.enabled == true ? _reminderIssue(context, s) : null;
    final data = s.resources;
    final summary = [
      if (data?.vcpu case final count?) '$count vCPU',
      if (data?.ramBytes case final bytes?)
        '${l10n.resourceMemoryCapacity} ${ServerResources.formatBytes(bytes)}',
      if (data?.diskBytes case final bytes?)
        '${l10n.resourceDiskCapacity} ${ServerResources.formatBytes(bytes)}',
    ];
    return AppSection(
      topSpacing: 14,
      children: [
        if (rule != null)
          AppRow(
            key: const ValueKey('server-reminder'),
            title: l10n.serverReminderPlan,
            subtitle: [
              usagePlanLabel(rule.usagePlan, l10n: l10n),
              if (rule.enabled) ...[
                _reminderDays(context, rule.leadDays),
                reminderTime(rule.minuteOfDay),
              ] else
                l10n.serverRemindersOff,
            ].join(' · '),
            chevron: true,
            onTap: () => _push(
              context,
              ReminderPage(controller: controller, serverId: s.id),
            ),
          ),
        if (issue != null)
          AppRow(
            key: const ValueKey('server-reminder-issue'),
            title: issue,
            icon: Icons.notifications_off_outlined,
            iconColor: AppTints.amber,
            subtitle: l10n.r22DetailNotifications,
            chevron: true,
            onTap: () =>
                _push(context, NotificationPage(controller: controller)),
          ),
        DetailDisclosure(
          rowKey: const ValueKey('server-hardware-expand'),
          title: l10n.r22DetailHardware,
          summary: summary,
          builder: (context) => Column(
            children: [
              if (controller.canMutate && !s.archived)
                AppRow(
                  title: l10n.serverEditHardware,
                  center: true,
                  onTap: () => _openForm(context, s, focusHardware: true),
                ),
              HardwareInformationCard(s.resources),
              _basicInfoSection(context, s),
            ],
          ),
        ),
      ],
    );
  }

  Widget _basicInfoSection(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final fields = [
      (l10n.serverOperatingSystem, s.os),
      if (s.spec != s.resources?.specSummary)
        (l10n.serverSpecifications, s.spec),
      (l10n.serverGroup, controller.groupName(s.groupId, l10n: l10n)),
      (l10n.uiDetailPurpose, s.purpose),
      (l10n.uiDetailRegion, s.region),
    ];
    return LayoutBuilder(
      builder: (context, box) => AppSection(
        margin: EdgeInsets.zero,
        header: l10n.serverBasicInfo,
        children: [
          for (final (label, value) in fields)
            if (value.isNotEmpty)
              if (_isNarrow(context, box))
                AppRow.custom(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: const TextStyle(fontSize: 16)),
                        Text(
                          value,
                          style: TextStyle(
                            fontSize: 15,
                            color: context.palette.text2,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                AppKeyValueRow(label: label, value: value),
        ],
      ),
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
      final provider = controller.providerFor(s);
      final subtitle = [
        if (provider != null) provider.name,
        s.region,
        s.purpose,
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
              children: [
                if (provider != null) ...[
                  ProviderLogo(
                    ledger: controller,
                    provider: provider,
                    mark: serverProviderMark(controller, s),
                    size: 44,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.name,
                        style: TextStyle(
                          fontSize: 30,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          color: p.text,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 15,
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
          _connections(context, s),
          _costSection(context, s),
          OrphanTermBanner(controller: controller, server: s),
          _resources(context, s),
          _security(context, s),
          if (provider != null)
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
                s.updatedAt.toLocal().toString().substring(0, 16),
                s.id,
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
