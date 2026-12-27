import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../connections/ssh_service.dart' show SshServiceFactory;
import '../core/app_theme.dart';
import '../core/net_address.dart';
import '../core/ui/ui.dart';
import '../finance/calculator_page.dart';
import '../finance/finance_math.dart';
import '../finance/payment_pages.dart';
import '../l10n/locale_preference.dart';
import '../l10n/localized_message.dart';
import '../security/host_trust_pages.dart';
import '../security/security_status.dart';
import '../security/ssh_configuration_page.dart';
import '../settings/reminder_page.dart';
import '../settings/reminder_scheduler.dart';
import 'hardware_information_card.dart';
import 'ledger_controller.dart';
import 'refresh_failure_notice.dart';
import 'server_add.dart';
import 'server_archive.dart';
import 'server_detail_cost.dart';
import 'server_detail_hero.dart';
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
    final secStatus = security.status;
    final ready = secStatus == SecurityStatus.ready;
    final config = ready ? security.configFor(s.id) : null;
    final targetHost = config == null ? null : _hostKey(config.host);
    final trusted =
        ready &&
        config != null &&
        security.hostTrusts.any(
          (t) => t.port == config.port && t.host == targetHost,
        );

    final hostKeySubtitle = switch (secStatus) {
      SecurityStatus.loading => l10n.securityMetadataLoading,
      SecurityStatus.failed =>
        security.errorFor(l10n) ?? l10n.securityReadFailed,
      SecurityStatus.ready =>
        trusted ? l10n.uiDetailHostKeyTrusted : l10n.uiDetailHostKeyFirstUse,
    };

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
            chevron: true,
            onTap: () =>
                _push(context, NotificationPage(controller: controller)),
          ),
        AppRow(
          key: const ValueKey('server-host-key'),
          icon: Icons.verified_user_outlined,
          iconColor: secStatus == SecurityStatus.loading
              ? AppTints.neutral
              : trusted
              ? AppTints.green
              : AppTints.amber,
          title: l10n.uiDetailHostKey,
          subtitle: hostKeySubtitle,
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
          ServerDetailHero(
            controller: controller,
            server: s,
            onConfigure: () => _openSshConfiguration(context, s),
            onPush: (page) => _push(context, page),
            sshServiceFactory: sshServiceFactory,
          ),
          _hardwareSection(context, s),
          ServerDetailCostSection(
            controller: controller,
            server: s,
            onFillCosts: () => _openForm(context, s),
            onRecordPayment: () => _recordPayment(context, s),
            onOpenPayments: () => _push(
              context,
              PaymentListPage(controller: controller, serverId: s.id),
            ),
            onOpenCalculator: () => _openCalculator(context, s),
          ),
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
