import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' as files;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../data/backup_crypto.dart';
import '../data/ledger_store.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/locale_preference.dart';
import '../l10n/localized_message.dart';
import '../servers/ledger_controller.dart';
import '../servers/refresh_failure_notice.dart';
import 'settings_widgets.dart';

enum BackupShareOutcome {
  selected,
  dismissed,
  unknown,
  unsupported,
  busy,
  failed,
}

typedef BackupShareInvoker = Future<ShareResult> Function(ShareParams);

/// Injectable native boundary for backup file export/import.
class LedgerBackupTransfer {
  LedgerBackupTransfer({BackupShareInvoker? invoke})
    : _invoke = invoke ?? SharePlus.instance.share;
  final BackupShareInvoker _invoke;
  bool _sharing = false;

  bool get canShare =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static files.XTypeGroup get jsonType => jsonTypeFor(defaultLocalizations);
  static files.XTypeGroup jsonTypeFor(AppLocalizations l10n) =>
      files.XTypeGroup(
        label: l10n.jsonLedgerBackup,
        extensions: ['json'],
        mimeTypes: ['application/json'],
        uniformTypeIdentifiers: ['public.json'],
      );

  Future<String?> pickBackup({AppLocalizations? l10n}) async {
    final file = await files.openFile(
      acceptedTypeGroups: [jsonTypeFor(l10n ?? defaultLocalizations)],
    );
    if (file == null) return null;
    return readBackupFile(file);
  }

  Future<String> readBackupFile(files.XFile file) async {
    final limit = math.max(
      LedgerBackupSnapshot.maxBytes,
      BackupCrypto.maxEnvelopeBytes,
    );
    if (await file.length() > limit) {
      throw LocalizedFormatException((l10n) => l10n.backupTooLarge);
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in file.openRead()) {
      if (bytes.length + chunk.length > limit) {
        throw LocalizedFormatException((l10n) => l10n.backupTooLarge);
      }
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes());
  }

  String _filename(LedgerBackupSnapshot snapshot, {bool encrypted = false}) =>
      'vps-tell-you-ledger-${snapshot.exportedAt.substring(0, 10)}'
      '${encrypted ? '-encrypted' : ''}.json';

  Future<String?> saveBackup(
    LedgerBackupSnapshot snapshot, {
    AppLocalizations? l10n,
  }) => saveRawBackup(
    _filename(snapshot),
    snapshot.encode(),
    l10n: l10n,
  );

  Future<String?> saveRawBackup(
    String name,
    String content, {
    AppLocalizations? l10n,
  }) async {
    final location = await files.getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: [jsonTypeFor(l10n ?? defaultLocalizations)],
    );
    if (location == null) return null;
    await files.XFile.fromData(
      Uint8List.fromList(utf8.encode(content)),
      mimeType: 'application/json',
      name: name,
    ).saveTo(location.path);
    return location.path;
  }

  Future<BackupShareOutcome> shareBackup(
    LedgerBackupSnapshot snapshot, {
    Rect? origin,
  }) => shareRawBackup(
    _filename(snapshot),
    snapshot.encode(),
    origin: origin,
  );

  Future<BackupShareOutcome> shareRawBackup(
    String name,
    String content, {
    Rect? origin,
  }) async {
    if (!canShare) return BackupShareOutcome.unsupported;
    if (_sharing) return BackupShareOutcome.busy;
    if (origin != null && (!origin.isFinite || origin.isEmpty)) {
      throw ArgumentError('Invalid share-sheet origin');
    }
    _sharing = true;
    try {
      final result = await _invoke(
        ShareParams(
          files: [
            XFile.fromData(
              Uint8List.fromList(utf8.encode(content)),
              mimeType: 'application/json',
            ),
          ],
          fileNameOverrides: [name],
          sharePositionOrigin: origin,
          downloadFallbackEnabled: false,
        ),
      );
      return switch (result.status) {
        ShareResultStatus.success => BackupShareOutcome.selected,
        ShareResultStatus.dismissed => BackupShareOutcome.dismissed,
        ShareResultStatus.unavailable => BackupShareOutcome.unknown,
      };
    } catch (_) {
      return BackupShareOutcome.failed;
    } finally {
      _sharing = false;
    }
  }
}

class BackupPage extends StatefulWidget {
  const BackupPage({super.key, required this.controller, this.transfer});
  final LedgerController controller;
  final LedgerBackupTransfer? transfer;
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  late final transfer = widget.transfer ?? LedgerBackupTransfer();
  LedgerBackupSnapshot? exportSnapshot;
  LedgerRestorePreview? restorePreview;
  bool busy = false;
  LocalizedText? status;

  // Export options (v3)
  bool encryptedExport = false;
  bool includeNotes = false;
  bool includeSnippets = false;
  bool includeSshConfigs = false;
  bool includeReminderRules = false;
  bool includePreferences = false;
  final _passphrase = TextEditingController();
  final _confirmPassphrase = TextEditingController();
  String? _passphraseError;

  // Restore options
  BackupRestoreMode restoreMode = BackupRestoreMode.emptyOnly;

  @override
  void dispose() {
    _passphrase.dispose();
    _confirmPassphrase.dispose();
    super.dispose();
  }

  void _invalidateExport() {
    if (exportSnapshot != null) exportSnapshot = null;
  }

  Future<void> prepareExport() async {
    if (busy) return;
    final l10n = context.l10n;
    if (encryptedExport) {
      if (_passphrase.text.length < 6) {
        setState(() => _passphraseError = l10n.v2BackupPasswordTooShort);
        return;
      }
      if (_passphrase.text != _confirmPassphrase.text) {
        setState(() => _passphraseError = l10n.v2BackupPasswordMismatch);
        return;
      }
    }
    setState(() {
      _passphraseError = null;
      busy = true;
      status = null;
      exportSnapshot = null;
    });
    try {
      final snapshot = await widget.controller.store.exportLedgerBackup(
        includeNotes: includeNotes,
        includeSnippets: includeSnippets,
        includeSshConfigs: includeSshConfigs,
        includeReminderRules: includeReminderRules,
        includePreferences: includePreferences,
      );
      if (mounted) {
        setState(() => exportSnapshot = snapshot);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => status = LocalizedText((l10n) => l10n.backupExportInvalid),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> writeExport(BuildContext buttonContext) async {
    final snapshot = exportSnapshot;
    final l10n = context.l10n;
    if (busy || snapshot == null) return;
    if (encryptedExport) {
      if (_passphrase.text.length < 6) {
        setState(() => _passphraseError = l10n.v2BackupPasswordTooShort);
        return;
      }
      if (_passphrase.text != _confirmPassphrase.text) {
        setState(() => _passphraseError = l10n.v2BackupPasswordMismatch);
        return;
      }
    }
    final box = buttonContext.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    setState(() {
      _passphraseError = null;
      busy = true;
      status = null;
    });
    try {
      final encryptedName =
          'vps-tell-you-ledger-${snapshot.exportedAt.substring(0, 10)}-encrypted.json';
      final encryptedPayload = encryptedExport
          ? await BackupCrypto.encrypt(snapshot.encode(), _passphrase.text)
          : null;
      LocalizedText result;
      if (transfer.canShare) {
        final outcome = encryptedPayload != null
            ? await transfer.shareRawBackup(
                encryptedName,
                encryptedPayload,
                origin: origin,
              )
            : await transfer.shareBackup(snapshot, origin: origin);
        result = LocalizedText(
          (l10n) => switch (outcome) {
            BackupShareOutcome.selected => l10n.backupShareSelected,
            BackupShareOutcome.dismissed => l10n.backupShareCancelled,
            BackupShareOutcome.unknown => l10n.backupShareUnknown,
            BackupShareOutcome.unsupported => l10n.systemShareUnsupported,
            BackupShareOutcome.busy => l10n.completeCurrentShare,
            BackupShareOutcome.failed => l10n.backupShareFailed,
          },
        );
      } else {
        final path = encryptedPayload != null
            ? await transfer.saveRawBackup(
                encryptedName,
                encryptedPayload,
                l10n: l10n,
              )
            : await transfer.saveBackup(snapshot, l10n: l10n);
        result = LocalizedText(
          (l10n) => path == null
              ? l10n.backupSaveCancelled
              : l10n.backupSavedPath(path),
        );
      }
      if (mounted) setState(() => status = result);
    } catch (_) {
      if (mounted) {
        setState(() => status = LocalizedText((l10n) => l10n.backupSaveFailed));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String?> _promptDecryptPassword() {
    final controller = TextEditingController();
    return showAppSheet<String>(
      context,
      title: context.l10n.v2BackupEnterPassword,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSection(
              topSpacing: 4,
              children: [
                AppFieldBox(
                  label: sheetContext.l10n.v2BackupPassword,
                  controller: controller,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) =>
                      Navigator.pop(sheetContext, controller.text),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: AppButton(
                label: sheetContext.l10n.v2Done,
                expand: true,
                onPressed: () => Navigator.pop(sheetContext, controller.text),
              ),
            ),
          ],
        ),
      ),
    ).whenComplete(controller.dispose);
  }

  Future<void> pickRestore() async {
    if (busy) return;
    setState(() {
      busy = true;
      status = null;
      restorePreview = null;
    });
    try {
      var source = await transfer.pickBackup(l10n: context.l10n);
      if (!mounted) return;
      if (source == null) {
        setState(
          () => status = LocalizedText((l10n) => l10n.backupSelectionCancelled),
        );
        return;
      }
      if (BackupCrypto.isEncrypted(source)) {
        setState(() => busy = false);
        final password = await _promptDecryptPassword();
        if (!mounted || password == null || password.isEmpty) return;
        setState(() => busy = true);
        try {
          source = await BackupCrypto.decrypt(source, password);
        } catch (_) {
          if (mounted) {
            setState(
              () => status = LocalizedText((l10n) => l10n.v2BackupWrongPassword),
            );
          }
          return;
        }
      }
      final snapshot = LedgerBackupSnapshot.decode(source);
      final preview = await widget.controller.store.previewLedgerRestore(
        snapshot,
      );
      if (mounted) setState(() => restorePreview = preview);
    } catch (_) {
      if (mounted) {
        setState(
          () => status = LocalizedText((l10n) => l10n.backupReadInvalid),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _clearDemoAndRefresh() async {
    final l10n = context.l10n;
    final ok = await showAppConfirm(
      context,
      title: l10n.v2ClearDemoTitle,
      message: l10n.v2ClearDemoMessage,
      action: l10n.v2ClearDemo,
      dangerous: true,
    );
    if (!ok || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.controller.clearDemoData();
      if (restorePreview != null && mounted) {
        final refreshed = await widget.controller.store.previewLedgerRestore(
          restorePreview!.snapshot,
        );
        if (mounted) setState(() => restorePreview = refreshed);
      }
      if (mounted) showAppToast(context, l10n.v2ClearDemoDone);
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool _hasOptionalExtras(LedgerBackupSnapshot snap) =>
      snap.includeNotes ||
      snap.appSettings != null ||
      snap.extras.containsKey('snippets') ||
      snap.extras.containsKey('ssh_configurations') ||
      snap.extras.containsKey('reminder_rules') ||
      snap.extras.containsKey('app_preferences');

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

  Future<void> restore() async {
    final preview = restorePreview;
    if (busy || preview == null) return;
    if (restoreMode == BackupRestoreMode.emptyOnly && !preview.canRestore) {
      return;
    }
    final l10n = context.l10n;
    final snap = preview.snapshot;
    final overwrite = restoreMode == BackupRestoreMode.overwrite;
    final included = _optionalItems(
      l10n,
      snap,
      localCounts: preview.localCounts,
      overwrite: overwrite,
    );
    final counts = _counts(l10n, preview.counts);
    final extrasLine = included.isEmpty
        ? ''
        : '\n${l10n.v2BackupIncludeTitle}: ${included.join(' · ')}';
    final String confirmTitle;
    final String confirmMessage;
    final String confirmAction;
    switch (restoreMode) {
      case BackupRestoreMode.overwrite:
        confirmTitle = l10n.v2BackupRestoreOverwrite;
        confirmMessage =
            '${l10n.v2BackupRestoreOverwriteConfirm}\n$counts$extrasLine';
        confirmAction = l10n.v2BackupRestoreOverwrite;
      case BackupRestoreMode.merge:
        confirmTitle = l10n.v2BackupRestoreMerge;
        confirmMessage = '$counts$extrasLine\n${l10n.backupExcludedSecrets}';
        confirmAction = l10n.v2BackupRestoreMerge;
      case BackupRestoreMode.emptyOnly:
        confirmTitle = l10n.restoreEmptyLedgerQuestion;
        confirmMessage = included.isEmpty
            ? l10n.restoreConfirmation(counts)
            : '$counts$extrasLine\n${l10n.backupExcludedSecrets}';
        confirmAction = l10n.confirmRestore;
    }
    final confirmed = await showAppConfirm(
      context,
      title: confirmTitle,
      message: confirmMessage,
      action: confirmAction,
      dangerous: overwrite,
    );
    if (!confirmed || !mounted) return;
    setState(() {
      busy = true;
      status = null;
    });
    try {
      final result = await widget.controller.restoreLedgerBackup(
        preview.snapshot,
        mode: restoreMode,
      );
      if (mounted) {
        setState(() {
          restorePreview = null;
          status = restoreMode == BackupRestoreMode.merge
              ? LocalizedText(
                  (l10n) => l10n.v2BackupRestoreMerged(
                    result.inserted,
                    result.skipped,
                  ),
                )
              : LocalizedText((l10n) => l10n.ledgerRestored);
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => status = error is LocalizedMessage
              ? LocalizedText((l10n) => error.messageFor(l10n))
              : LocalizedText((l10n) => l10n.restoreFailed),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _backupTime(String value) => context.l10n.deviceTime(
    DateTime.parse(value).toLocal().toString().substring(0, 19),
  );

  String _counts(
    AppLocalizations l10n,
    Map<String, int> counts, {
    LedgerBackupSnapshot? snapshot,
    Map<String, int> localCounts = const {},
    bool overwrite = false,
  }) {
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
    if (snapshot == null) return core;
    final optional = _optionalItems(
      l10n,
      snapshot,
      localCounts: localCounts,
      overwrite: overwrite,
    );
    if (optional.isEmpty) return core;
    return '$core\n${optional.join(' · ')}';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final l10n = context.l10n;
      final p = context.palette;
      final export = exportSnapshot;
      final preview = restorePreview;
      final hasOnlyDemo =
          widget.controller.records.isNotEmpty &&
          widget.controller.records.every((r) => r.isDemo);
      final canRestoreNow =
          !busy &&
          preview != null &&
          widget.controller.canMutate &&
          (restoreMode != BackupRestoreMode.emptyOnly || preview.canRestore);

      return AppScaffold(
        title: l10n.ledgerBackupRestore,
        largeTitle: false,
        actions: [
          AppHelpButton(
            title: l10n.v2BackupHelpTitle,
            items: [
              if (!encryptedExport) l10n.backupContentsWarning,
              if (encryptedExport)
                '${l10n.v2BackupModeEncrypted} · ${l10n.v2BackupPasswordTooShort}',
              l10n.backupExcludedSecrets,
              if (includeNotes ||
                  includeSnippets ||
                  includeSshConfigs ||
                  includeReminderRules ||
                  includePreferences)
                '${l10n.v2BackupIncludeTitle}: ${[
                  if (includeNotes) l10n.v2BackupIncludeNotes,
                  if (includeSnippets) l10n.v2BackupIncludeSnippets,
                  if (includeSshConfigs) l10n.v2BackupIncludeSsh,
                  if (includeReminderRules) l10n.v2BackupIncludeReminders,
                  if (includePreferences) l10n.v2BackupIncludePrefs,
                ].join(' · ')}',
              if (!includeSshConfigs) l10n.backupExcludedConnections,
              if (!includeNotes && !includeSnippets) l10n.backupExcludedNotes,
              if (!includeReminderRules && !includePreferences)
                l10n.backupExcludedPreferences,
              switch (restoreMode) {
                BackupRestoreMode.emptyOnly => l10n.restoreEmptyOnlyHelp,
                BackupRestoreMode.merge => l10n.v2BackupRestoreMerge,
                BackupRestoreMode.overwrite =>
                  l10n.v2BackupRestoreOverwriteConfirm,
              },
            ],
          ),
        ],
        children: [
          if (widget.controller.refreshFailed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: RefreshFailureNotice(controller: widget.controller),
            ),
          const SizedBox(height: 10),
          AppSubTabs<bool>(
            options: {
              false: l10n.v2BackupModePlain,
              true: l10n.v2BackupModeEncrypted,
            },
            value: encryptedExport,
            onChanged: (v) => setState(() {
              encryptedExport = v;
              _passphraseError = null;
              _invalidateExport();
            }),
          ),
          if (encryptedExport)
            AppSection(
              children: [
                AppFieldBox(
                  label: l10n.v2BackupPassword,
                  controller: _passphrase,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => setState(() => _passphraseError = null),
                ),
                AppFieldBox(
                  label: l10n.v2BackupPasswordConfirm,
                  controller: _confirmPassphrase,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  errorText: _passphraseError,
                  onChanged: (_) => setState(() => _passphraseError = null),
                ),
              ],
            ),
          AppSection(
            header: l10n.v2BackupIncludeTitle,
            children: [
              AppSwitchRow(
                title: l10n.v2BackupIncludeNotes,
                value: includeNotes,
                onChanged: busy
                    ? null
                    : (v) => setState(() {
                        includeNotes = v;
                        _invalidateExport();
                      }),
              ),
              AppSwitchRow(
                title: l10n.v2BackupIncludeSnippets,
                value: includeSnippets,
                onChanged: busy
                    ? null
                    : (v) => setState(() {
                        includeSnippets = v;
                        _invalidateExport();
                      }),
              ),
              AppSwitchRow(
                title: l10n.v2BackupIncludeSsh,
                value: includeSshConfigs,
                onChanged: busy
                    ? null
                    : (v) => setState(() {
                        includeSshConfigs = v;
                        _invalidateExport();
                      }),
              ),
              AppSwitchRow(
                title: l10n.v2BackupIncludeReminders,
                value: includeReminderRules,
                onChanged: busy
                    ? null
                    : (v) => setState(() {
                        includeReminderRules = v;
                        _invalidateExport();
                      }),
              ),
              AppSwitchRow(
                title: l10n.v2BackupIncludePrefs,
                value: includePreferences,
                onChanged: busy
                    ? null
                    : (v) => setState(() {
                        includePreferences = v;
                        _invalidateExport();
                      }),
              ),
            ],
          ),
          SettingsButtonBlock(
            AppButton(
              expand: true,
              kind: AppButtonKind.tonal,
              icon: Icons.backup_outlined,
              label: l10n.generateBackupPreview,
              onPressed: busy || widget.controller.busy ? null : prepareExport,
            ),
          ),
          if (export != null) ...[
            AppSection(
              header: l10n.exportPreview,
              children: [
                SettingsNoteRow(_counts(l10n, export.counts), color: p.text),
                SettingsNoteRow(
                  l10n.backupGeneratedTime(_backupTime(export.exportedAt)),
                ),
              ],
            ),
            SettingsButtonBlock(
              Builder(
                builder: (buttonContext) => AppButton(
                  expand: true,
                  icon: transfer.canShare ? Icons.ios_share : Icons.save_alt,
                  label: encryptedExport
                      ? (transfer.canShare
                            ? l10n.v2BackupModeEncrypted
                            : l10n.saveJsonBackup)
                      : (transfer.canShare
                            ? l10n.shareUnencryptedBackup
                            : l10n.saveJsonBackup),
                  onPressed: busy ? null : () => writeExport(buttonContext),
                ),
              ),
            ),
          ],
          if (hasOnlyDemo) ...[
            const SizedBox(height: 14),
            AppBanner(
              tone: AppTone.amber,
              icon: Icons.cleaning_services_outlined,
              text: l10n.v2ClearDemo,
              onTap: busy ? null : _clearDemoAndRefresh,
            ),
          ],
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
            onChanged: (mode) => setState(() => restoreMode = mode),
          ),
          SettingsButtonBlock(
            AppButton(
              expand: true,
              kind: AppButtonKind.tonal,
              icon: Icons.file_open_outlined,
              label: l10n.chooseJsonPreviewRestore,
              onPressed: busy || !widget.controller.canMutate
                  ? null
                  : pickRestore,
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
                    preview.counts,
                    snapshot: preview.snapshot,
                    localCounts: preview.localCounts,
                    overwrite: restoreMode == BackupRestoreMode.overwrite,
                  ),
                  color: p.text,
                ),
                SettingsNoteRow(
                  l10n.backupTime(_backupTime(preview.snapshot.exportedAt)),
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
                onPressed: canRestoreNow ? restore : null,
              ),
            ),
          ],
          if (busy)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: LinearProgressIndicator(),
            ),
          if (status != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
              child: SelectableText(
                status!.messageFor(l10n),
                style: context.footnoteStyle,
              ),
            ),
        ],
      );
    },
  );
}
