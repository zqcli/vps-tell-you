import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:file_selector/file_selector.dart' as files;
import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';

import '../data/backup_crypto.dart';
import '../data/ledger_store.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/locale_preference.dart';
import '../l10n/localized_message.dart';

enum BackupShareOutcome {
  selected,
  dismissed,
  unknown,
  unsupported,
  busy,
  failed,
}

typedef BackupShareInvoker = Future<ShareResult> Function(ShareParams);

abstract interface class BackupTransfer {
  bool get canShare;
  Future<String?> pickBackup({AppLocalizations? l10n});
  Future<LocalizedMessage> writeBackup(
    LedgerBackupSnapshot snapshot, {
    required AppLocalizations l10n,
    String? encryptedPayload,
    Rect? origin,
  });
}

/// Injectable native boundary for backup file export/import.
class LedgerBackupTransfer implements BackupTransfer {
  LedgerBackupTransfer({BackupShareInvoker? invoke})
    : _invoke = invoke ?? SharePlus.instance.share;
  final BackupShareInvoker _invoke;
  bool _sharing = false;

  @override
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

  @override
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

  @override
  Future<LocalizedMessage> writeBackup(
    LedgerBackupSnapshot snapshot, {
    required AppLocalizations l10n,
    String? encryptedPayload,
    Rect? origin,
  }) async {
    if (canShare) {
      final outcome = encryptedPayload != null
          ? await shareRawBackup(
              _filename(snapshot, encrypted: true),
              encryptedPayload,
              origin: origin,
            )
          : await shareBackup(snapshot, origin: origin);
      return LocalizedText(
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
          ? await saveRawBackup(
              _filename(snapshot, encrypted: true),
              encryptedPayload,
              l10n: l10n,
            )
          : await saveBackup(snapshot, l10n: l10n);
      return LocalizedText(
        (l10n) => path == null
            ? l10n.backupSaveCancelled
            : l10n.backupSavedPath(path),
      );
    }
  }

  Future<String?> saveBackup(
    LedgerBackupSnapshot snapshot, {
    AppLocalizations? l10n,
  }) => saveRawBackup(_filename(snapshot), snapshot.encode(), l10n: l10n);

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
  }) => shareRawBackup(_filename(snapshot), snapshot.encode(), origin: origin);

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
