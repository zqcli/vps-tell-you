import 'package:flutter/material.dart';

import '../connections/terminal_scheme.dart';
import '../core/app_info.dart';
import '../core/app_theme.dart';
import '../core/ui/ui.dart';
import '../finance/fx_page.dart';
import '../l10n/locale_preference.dart';
import '../l10n/localized_message.dart';
import '../providers/provider_lists.dart';
import '../security/proxy_pages.dart';
import '../security/security_pages.dart';
import '../servers/ledger_controller.dart';
import '../servers/refresh_failure_notice.dart';
import '../servers/server_management_pages.dart';
import 'about_page.dart';
import 'backup_page.dart';
import 'privacy_page.dart';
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
    if (preference == null) return;
    try {
      await controller.setLanguage(preference);
    } catch (_) {
      if (context.mounted) {
        showAppToast(
          context,
          LocalizedText((l10n) => l10n.languageSaveFailed),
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
    if (mode == null) return;
    try {
      await controller.setThemeMode(mode);
    } catch (error) {
      if (context.mounted) showFailure(context, error);
    }
  }

  bool openingCloud = false;
  Future<void> openCloud() async {
    if (openingCloud) return;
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
        ReminderSyncState.idle => context.l10n.uiTabsNotifyUnchecked,
        ReminderSyncState.syncing => context.l10n.uiTabsNotifyChecking,
        ReminderSyncState.failed => context.l10n.uiTabsNotifyFailed,
        ReminderSyncState.unsupported => context.l10n.uiTabsNotifyUnsupported,
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      controller,
      terminalSchemeChoice,
    ]),
    builder: (context, _) {
      final l10n = context.l10n;
      final appearanceValue = themeName(context, controller.themeMode);
      final languageValue = languageName(
        context,
        controller.languagePreference,
      );
      final remindersValue = notificationValue(context);
      final currencyValue = controller.fx.displayCurrency;
      final terminalValue = terminalSchemeChoice.value.name;
      final scale = MediaQuery.textScalerOf(context).scale(16) / 16;

      return LayoutBuilder(
        builder: (context, constraints) {
          final stack = scale > 1.35 || constraints.maxWidth < 360;
          return AppScaffold(
        title: l10n.settings,
        actions: [
          AppHelpButton(
            title: l10n.v2HelpInfoTitle,
            items: [l10n.appLocalDataHelp],
          ),
        ],
        children: [
          if (controller.refreshFailed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: RefreshFailureNotice(controller: controller),
            ),
          if (controller.viewPreferencesSaveFailed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: PreferencesSaveFailureNotice(controller: controller),
            ),
          AppSection(
            header: l10n.uiTabsPreferencesSection,
            topSpacing: 8,
            children: [
              AppRow(
                key: const ValueKey('settings-appearance'),
                leading: const AppIconSquare(
                  icon: Icons.brightness_6_outlined,
                  color: AppTints.indigo,
                ),
                title: l10n.appearance,
                subtitle: stack ? appearanceValue : null,
                value: stack ? null : appearanceValue,
                chevron: true,
                enabled: controller.canMutate,
                onTap: () => appearance(context),
              ),
              AppRow(
                key: const ValueKey('language-setting'),
                leading: const AppIconSquare(
                  icon: Icons.language_rounded,
                  color: AppTints.accent,
                ),
                title: l10n.language,
                subtitle: stack ? languageValue : null,
                value: stack ? null : languageValue,
                chevron: true,
                enabled: controller.canMutate && !controller.savingLanguage,
                onTap: () => language(context),
              ),
              AppRow(
                key: const ValueKey('settings-terminal'),
                leading: const AppIconSquare(
                  icon: Icons.terminal_rounded,
                  color: AppTints.teal,
                ),
                title: l10n.v2TerminalPreferences,
                subtitle: stack ? terminalValue : null,
                value: stack ? null : terminalValue,
                chevron: true,
                onTap: () => showTerminalSchemePicker(context),
              ),
              AppRow(
                key: const ValueKey('settings-notifications'),
                leading: const AppIconSquare(
                  icon: Icons.notifications_none_rounded,
                  color: AppTints.amber,
                ),
                title: l10n.r22DetailNotifications,
                subtitle: stack ? remindersValue : null,
                value: stack ? null : remindersValue,
                chevron: true,
                onTap: () =>
                    push((_) => NotificationPage(controller: controller)),
              ),
              AppRow(
                key: const ValueKey('settings-rates'),
                leading: const AppIconSquare(
                  icon: Icons.currency_exchange_rounded,
                  color: AppTints.green,
                ),
                title: l10n.currenciesReferenceRates,
                subtitle: stack ? currencyValue : null,
                value: stack ? null : currencyValue,
                chevron: true,
                onTap: () => showAppModal<void>(
                  context,
                  builder: (_) => FxPage(controller: controller),
                ),
              ),
            ],
          ),
          AppSection(
            header: l10n.uiTabsLedgerSection,
            children: [
              AppRow(
                key: const ValueKey('settings-backup'),
                leading: const AppIconSquare(
                  icon: Icons.backup_outlined,
                  color: AppTints.accent,
                ),
                title: l10n.ledgerBackupRestore,
                chevron: true,
                onTap: () => push((_) => BackupPage(controller: controller)),
              ),
              AppRow(
                key: const ValueKey('settings-groups'),
                leading: const AppIconSquare(
                  icon: Icons.folder_outlined,
                  color: AppTints.indigo,
                ),
                title: l10n.manageGroups,
                value: controller.groups.length.toString(),
                chevron: true,
                onTap: () => push((_) => GroupsPage(controller: controller)),
              ),
              AppRow(
                key: const ValueKey('settings-providers'),
                leading: const AppIconSquare(
                  icon: Icons.apartment_outlined,
                  color: AppTints.teal,
                ),
                title: l10n.providerUiTitle,
                value: controller.providers.length.toString(),
                chevron: true,
                onTap: openCloud,
              ),
              AppRow(
                key: const ValueKey('settings-archived'),
                leading: const AppIconSquare(
                  icon: Icons.inventory_2_outlined,
                  color: AppTints.amber,
                ),
                title: l10n.archivedRecords,
                value: controller.archived.length.toString(),
                chevron: true,
                onTap: () => push((_) => ArchivePage(controller: controller)),
              ),
            ],
          ),
          AppSection(
            header: l10n.uiTabsSecuritySection,
            children: [
              AppRow(
                key: const ValueKey('settings-security'),
                leading: const AppIconSquare(
                  icon: Icons.key_outlined,
                  color: AppTints.indigo,
                ),
                title: l10n.r21SettingsSecurity,
                chevron: true,
                onTap: () => push((_) => SecurityPage(ledger: controller)),
              ),
              AppRow(
                key: const ValueKey('settings-proxies'),
                leading: const AppIconSquare(
                  icon: proxyIcon,
                  color: AppTints.teal,
                ),
                title: l10n.r13ProxiesTitle,
                chevron: true,
                onTap: () => push((_) => ProxyListPage(ledger: controller)),
              ),
            ],
          ),
          AppSection(
            header: l10n.r21SettingsDataAbout,
            children: [
              AppRow(
                key: const ValueKey('settings-privacy'),
                leading: const AppIconSquare(
                  icon: Icons.privacy_tip_outlined,
                  color: AppTints.green,
                ),
                title: l10n.r18PrivacyPolicy,
                chevron: true,
                onTap: () => push((_) => const PrivacyPolicyPage()),
              ),
              AppRow(
                key: const ValueKey('settings-about'),
                leading: const AppIconSquare(
                  icon: Icons.info_outline_rounded,
                  color: AppTints.accent,
                ),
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
    },
  );
}
