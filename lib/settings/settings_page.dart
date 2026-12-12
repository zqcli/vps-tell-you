import 'package:flutter/material.dart';

import '../core/app_info.dart';
import '../core/app_theme.dart';
import '../core/ui/ui.dart';
import '../finance/fx_page.dart';
import '../l10n/locale_preference.dart';
import '../providers/provider_pages.dart';
import '../security/proxy_pages.dart';
import '../security/security_pages.dart';
import '../servers/ledger_controller.dart';
import '../servers/refresh_failure_notice.dart';
import '../servers/server_management_pages.dart';
import 'about_page.dart';
import 'privacy_page.dart';
import 'backup_page.dart';
import 'reminder_page.dart';
import 'reminder_scheduler.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});
  final LedgerController controller;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  LedgerController get controller => widget.controller;

  Future<void> language(BuildContext context) async {
    final preference = await showAppSheet<LocalePreference>(
      context,
      title: context.l10n.language,
      builder: (sheetContext) => AppSection(
        topSpacing: 4,
        footer: sheetContext.l10n.languageSystemDescription,
        children: [
          for (final preference in LocalePreference.values)
            Semantics(
              checked: controller.languagePreference == preference,
              inMutuallyExclusiveGroup: true,
              child: AppRow(
                key: ValueKey('language-${preference.storageValue}'),
                title: languageName(sheetContext, preference),
                trailing: controller.languagePreference == preference
                    ? Icon(
                        Icons.check_rounded,
                        size: 22,
                        color: sheetContext.palette.primary,
                      )
                    : null,
                onTap: () => Navigator.pop(sheetContext, preference),
              ),
            ),
        ],
      ),
    );
    if (preference == null) {
      return;
    }
    try {
      await controller.setLanguage(preference);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Builder(
              builder: (context) => Text(context.l10n.languageSaveFailed),
            ),
          ),
        );
      }
    }
  }

  String languageName(BuildContext context, LocalePreference preference) =>
      switch (preference) {
        LocalePreference.chinese => context.l10n.languageChinese,
        LocalePreference.english => context.l10n.languageEnglish,
        LocalePreference.system => context.l10n.languageSystem,
      };

  String themeName(BuildContext context, String mode) => switch (mode) {
    'light' => context.l10n.lightTheme,
    'dark' => context.l10n.darkTheme,
    _ => context.l10n.followSystem,
  };

  Future<void> appearance(BuildContext context) async {
    final mode = await showAppPicker<String>(
      context,
      title: context.l10n.appearance,
      selected: controller.themeMode,
      options: [
        for (final mode in const ['system', 'light', 'dark'])
          AppPickerOption(
            value: mode,
            title: themeName(context, mode),
            key: ValueKey('appearance-$mode'),
          ),
      ],
    );
    if (mode == null) {
      return;
    }
    try {
      await controller.setThemeMode(mode);
    } catch (error) {
      if (context.mounted) {
        showFailure(context, error);
      }
    }
  }

  bool openingCloud = false;
  Future<void> openCloud() async {
    if (openingCloud) {
      return;
    }
    openingCloud = true;
    try {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => ProvidersPage(ledger: controller)),
      );
    } finally {
      openingCloud = false;
    }
  }

  void push(WidgetBuilder builder) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: builder));

  String notificationValue(BuildContext context) =>
      switch (controller.reminders.state) {
        ReminderSyncState.ready
            when controller.reminders.notCovered.isNotEmpty =>
          context.l10n.r22DetailCoverage(
            controller.reminders.planned.length,
            controller.reminders.notCovered.length,
          ),
        ReminderSyncState.ready =>
          controller.reminders.planned.isEmpty
              ? context.l10n.uiTabsNotifyAllowed
              : context.l10n.r2TabsNotifyScheduled(
                  controller.reminders.planned.length.toString(),
                ),
        ReminderSyncState.denied => context.l10n.uiTabsNotifyDenied,
        ReminderSyncState.unsupported => context.l10n.uiTabsNotifyUnsupported,
        ReminderSyncState.idle => context.l10n.uiTabsNotifyUnchecked,
        ReminderSyncState.syncing => context.l10n.uiTabsNotifyChecking,
        ReminderSyncState.failed => context.l10n.uiTabsNotifyFailed,
      };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
      // Keep the current value below its label when the two cannot fit well.
      return _buildSettings(constraints.maxWidth < 360 * scale);
    },
  );

  Widget _buildSettings(bool stackPreferences) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final l10n = context.l10n;
      final p = context.palette;
      final appearanceValue = themeName(context, controller.themeMode);
      final languageValue = languageName(
        context,
        controller.languagePreference,
      );
      final remindersValue = notificationValue(context);
      final stackNotifications =
          stackPreferences ||
          (controller.reminders.state == ReminderSyncState.ready &&
              controller.reminders.notCovered.isNotEmpty);
      final currencyValue = controller.fx.displayCurrency.toString();
      return AppScaffold(
        title: l10n.settings,
        children: [
          if (controller.refreshFailed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: RefreshFailureNotice(controller: controller),
            ),
          AppSection(
            header: l10n.uiTabsLedgerSection,
            topSpacing: 14,
            children: [
              AppRow(
                key: const ValueKey('settings-groups'),
                icon: Icons.folder_outlined,
                title: l10n.manageGroups,
                value: controller.groups.length.toString(),
                chevron: true,
                onTap: () => push((_) => GroupsPage(controller: controller)),
              ),
              AppRow(
                key: const ValueKey('settings-archived'),
                icon: Icons.inventory_2_outlined,
                title: l10n.archivedRecords,
                value: controller.archived.length.toString(),
                chevron: true,
                onTap: () => push((_) => ArchivePage(controller: controller)),
              ),
              AppRow(
                key: const ValueKey('settings-providers'),
                icon: Icons.apartment_outlined,
                title: l10n.providerUiTitle,
                value: controller.providers.length.toString(),
                chevron: true,
                onTap: openCloud,
              ),
            ],
          ),
          AppSection(
            header: l10n.uiTabsSecuritySection,
            topSpacing: 14,
            children: [
              AppRow(
                key: const ValueKey('settings-security'),
                icon: Icons.key_outlined,
                iconColor: p.teal,
                title: l10n.r21SettingsSecurity,
                chevron: true,
                onTap: () => push((_) => SecurityPage(ledger: controller)),
              ),
              AppRow(
                key: const ValueKey('settings-proxies'),
                icon: proxyIcon,
                iconColor: p.teal,
                title: l10n.r13ProxiesTitle,
                chevron: true,
                onTap: () => push((_) => ProxyListPage(ledger: controller)),
              ),
            ],
          ),
          AppSection(
            header: l10n.uiTabsPreferencesSection,
            topSpacing: 14,
            children: [
              AppRow(
                key: const ValueKey('settings-appearance'),
                icon: Icons.brightness_6_outlined,
                title: l10n.appearance,
                subtitle: stackPreferences ? appearanceValue : null,
                value: stackPreferences ? null : appearanceValue,
                chevron: true,
                enabled: controller.canMutate,
                onTap: () => appearance(context),
              ),
              AppRow(
                key: const ValueKey('language-setting'),
                icon: Icons.language,
                title: l10n.language,
                subtitle: stackPreferences ? languageValue : null,
                value: stackPreferences ? null : languageValue,
                chevron: true,
                enabled: controller.canMutate && !controller.savingLanguage,
                onTap: () => language(context),
              ),
              AppRow(
                key: const ValueKey('settings-notifications'),
                icon: Icons.notifications_none,
                title: l10n.r22DetailNotifications,
                subtitle: stackNotifications ? remindersValue : null,
                value: stackNotifications ? null : remindersValue,
                chevron: true,
                onTap: () =>
                    push((_) => NotificationPage(controller: controller)),
              ),
              AppRow(
                key: const ValueKey('settings-rates'),
                icon: Icons.currency_exchange,
                title: l10n.currenciesReferenceRates,
                subtitle: stackPreferences ? currencyValue : null,
                value: stackPreferences ? null : currencyValue,
                chevron: true,
                onTap: () => showAppModal<void>(
                  context,
                  builder: (_) => FxPage(controller: controller),
                ),
              ),
            ],
          ),
          AppSection(
            header: l10n.r21SettingsDataAbout,
            topSpacing: 14,
            footer: l10n.appLocalDataHelp,
            children: [
              AppRow(
                key: const ValueKey('settings-backup'),
                icon: Icons.save_alt,
                iconColor: p.primary,
                title: l10n.ledgerBackupRestore,
                subtitle: l10n.backupExclusionsSummary,
                chevron: true,
                onTap: () => push((_) => BackupPage(controller: controller)),
              ),
              AppRow(
                key: const ValueKey('settings-privacy'),
                icon: Icons.privacy_tip_outlined,
                title: l10n.r18PrivacyPolicy,
                chevron: true,
                onTap: () => push((_) => const PrivacyPolicyPage()),
              ),
              AppRow(
                key: const ValueKey('settings-about'),
                icon: Icons.info_outline,
                title: l10n.about,
                value: kAppVersion,
                chevron: true,
                onTap: () => push((_) => const AboutPage()),
              ),
            ],
          ),
        ],
      );
    },
  );
}
