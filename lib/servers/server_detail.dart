import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../connections/connection_pages.dart';
import '../connections/direct_ssh.dart';
import '../connections/sftp_connect_page.dart';
import '../connections/ssh_service.dart' show SshServiceFactory;
import '../connections/tcp_test_page.dart';
import '../core/app_theme.dart';
import '../core/net_address.dart';
import '../core/ui/ui.dart';
import '../finance/calculator_page.dart';
import '../finance/finance_math.dart';
import '../finance/finance_models.dart';
import '../finance/finance_widgets.dart';
import '../finance/fx_rate_service.dart';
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

  Future<void> _copyText(
    BuildContext context,
    String text, {
    String? toast,
  }) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) {
        showAppToast(context, toast ?? context.l10n.serverHostCopied);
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
            onPressed: () => _copyText(context, s.primaryAddress),
          ),
        if (s.panelUrl.isNotEmpty)
          AppMenuAction(
            label: l10n.v2PanelUrlCopy,
            onPressed: () => _copyText(
              context,
              s.panelUrl,
              toast: l10n.v2PanelUrlCopied,
            ),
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

  String _hostKey(String host) =>
      NetAddress.tryParse(host.trim())?.host ?? host;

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

  /// Block 1: Signature dark slate Identity & Connection Cockpit.
  Widget _heroCockpit(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final p = context.palette;
    final provider = controller.providerFor(s);
    final security = controller.security;
    final config = security.needsReload ? null : security.configFor(s.id);
    final blocked = s.archived || s.isDemo;
    final primary = s.primaryAddress;
    final targetHost = config == null ? null : _hostKey(config.host);
    final proxy = security.proxyById(config?.proxyId);
    final missingProxy = config?.proxyId != null && proxy == null;
    final credential = security.credentials
        .where((item) => item.id == config?.credentialId)
        .firstOrNull;
    final target = config == null
        ? null
        : formatUserHostPort(config.username, targetHost!, config.port);
    final routeLabel = config?.proxyId == null
        ? l10n.r13ProxyDirect
        : proxy == null
        ? l10n.r13ProxyMissing
        : l10n.r13ProxyVia(proxy.name);
    final subtitle = [
      if (provider != null) provider.name,
      controller.groupName(s.groupId, l10n: l10n),
      if (s.region.isNotEmpty) s.region,
      if (s.purpose.isNotEmpty) s.purpose,
    ].join(' · ');
    final days = controller.dueIn(s);

    void configure() => _openSshConfiguration(context, s);

    Widget quickMini({
      required Key key,
      required IconData icon,
      required String label,
      bool danger = false,
      bool horizontal = false,
      VoidCallback? onTap,
    }) => Semantics(
      button: true,
      enabled: onTap != null,
      child: Material(
        color: onTap == null
            ? p.heroSurface.withValues(alpha: .45)
            : p.heroSurface,
        borderRadius: BorderRadius.circular(11),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: key,
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontal ? 12 : 6,
              vertical: 9,
            ),
            child: horizontal
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: 18,
                        color: onTap == null
                            ? p.heroMuted.withValues(alpha: .5)
                            : danger
                            ? p.heroDanger
                            : p.heroFg,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: onTap == null
                                ? p.heroMuted.withValues(alpha: .5)
                                : danger
                                ? p.heroDanger
                                : p.heroMuted,
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 18,
                        color: onTap == null
                            ? p.heroMuted.withValues(alpha: .5)
                            : danger
                            ? p.heroDanger
                            : p.heroFg,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: onTap == null
                              ? p.heroMuted.withValues(alpha: .5)
                              : danger
                              ? p.heroDanger
                              : p.heroMuted,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );

    return AppHeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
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
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.name,
                            style: TextStyle(
                              fontSize: 22,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              color: p.heroFg,
                            ),
                          ),
                        ),
                        if (days != null)
                          ExpiryPill(
                            _dueText(context, days),
                            tone: expiryTone(days),
                          ),
                      ],
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.35,
                          color: p.heroMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (s.tags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in s.tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: p.heroSurface,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      '#$tag',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: p.heroFg,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (primary.isNotEmpty || target != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (primary.isNotEmpty)
                  AppMonoChip(
                    key: const ValueKey('server-primary-address'),
                    text: primary,
                    onHero: true,
                    icon: Icons.public_rounded,
                  ),
                if (target != null)
                  AppMonoChip(
                    key: const ValueKey('server-ssh-endpoint'),
                    text: '$target · $routeLabel',
                    copyValue: target,
                    onHero: true,
                    icon: Icons.terminal_rounded,
                    onTap: blocked ? null : configure,
                  ),
              ],
            ),
          ],
          if (blocked) ...[
            const SizedBox(height: 10),
            Text(
              s.archived
                  ? l10n.uiDetailArchivedUnavailable
                  : l10n.serverDemoWarning,
              style: TextStyle(fontSize: 12.5, color: p.heroMuted),
            ),
          ] else ...[
            const SizedBox(height: 14),
            if (config == null)
              AppButton(
                key: const ValueKey('server-ssh-settings'),
                label: security.needsReload
                    ? l10n.securityReloadSaved
                    : l10n.r22DetailSetup,
                icon: Icons.terminal_rounded,
                expand: true,
                onPressed: security.needsReload ? security.reload : configure,
              )
            else
              LayoutBuilder(
                builder: (context, box) {
                  final scale = MediaQuery.textScalerOf(context).scale(1);
                  final stackPrimary =
                      scale > 1.35 ||
                      box.maxWidth < 230 * scale ||
                      (credential == null && box.maxWidth < 330 * scale);
                  final sshButton = AppButton(
                    key: const ValueKey('server-quick-ssh'),
                    label: l10n.v2DirectSsh,
                    icon: Icons.terminal_rounded,
                    expand: true,
                    onPressed: () => launchSshForServer(
                      context,
                      ledger: controller,
                      server: s,
                      serviceFactory: sshServiceFactory,
                    ),
                  );
                  final sftpTap = missingProxy
                      ? null
                      : credential == null
                      ? configure
                      : () => openSftpForServer(
                          context,
                          ledger: controller,
                          snapshot: (
                            config: config,
                            credential: credential,
                            proxy: proxy,
                          ),
                          serviceFactory: sshServiceFactory,
                        );
                  final sftpButton = Semantics(
                    button: true,
                    enabled: sftpTap != null,
                    child: Material(
                      color: p.heroSurface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.button),
                        side: BorderSide(color: p.heroHairline),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey('server-sftp'),
                        onTap: sftpTap,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 50),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.folder_open_rounded,
                                  size: 19,
                                  color: p.heroFg,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    credential == null
                                        ? l10n.r22DetailSftpCredential
                                        : l10n.r22DetailSftp,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: p.heroFg,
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
                  if (stackPrimary) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        sshButton,
                        const SizedBox(height: 8),
                        sftpButton,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(flex: 5, child: sshButton),
                      const SizedBox(width: 8),
                      Expanded(flex: 4, child: sftpButton),
                    ],
                  );
                },
              ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.textScalerOf(context).scale(1);
                final stackMini =
                    scale > 1.35 || box.maxWidth / 3 < 92 * scale;
                final items = [
                  quickMini(
                    key: const ValueKey('server-ssh-configure-mini'),
                    icon: Icons.settings_ethernet_rounded,
                    label: l10n.r22DetailConfigure,
                    horizontal: stackMini,
                    onTap: security.needsReload ? null : configure,
                  ),
                  quickMini(
                    key: const ValueKey('server-quick-tcp'),
                    icon: Icons.cable_outlined,
                    label: 'TCP',
                    horizontal: stackMini,
                    onTap: () => _push(
                      context,
                      TcpTestPage(
                        ledger: controller,
                        initialHost: s.primaryAddress,
                        initialPort: config?.port ?? 22,
                      ),
                    ),
                  ),
                  quickMini(
                    key: const ValueKey('server-quick-power'),
                    icon: Icons.power_settings_new_rounded,
                    label: l10n.uiDetailQuickPower,
                    danger: true,
                    horizontal: stackMini,
                    onTap: security.needsReload
                        ? null
                        : config == null
                        ? configure
                        : () => _push(
                            context,
                            SshConnectPage(
                              ledger: controller,
                              initialServerId: s.id,
                              powerMode: true,
                            ),
                          ),
                  ),
                ];
                if (stackMini) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        items[i],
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
                        Expanded(child: items[i]),
                      ],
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

  /// Block 2: Always-visible Hardware Specs + Expandable Extra Info.
  Widget _hardwareSection(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final editable = controller.canMutate && !s.archived;
    final extraFields = <(String, String)>[
      if (s.os.isNotEmpty) (l10n.serverOperatingSystem, s.os),
      if (s.spec.isNotEmpty && s.spec != s.resources?.specSummary)
        (l10n.serverSpecifications, s.spec),
      if (s.resources?.ip case final ip? when ip.isNotEmpty)
        (l10n.r6IpIpv4, ip),
      if (s.resources?.ipv6 case final ipv6? when ipv6.isNotEmpty)
        (l10n.r6IpIpv6, ipv6),
      if (s.resources?.hostname case final host? when host.isNotEmpty)
        (l10n.resourceHostname, host),
      if (s.host.isNotEmpty && s.host != s.primaryAddress)
        (l10n.r7DetailSavedAddress, s.host),
    ];

    return AppSection(
      header: l10n.v2HardwareSpecs,
      headerAction: editable
          ? AppLinkButton(
              label: l10n.v2Edit,
              onPressed: () => _openForm(context, s, focusHardware: true),
            )
          : null,
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: HardwareInformationCard(
            s.resources,
            showAddresses: false,
            padding: EdgeInsets.zero,
          ),
        ),
        if (extraFields.isNotEmpty)
          DetailDisclosure(
            rowKey: const ValueKey('server-hardware-expand'),
            title: l10n.serverBasicInfo,
            childrenBuilder: (_) => [
              for (final (label, value) in extraFields)
                AppKeyValueRow(
                  label: label,
                  value: value,
                  mono:
                      label == l10n.r6IpIpv4 ||
                      label == l10n.r6IpIpv6 ||
                      label == l10n.r7DetailSavedAddress,
                  onLongPress: () => _copyText(context, value),
                ),
            ],
          ),
      ],
    );
  }

  /// Block 3: Billing, Term Progress, Inline Residual Value & Renewal Actions.
  Widget _costSection(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final p = context.palette;
    if (s.billing == BillingKind.unknown) {
      final editable = controller.canMutate && !s.archived;
      return AppSection(
        header: l10n.r22DetailTerm,
        children: [
          AppRow(
            key: const ValueKey('server-fill-costs'),
            icon: Icons.payments_outlined,
            title: l10n.serverCostsMissing,
            value: editable ? l10n.uiDetailFillIn : null,
            valueMaxLines: 2,
            chevron: editable,
            onTap: editable ? () => _openForm(context, s) : null,
          ),
        ],
      );
    }

    final prepaid = s.billing == BillingKind.prepaid;
    final money = s.money;
    final mode = controller.currencyDisplayMode;
    final displayPrice = displayServerMoney(s, controller.fx, mode, l10n);
    final valuation = prepaid
        ? serverValuation(s, controller.periodsFor(s.id), controller.today)
        : null;
    final convertedVal =
        valuation != null &&
            mode != CurrencyDisplayMode.originalOnly &&
            valuation.amount.known &&
            valuation.amount.currency != controller.fx.displayCurrency
        ? controller.fx.convert(
            valuation.amount.minor!,
            valuation.amount.currency,
          )
        : null;
    final convertedDaily =
        valuation != null &&
            mode != CurrencyDisplayMode.originalOnly &&
            valuation.amount.currency != controller.fx.displayCurrency
        ? controller.fx.convert(valuation.dailyMinor, valuation.amount.currency)
        : null;
    final start = s.startDate ?? valuation?.activePeriod.start;
    final due = s.dueDate;
    final paymentCount = controller.payments
        .where((pay) => !pay.voided && pay.serverId == s.id)
        .length;

    return AppSection(
      header: prepaid ? l10n.r22DetailTerm : l10n.serverMeteredBilling,
      headerAction: Wrap(
        spacing: 4,
        runSpacing: 2,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (prepaid)
            Text(
              s.cycleMonths == 12
                  ? l10n.serverEveryYear
                  : l10n.serverEveryMonths(s.cycleMonths),
              style: context.footnoteStyle,
            ),
          AppHelpButton(
            title: l10n.r22DetailValuation,
            items: [
              prepaid ? l10n.serverRenewalValueHelp : l10n.serverMeteredValueHelp,
              if (valuation != null && valuation.futurePeriods > 0)
                l10n.financeFuturePeriodsNote(valuation.futurePeriods),
              if (valuation?.inferred == true) l10n.financeInferredPeriods,
            ],
          ),
        ],
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Flexible(
                            child: Text(
                              displayPrice.primary,
                              key: const ValueKey('server-detail-price'),
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.4,
                                color: p.text,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                          ),
                          if (money != null) ...[
                            const SizedBox(width: 6),
                            Text(
                              displayPrice.currency,
                              style: context.footnoteStyle,
                            ),
                          ],
                        ],
                      ),
                      if (displayPrice.secondary != null)
                        Text(
                          '${displayPrice.secondary} ${s.currency}',
                          key: const ValueKey('server-detail-price-original'),
                          style: context.footnoteStyle.copyWith(
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                    ],
                  ),
                  if (prepaid)
                    Text(
                      due == null
                          ? l10n.serverDueUnknown
                          : l10n.uiDetailDueOn(due.toString()),
                      style: TextStyle(
                        fontSize: 13.5,
                        color: p.text2,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                ],
              ),
              if (prepaid &&
                  start != null &&
                  due != null &&
                  start.daysUntil(due) > 0) ...[
                const SizedBox(height: 10),
                AppProgressBar(
                  value: (start.daysUntil(controller.today) / start.daysUntil(due))
                      .clamp(0.0, 1.0),
                  tone: expiryTone(controller.dueIn(s)) == AppTone.neutral
                      ? AppTone.blue
                      : expiryTone(controller.dueIn(s)),
                ),
              ],
              if (valuation != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: p.surfaceSubtle,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border, width: .8),
                  ),
                  child: AppMetricStrip(
                    metrics: [
                      AppMetric(
                        label: l10n.r2DetailMetricValue,
                        value: convertedVal != null
                            ? '${l10n.r25CostApprox} ${formatMinor(convertedVal.round(), currency: controller.fx.displayCurrency)}'
                            : valuation.amount.formatted,
                      ),
                      AppMetric(
                        label: l10n.r2DetailMetricDays,
                        value: l10n.financeDaysValue(valuation.remainingDays),
                      ),
                      AppMetric(
                        label: l10n.r2DetailMetricDaily,
                        value: convertedDaily != null
                            ? '${l10n.r25CostApprox} ${currencySymbol(controller.fx.displayCurrency)}${formatRational(convertedDaily, digits: 4)}'
                            : '${currencySymbol(valuation.amount.currency)}${formatRational(valuation.dailyMinor, digits: 4)}',
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (prepaid) ...[
          AppRow(
            key: const ValueKey('server-quick-payment'),
            icon: Icons.receipt_long_outlined,
            iconColor: AppTints.accent,
            title: l10n.serverRecordPayment,
            chevron: true,
            onTap: () => _recordPayment(context, s),
          ),
          AppRow(
            key: const ValueKey('server-payments'),
            icon: Icons.history_rounded,
            title: l10n.uiDetailPayments,
            value: paymentCount > 0 ? '$paymentCount' : null,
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
      ],
    );
  }

  String? _reminderIssue(BuildContext context, ServerRecord s) {
    final scheduler = controller.reminders;
    final l10n = context.l10n;
    final rule = controller.reminderFor(s.id);
    if (s.archived ||
        s.isDemo ||
        s.billing != BillingKind.prepaid ||
        s.dueDate == null ||
        rule == null ||
        !rule.enabled) {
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

  /// Block 4: Reminders, Host Key Trust (scoped), Panel URL, Provider & Notes.
  Widget _metaSection(BuildContext context, ServerRecord s) {
    final l10n = context.l10n;
    final rule = controller.reminderFor(s.id);
    final issue = _reminderIssue(context, s);
    final security = controller.security;
    final config = security.needsReload ? null : security.configFor(s.id);
    final targetHost = config == null ? null : _hostKey(config.host);
    final trusted =
        config != null &&
        security.hostTrusts.any(
          (t) => t.port == config.port && t.host == targetHost,
        );

    return AppSection(
      header: l10n.r22DetailSecurity,
      headerAction: AppHelpButton(
        title: l10n.r22DetailSecurity,
        items: [l10n.serverConnectionSafety],
      ),
      children: [
        if (rule != null)
          AppRow(
            key: const ValueKey('server-reminder'),
            icon: Icons.notifications_none_rounded,
            iconColor: rule.enabled ? AppTints.amber : AppTints.neutral,
            title: l10n.serverReminderPlan,
            subtitle: [
              usagePlanLabel(rule.usagePlan, l10n: l10n),
              if (rule.enabled) ...[
                reminderDaysLabel(rule.leadDays, l10n: l10n),
                reminderTime(rule.minuteOfDay),
              ] else
                l10n.serverRemindersOff,
            ].join(' · '),
            chevron: true,
            onTap: () =>
                _push(context, ReminderPage(controller: controller, serverId: s.id)),
          ),
        if (issue != null)
          AppRow(
            key: const ValueKey('server-reminder-issue'),
            title: issue,
            icon: Icons.notifications_off_outlined,
            iconColor: AppTints.amber,
            chevron: true,
            onTap: () =>
                _push(context, NotificationPage(controller: controller)),
          ),
        AppRow(
          key: const ValueKey('server-host-key'),
          icon: Icons.verified_user_outlined,
          iconColor: trusted ? AppTints.green : AppTints.amber,
          title: l10n.uiDetailHostKey,
          subtitle: trusted
              ? l10n.uiDetailHostKeyTrusted
              : l10n.uiDetailHostKeyFirstUse,
          chevron: true,
          onTap: () => _push(
            context,
            HostTrustPage(
              ledger: controller,
              filterHost: targetHost,
              filterPort: config?.port,
            ),
          ),
        ),
        if (s.panelUrl.isNotEmpty)
          AppRow(
            key: const ValueKey('server-panel-url'),
            icon: Icons.open_in_browser_rounded,
            iconColor: AppTints.accent,
            title: l10n.v2PanelUrlLabel,
            subtitle: s.panelUrl,
            subtitleMaxLines: 2,
            trailing: Icon(
              Icons.copy_outlined,
              size: 18,
              color: context.palette.text3,
            ),
            onTap: () => _copyText(
              context,
              s.panelUrl,
              toast: l10n.v2PanelUrlCopied,
            ),
          ),
      ],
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
          const SizedBox(height: 6),
          _heroCockpit(context, s),
          _hardwareSection(context, s),
          _costSection(context, s),
          OrphanTermBanner(controller: controller, server: s),
          _metaSection(context, s),
          if (provider != null)
            ServerProviderCard(controller: controller, server: s),
          if (s.notes.isNotEmpty)
            AppSection(
              header: l10n.serverNotes,
              headerAction: AppHelpButton(
                title: l10n.serverNotes,
                items: [l10n.serverNotesSafety],
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(
                    s.notes,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: p.text,
                    ),
                  ),
                ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
            child: Text(
              l10n.serverSavedMetadata(
                s.updatedAt.toLocal().toString().substring(0, 16),
                s.id,
              ),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, height: 1.5, color: p.text3),
            ),
          ),
        ],
      );
    },
  );
}
