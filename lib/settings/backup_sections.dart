part of 'backup_page.dart';

enum _BackupExtra {
  notes,
  snippets,
  ssh,
  reminders,
  preferences;

  String label(AppLocalizations l10n) => switch (this) {
    notes => l10n.v2BackupIncludeNotes,
    snippets => l10n.v2BackupIncludeSnippets,
    ssh => l10n.v2BackupIncludeSsh,
    reminders => l10n.v2BackupIncludeReminders,
    preferences => l10n.v2BackupIncludePrefs,
  };
}

bool _hasOptionalExtras(LedgerBackupSnapshot snap) =>
    snap.includeNotes || snap.appSettings != null || snap.extras.isNotEmpty;

List<String> _optionalItems(
  AppLocalizations l10n,
  LedgerBackupSnapshot snap, {
  Map<String, int> localCounts = const {},
  bool overwrite = false,
}) {
  String describe(String label, String key) {
    final incoming = (snap.extras[key] ?? const []).length;
    final local = localCounts[key] ?? 0;
    if (overwrite && local > 0) {
      return '$label ($local → $incoming)';
    }
    return '$label ($incoming)';
  }

  final localBookmarks = localCounts['sftp_bookmarks'] ?? 0;
  final incomingBookmarks = snap.sftpBookmarkCount;
  return [
    if (snap.includeNotes) l10n.v2BackupIncludeNotes,
    if (snap.extras.containsKey('snippets'))
      describe(l10n.v2BackupIncludeSnippets, 'snippets'),
    if (snap.extras.containsKey('ssh_configurations'))
      describe(l10n.v2BackupIncludeSsh, 'ssh_configurations')
    else if (overwrite && (localCounts['ssh_configurations'] ?? 0) > 0)
      '${l10n.v2BackupIncludeSsh} (${localCounts['ssh_configurations']} → 0)',
    if (snap.extras.containsKey('reminder_rules'))
      describe(l10n.v2BackupIncludeReminders, 'reminder_rules')
    else if (overwrite && (localCounts['reminder_rules'] ?? 0) > 0)
      '${l10n.v2BackupIncludeReminders} (${localCounts['reminder_rules']} → 0)',
    if (overwrite && localBookmarks > 0)
      '${l10n.v2SftpBookmarks} ($localBookmarks → $incomingBookmarks)'
    else if (incomingBookmarks > 0)
      '${l10n.v2SftpBookmarks} ($incomingBookmarks)',
    if (snap.appSettings != null || snap.extras.containsKey('app_preferences'))
      snap.extras.containsKey('app_preferences')
          ? describe(l10n.v2BackupIncludePrefs, 'app_preferences')
          : l10n.v2BackupIncludePrefs,
  ];
}

String _backupTime(AppLocalizations l10n, String value) => l10n.deviceTime(
  DateTime.parse(value).toLocal().toString().substring(0, 19),
);

String _counts(
  AppLocalizations l10n,
  LedgerBackupSnapshot snapshot, {
  bool includeTitle = false,
  Map<String, int> localCounts = const {},
  bool overwrite = false,
}) {
  final counts = snapshot.counts;
  final base = l10n.backupCounts(
    counts['servers'].toString(),
    counts['groups'].toString(),
    counts['payments'].toString(),
    counts['service_periods'].toString(),
  );
  final providers = counts['providers'] ?? 0;
  final core = providers == 0
      ? base
      : '$base\n${l10n.r6CatBackupProviderCount(providers)}';
  final optional = _optionalItems(
    l10n,
    snapshot,
    localCounts: localCounts,
    overwrite: overwrite,
  );
  if (optional.isEmpty) return core;
  final title = includeTitle ? '${l10n.v2BackupIncludeTitle}: ' : '';
  return '$core\n$title${optional.join(' · ')}';
}

class _ExportSection extends StatelessWidget {
  const _ExportSection({
    required this.encryptedExport,
    required this.extras,
    required this.passphrase,
    required this.confirmPassphrase,
    required this.error,
    required this.export,
    required this.canShare,
    required this.busy,
    required this.onEncryptionChanged,
    required this.onExtraChanged,
    required this.onPasswordChanged,
    required this.onPrepare,
    required this.onWrite,
  });
  final bool encryptedExport, canShare, busy;
  final Set<_BackupExtra> extras;
  final TextEditingController passphrase, confirmPassphrase;
  final String? error;
  final LedgerBackupSnapshot? export;
  final ValueChanged<bool> onEncryptionChanged;
  final void Function(_BackupExtra, bool) onExtraChanged;
  final ValueChanged<String> onPasswordChanged;
  final VoidCallback? onPrepare;
  final ValueChanged<BuildContext> onWrite;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final snapshot = export;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSubTabs<bool>(
          options: {
            false: l10n.v2BackupModePlain,
            true: l10n.v2BackupModeEncrypted,
          },
          value: encryptedExport,
          onChanged: (value) {
            if (!busy) onEncryptionChanged(value);
          },
        ),
        if (encryptedExport)
          AppSection(
            children: [
              AppFieldBox(
                label: l10n.v2BackupPassword,
                controller: passphrase,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: onPasswordChanged,
              ),
              AppFieldBox(
                label: l10n.v2BackupPasswordConfirm,
                controller: confirmPassphrase,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                errorText: error,
                onChanged: onPasswordChanged,
              ),
            ],
          ),
        AppSection(
          header: l10n.v2BackupIncludeTitle,
          children: [
            for (final extra in _BackupExtra.values)
              AppSwitchRow(
                title: extra.label(l10n),
                value: extras.contains(extra),
                onChanged: busy
                    ? null
                    : (value) => onExtraChanged(extra, value),
              ),
          ],
        ),
        SettingsButtonBlock(
          AppButton(
            expand: true,
            kind: AppButtonKind.tonal,
            icon: Icons.backup_outlined,
            label: l10n.generateBackupPreview,
            onPressed: onPrepare,
          ),
        ),
        if (snapshot != null) ...[
          AppSection(
            header: l10n.exportPreview,
            children: [
              SettingsNoteRow(
                _counts(l10n, snapshot),
                color: context.palette.text,
              ),
              SettingsNoteRow(
                l10n.backupGeneratedTime(
                  _backupTime(l10n, snapshot.exportedAt),
                ),
              ),
            ],
          ),
          SettingsButtonBlock(
            Builder(
              builder: (buttonContext) => AppButton(
                expand: true,
                icon: canShare ? Icons.ios_share : Icons.save_alt,
                label: !canShare
                    ? l10n.saveJsonBackup
                    : encryptedExport
                    ? l10n.v2BackupModeEncrypted
                    : l10n.shareUnencryptedBackup,
                onPressed: busy ? null : () => onWrite(buttonContext),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _RestoreSection extends StatelessWidget {
  const _RestoreSection({
    required this.preview,
    required this.restoreMode,
    required this.enabled,
    required this.onModeChanged,
    required this.onPick,
    required this.onRestore,
  });
  final LedgerRestorePreview? preview;
  final BackupRestoreMode restoreMode;
  final bool enabled;
  final ValueChanged<BackupRestoreMode> onModeChanged;
  final VoidCallback onPick, onRestore;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    final preview = this.preview;
    final canRestoreNow =
        enabled &&
        preview != null &&
        (restoreMode != BackupRestoreMode.emptyOnly || preview.canRestore);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
          child: Text(
            l10n.v2BackupRestoreMode,
            style: context.sectionTitleStyle,
          ),
        ),
        AppSubTabs<BackupRestoreMode>(
          options: {
            BackupRestoreMode.emptyOnly: l10n.v2BackupRestoreEmpty,
            BackupRestoreMode.merge: l10n.v2BackupRestoreMerge,
            BackupRestoreMode.overwrite: l10n.v2BackupRestoreOverwrite,
          },
          value: restoreMode,
          onChanged: onModeChanged,
        ),
        SettingsButtonBlock(
          AppButton(
            expand: true,
            kind: AppButtonKind.tonal,
            icon: Icons.file_open_outlined,
            label: l10n.chooseJsonPreviewRestore,
            onPressed: enabled ? onPick : null,
          ),
        ),
        if (preview != null) ...[
          AppSection(
            header: l10n.restorePreview,
            footer: _hasOptionalExtras(preview.snapshot)
                ? l10n.backupExcludedSecrets
                : l10n.restoreContentsHelp,
            children: [
              SettingsNoteRow(
                _counts(
                  l10n,
                  preview.snapshot,
                  localCounts: preview.localCounts,
                  overwrite: restoreMode == BackupRestoreMode.overwrite,
                ),
                color: p.text,
              ),
              SettingsNoteRow(
                l10n.backupTime(_backupTime(l10n, preview.snapshot.exportedAt)),
              ),
              if (restoreMode == BackupRestoreMode.emptyOnly)
                for (final conflict in preview.conflictsFor(l10n))
                  SettingsNoteRow(conflict, color: p.red),
            ],
          ),
          SettingsButtonBlock(
            AppButton(
              expand: true,
              destructive: restoreMode == BackupRestoreMode.overwrite,
              label: switch (restoreMode) {
                BackupRestoreMode.emptyOnly => l10n.restoreToEmptyLedger,
                BackupRestoreMode.merge => l10n.v2BackupRestoreMerge,
                BackupRestoreMode.overwrite => l10n.v2BackupRestoreOverwrite,
              },
              onPressed: canRestoreNow ? onRestore : null,
            ),
          ),
        ],
      ],
    );
  }
}
