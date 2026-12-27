import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart'
    show
        CupertinoAlertDialog,
        CupertinoActionSheetAction,
        CupertinoDialogAction;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/connections/snippet.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/data/backup_crypto.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/l10n/locale_preference.dart';
import 'package:vps_tell_you/l10n/localized_message.dart';
import 'package:vps_tell_you/security/security_models.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/settings/backup_page.dart';

import 'ledger_backup_test.dart' show backupNow, backupServer;

LedgerBackupSnapshot emptyBackup() => LedgerBackupSnapshot.decode(
  jsonEncode({
    'format': LedgerBackupSnapshot.format,
    'version': 1,
    'exported_at': backupNow.toIso8601String(),
    'groups': [],
    'servers': [],
    'payments': [],
    'service_periods': [],
    'fx': {
      'display_currency': 'CNY',
      'usd_to_cny': null,
      'eur_to_cny': null,
      'rate_date': null,
    },
  }),
);

class FakeBackupTransfer extends LedgerBackupTransfer {
  String? source;
  Object? readError;
  int picks = 0, saves = 0, shares = 0;
  bool mobile = false;
  String? savedJson;
  BackupShareOutcome outcome = BackupShareOutcome.dismissed;
  @override
  bool get canShare => mobile;
  @override
  Future<String?> pickBackup({AppLocalizations? l10n}) async {
    picks++;
    if (readError case final error?) throw error;
    return source;
  }

  @override
  Future<String?> saveBackup(
    LedgerBackupSnapshot snapshot, {
    AppLocalizations? l10n,
  }) async {
    saves++;
    savedJson = snapshot.encode();
    return '/synthetic/backup.json';
  }

  @override
  Future<BackupShareOutcome> shareBackup(
    LedgerBackupSnapshot snapshot, {
    Rect? origin,
  }) async {
    shares++;
    savedJson = snapshot.encode();
    return outcome;
  }
}

class MisreportedBackupFile extends XFile {
  MisreportedBackupFile() : super('/never-open-this-synthetic-file');
  @override
  Future<int> length() async => 0;
  @override
  Stream<Uint8List> openRead([int? start, int? end]) async* {
    yield Uint8List(BackupCrypto.maxEnvelopeBytes);
    yield Uint8List(1);
    throw StateError('reader must stop before consuming more input');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('backup native share boundary', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
    tearDown(() => debugDefaultTargetPlatformOverride = null);
    test('bounded file reader rejects stale sizes and invalid UTF-8', () async {
      final transfer = LedgerBackupTransfer();
      expect(
        await transfer.readBackupFile(
          XFile.fromData(
            Uint8List.fromList(utf8.encode(emptyBackup().encode())),
          ),
        ),
        emptyBackup().encode(),
      );
      await expectLater(
        transfer.readBackupFile(MisreportedBackupFile()),
        throwsFormatException,
      );
      await expectLater(
        transfer.readBackupFile(
          XFile.fromData(Uint8List.fromList([0xff, 0xfe])),
        ),
        throwsFormatException,
      );
    });
    test(
      'JSON only, safe filename, explicit origin and no delivery claim',
      () async {
        late ShareParams sent;
        final transfer = LedgerBackupTransfer(
          invoke: (params) async {
            sent = params;
            return const ShareResult(
              'not-trusted-result-text',
              ShareResultStatus.success,
            );
          },
        );
        const origin = Rect.fromLTWH(10, 20, 100, 40);
        expect(
          await transfer.shareBackup(emptyBackup(), origin: origin),
          BackupShareOutcome.selected,
        );
        expect(sent.files!.single.mimeType, 'application/json');
        expect(await sent.files!.single.readAsString(), emptyBackup().encode());
        expect(sent.fileNameOverrides, ['vps-tell-you-ledger-2026-10-06.json']);
        expect(sent.text, isNull);
        expect(sent.uri, isNull);
        expect(sent.sharePositionOrigin, origin);
        expect(sent.downloadFallbackEnabled, isFalse);
        await transfer.writeBackup(
          emptyBackup(),
          l10n: defaultLocalizations,
          encryptedPayload: 'encrypted-envelope',
          origin: origin,
        );
        expect(sent.fileNameOverrides, [
          'vps-tell-you-ledger-2026-10-06-encrypted.json',
        ]);
        expect(await sent.files!.single.readAsString(), 'encrypted-envelope');
      },
    );
    test('dismissed and unavailable remain distinct on iOS', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      for (final entry in {
        ShareResultStatus.dismissed: BackupShareOutcome.dismissed,
        ShareResultStatus.unavailable: BackupShareOutcome.unknown,
      }.entries) {
        final transfer = LedgerBackupTransfer(
          invoke: (_) async => ShareResult('', entry.key),
        );
        expect(await transfer.shareBackup(emptyBackup()), entry.value);
      }
    });
    test(
      'Linux never invokes native share; JSON picker has MIME and UTI',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        var calls = 0;
        final transfer = LedgerBackupTransfer(
          invoke: (_) async {
            calls++;
            return const ShareResult('', ShareResultStatus.success);
          },
        );
        expect(
          await transfer.shareBackup(emptyBackup()),
          BackupShareOutcome.unsupported,
        );
        expect(calls, 0);
        expect(LedgerBackupTransfer.jsonType.extensions, ['json']);
        expect(LedgerBackupTransfer.jsonType.mimeTypes, ['application/json']);
        expect(LedgerBackupTransfer.jsonType.uniformTypeIdentifiers, [
          'public.json',
        ]);
      },
    );
    test(
      'single native sheet, invalid origin rejected, failure guard releases',
      () async {
        final pending = Completer<ShareResult>();
        var calls = 0;
        final transfer = LedgerBackupTransfer(
          invoke: (_) {
            calls++;
            return pending.future;
          },
        );
        await expectLater(
          transfer.shareBackup(emptyBackup(), origin: Rect.zero),
          throwsArgumentError,
        );
        final first = transfer.shareBackup(emptyBackup());
        expect(
          await transfer.shareBackup(emptyBackup()),
          BackupShareOutcome.busy,
        );
        expect(calls, 1);
        pending.completeError(StateError('private plugin details'));
        expect(await first, BackupShareOutcome.failed);
        expect(
          await transfer.shareBackup(emptyBackup()),
          BackupShareOutcome.failed,
        );
        expect(calls, 2);
      },
    );
  });

  group('backup page', () {
    late Directory directory;
    late LedgerStore source, target;
    late LedgerController controller;
    late FakeBackupTransfer transfer;
    setUp(() async {
      sqfliteFfiInit();
      directory = await Directory.systemTemp.createTemp('backup-widget-');
      source = await LedgerStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${directory.path}/source.sqlite',
        clock: () => backupNow,
      );
      target = await LedgerStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${directory.path}/target.sqlite',
        clock: () => backupNow,
      );
      await source.saveServer(backupServer(), isNew: true);
      controller = LedgerController(target, clock: () => backupNow);
      await controller.refresh();
      transfer = FakeBackupTransfer()
        ..source = (await source.exportLedgerBackup()).encode();
    });
    tearDown(() async {
      controller.dispose();
      await source.close();
      await target.close();
      await directory.delete(recursive: true);
    });
    Future<void> mount(WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: BackupPage(controller: controller, transfer: transfer),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      await tester.pump(const Duration(milliseconds: 300));
      if (find.byType(AlertDialog).evaluate().isEmpty &&
          find.byType(CupertinoAlertDialog).evaluate().isEmpty) {
        await tester.pumpAndSettle();
      }
    }

    testWidgets(
      'restore previews counts, cancellation is read-only, confirmation restores',
      (tester) async {
        await mount(tester);
        expect(find.text('明文 JSON'), findsOneWidget);
        expect(find.text('口令加密'), findsOneWidget);
        expect(
          tester
              .widget<AppSubTabs<BackupRestoreMode>>(
                find.byType(AppSubTabs<BackupRestoreMode>),
              )
              .options
              .keys,
          containsAll(BackupRestoreMode.values),
        );
        await tester.tap(find.byType(AppHelpButton));
        await tester.pumpAndSettle();
        expect(find.textContaining('文件未加密'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tap(tester, '选择 JSON 并预览恢复');
        expect(find.text('恢复预览'), findsOneWidget);
        expect(controller.records, isEmpty);
        await tap(tester, '恢复到空台账');
        expect(find.text('恢复到当前空台账？'), findsOneWidget);
        await tap(tester, '取消');
        expect(controller.records, isEmpty);
        await tap(tester, '恢复到空台账');
        await tap(tester, '确认恢复');
        expect(controller.records.single.id, 'server');
        expect(find.textContaining('台账已恢复'), findsOneWidget);
        expect(transfer.saves, 0);
        expect(transfer.shares, 0);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'nonempty destination disables restore and invalid file clears old preview',
      (tester) async {
        await target.saveGroup('Existing');
        await controller.refresh();
        await mount(tester);
        await tap(tester, '选择 JSON 并预览恢复');
        expect(find.text('目标台账已有分组'), findsOneWidget);
        expect(
          tester
              .widget<AppButton>(find.widgetWithText(AppButton, '恢复到空台账'))
              .onPressed,
          isNull,
        );
        transfer.source = '{invalid';
        await tap(tester, '选择 JSON 并预览恢复');
        expect(find.text('恢复预览'), findsNothing);
        expect(
          find.text(defaultLocalizations.backupInvalidJson),
          findsOneWidget,
        );
        expect(controller.groups.single.name, 'Existing');
      },
    );
    testWidgets(
      'restore retains known errors and hides native implementation details',
      (tester) async {
        final l10n = defaultLocalizations;
        await mount(tester);
        transfer.source = jsonEncode({
          'format': LedgerBackupSnapshot.format,
          'version': 999,
        });
        await tap(tester, l10n.chooseJsonPreviewRestore);
        expect(find.text(l10n.backupUnsupportedFormat), findsOneWidget);
        transfer.readError = LocalizedFormatException(
          (messages) => messages.backupTooLarge,
        );
        await tap(tester, l10n.chooseJsonPreviewRestore);
        expect(find.text(l10n.backupTooLarge), findsOneWidget);
        transfer.readError = const FileSystemException(
          'private plugin details',
        );
        await tap(tester, l10n.chooseJsonPreviewRestore);
        expect(find.text(l10n.backupReadInvalid), findsOneWidget);
        expect(find.textContaining('private plugin details'), findsNothing);
        expect(find.text(l10n.restorePreview), findsNothing);
        expect(controller.records, isEmpty);
      },
    );

    testWidgets('failed restore reports rollback and retains the preview', (
      tester,
    ) async {
      final db = await databaseFactoryFfiNoIsolate.openDatabase(
        '${directory.path}/target.sqlite',
      );
      await db.execute('''CREATE TRIGGER reject_restore BEFORE INSERT ON servers
          BEGIN SELECT RAISE(ABORT, 'private sqlite details'); END''');
      await mount(tester);
      await tap(tester, '选择 JSON 并预览恢复');
      await tap(tester, '恢复到空台账');
      await tap(tester, '确认恢复');
      expect(find.text('恢复未完成，现有数据未改动。请重新选择备份并核对恢复模式。'), findsOneWidget);
      expect(find.textContaining('private sqlite details'), findsNothing);
      expect(find.text('恢复预览'), findsOneWidget);
      expect(await target.servers(), isEmpty);
    });

    testWidgets(
      'export preview lists all selected extras even for empty tables',
      (tester) async {
        final l10n = defaultLocalizations;
        final options = [
          l10n.v2BackupIncludeNotes,
          l10n.v2BackupIncludeSnippets,
          l10n.v2BackupIncludeSsh,
          l10n.v2BackupIncludeReminders,
          l10n.v2BackupIncludePrefs,
        ];
        await mount(tester);
        for (final option in options) {
          await tap(tester, option);
        }
        await tap(tester, l10n.generateBackupPreview);
        final preview = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data ?? '')
            .singleWhere(
              (s) => s.contains('${l10n.v2BackupIncludeSnippets} (0)'),
            );
        for (final option in options) {
          expect(preview, contains(option));
        }
        await tap(tester, l10n.v2BackupIncludeNotes);
        expect(find.text(l10n.exportPreview), findsNothing);
      },
    );

    testWidgets(
      'encrypted restore can dismiss the password prompt without a write',
      (tester) async {
        transfer.source = jsonEncode({'format': BackupCrypto.format});
        await mount(tester);
        await tap(tester, defaultLocalizations.chooseJsonPreviewRestore);
        expect(
          find.text(defaultLocalizations.v2BackupEnterPassword),
          findsOneWidget,
        );
        expect(
          tester.widget<EditableText>(find.byType(EditableText)).obscureText,
          isTrue,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text(defaultLocalizations.restorePreview), findsNothing);
        expect(controller.records, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'encrypted export validates both hidden passphrase fields before preview and save',
      (tester) async {
        await mount(tester);
        await tap(tester, '口令加密');
        final fields = find.byType(EditableText);
        expect(fields, findsNWidgets(2));
        for (final field in tester.widgetList<EditableText>(fields)) {
          expect(field.obscureText, isTrue);
        }
        await tap(tester, '生成导出预览');
        expect(find.text('口令至少需要 6 位字符'), findsOneWidget);
        await tester.enterText(fields.first, 'sample-a');
        await tester.enterText(fields.last, 'sample-b');
        await tap(tester, '生成导出预览');
        expect(find.text('两次输入的口令不一致'), findsOneWidget);
        expect(find.text('导出预览'), findsNothing);
        await tester.enterText(fields.last, 'sample-a');
        await tap(tester, '生成导出预览');
        expect(find.text('导出预览'), findsOneWidget);
        await tester.enterText(fields.last, 'sample-b');
        await tap(tester, '保存 JSON 备份');
        expect(find.text('两次输入的口令不一致'), findsOneWidget);
        expect(transfer.saves, 0);
        expect(transfer.shares, 0);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'merge preserves local rows; overwrite requires destructive confirmation',
      (tester) async {
        await target.saveGroup('Existing');
        await controller.refresh();
        await mount(tester);
        for (final mode in ['合并导入', '清空覆盖']) {
          await tap(tester, mode);
          await tap(tester, '选择 JSON 并预览恢复');
          final restore = find.widgetWithText(AppButton, mode);
          await tester.ensureVisible(restore);
          await tester.pumpAndSettle();
          await tester.tap(restore);
          await tester.pumpAndSettle();
          expect(controller.groups.single.name, 'Existing');
          if (mode == '合并导入') {
            expect(find.text('恢复到当前空台账？'), findsNothing);
            await tester.tap(find.widgetWithText(CupertinoDialogAction, mode));
            await tester.pumpAndSettle();
            expect(controller.groups.single.name, 'Existing');
            expect(find.textContaining('已合并导入'), findsOneWidget);
          } else {
            final confirm = find.widgetWithText(
              CupertinoActionSheetAction,
              mode,
            );
            expect(
              tester
                  .widget<CupertinoActionSheetAction>(confirm)
                  .isDestructiveAction,
              isTrue,
            );
            expect(find.textContaining('操作不可撤销'), findsOneWidget);
            await tester.tap(confirm);
            await tester.pumpAndSettle();
            expect(controller.groups, isEmpty);
          }
          expect(controller.records.single.id, 'server');
          expect(tester.takeException(), isNull);
        }
      },
    );
    testWidgets('desktop export requires separate preview and explicit save', (
      tester,
    ) async {
      await mount(tester);
      await tap(tester, '生成导出预览');
      expect(transfer.saves, 0);
      expect(find.text('导出预览'), findsOneWidget);
      await tap(tester, '保存 JSON 备份');
      expect(transfer.saves, 1);
      expect(transfer.shares, 0);
      expect(LedgerBackupSnapshot.decode(transfer.savedJson!).servers, isEmpty);
      expect(find.textContaining('备份已保存'), findsOneWidget);
    });
    testWidgets(
      'mobile dismissal preserves export preview, never claims saved',
      (tester) async {
        transfer.mobile = true;
        await mount(tester);
        await tap(tester, '生成导出预览');
        await tap(tester, '分享未加密备份');
        expect(transfer.shares, 1);
        expect(transfer.saves, 0);
        expect(find.text('导出预览'), findsOneWidget);
        expect(find.text('已取消分享，备份预览仍保留。'), findsOneWidget);
        expect(find.textContaining('备份已保存'), findsNothing);
      },
    );
    testWidgets(
      'overwrite preview and confirmation disclose clearing local snippets when backup has empty snippets list',
      (tester) async {
        await target.saveSnippet(
          const CommandSnippet(
            id: 'local-snip',
            name: 'Local cmd',
            content: 'uptime',
          ),
          isNew: true,
        );
        await controller.refresh();
        final emptySnippetsBackup = await source.exportLedgerBackup(
          includeSnippets: true,
        );
        transfer.source = emptySnippetsBackup.encode();
        await mount(tester);
        await tap(tester, '清空覆盖');
        await tap(tester, '选择 JSON 并预览恢复');
        expect(find.textContaining('1 → 0'), findsOneWidget);
        final restoreBtn = find.widgetWithText(AppButton, '清空覆盖');
        await tester.ensureVisible(restoreBtn);
        await tester.pumpAndSettle();
        await tester.tap(restoreBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('1 → 0'), findsWidgets);
        await tester.tap(
          find.widgetWithText(CupertinoActionSheetAction, '清空覆盖'),
        );
        await tester.pumpAndSettle();
        expect(await target.snippets(), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'overwrite with default backup discloses clearing local SSH configs, reminders, and SFTP bookmarks',
      (tester) async {
        await target.saveServer(backupServer(id: 'local-srv'), isNew: true);
        await target.saveSshConfiguration(
          const SshConfiguration(
            serverId: 'local-srv',
            host: '198.51.100.10',
            port: 22,
            username: 'root',
          ),
        );
        final existingRule = (await target.reminderRules()).single;
        await target.saveReminderRule(
          existingRule.copyWith(enabled: true, leadDays: const [7]),
        );
        await controller.refresh();
        await controller.addSftpBookmark('local-srv', '/var/log');
        final defaultBackup = await source.exportLedgerBackup();
        transfer.source = defaultBackup.encode();
        await mount(tester);
        await tap(tester, '清空覆盖');
        await tap(tester, '选择 JSON 并预览恢复');
        expect(find.textContaining('1 → 0'), findsOneWidget);
        expect(find.textContaining('SSH'), findsWidgets);
        expect(find.textContaining('提醒'), findsWidgets);
        expect(find.textContaining('书签'), findsWidgets);
        final restoreBtn = find.widgetWithText(AppButton, '清空覆盖');
        await tester.ensureVisible(restoreBtn);
        await tester.pumpAndSettle();
        await tester.tap(restoreBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('1 → 0'), findsWidgets);
        await tester.tap(
          find.widgetWithText(CupertinoActionSheetAction, '清空覆盖'),
        );
        await tester.pumpAndSettle();
        expect(await target.sshConfigurations(), isEmpty);
        expect(controller.sftpBookmarks('local-srv'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'overwrite with preferences backup without bookmarks still discloses exact bookmark count cleared',
      (tester) async {
        await target.saveServer(backupServer(id: 'local-srv'), isNew: true);
        await controller.refresh();
        await controller.addSftpBookmark('local-srv', '/var/log');
        await controller.addSftpBookmark('local-srv', '/etc/nginx');
        await source.setPreference('terminal_font_size', '15');
        final prefOnlyBackup = await source.exportLedgerBackup(
          includePreferences: true,
        );
        transfer.source = prefOnlyBackup.encode();
        await mount(tester);
        await tap(tester, '清空覆盖');
        await tap(tester, '选择 JSON 并预览恢复');
        expect(find.textContaining('2 → 0'), findsOneWidget);
        final restoreBtn = find.widgetWithText(AppButton, '清空覆盖');
        await tester.ensureVisible(restoreBtn);
        await tester.pumpAndSettle();
        await tester.tap(restoreBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('2 → 0'), findsWidgets);
        await tester.tap(
          find.widgetWithText(CupertinoActionSheetAction, '清空覆盖'),
        );
        await tester.pumpAndSettle();
        expect(controller.sftpBookmarks('local-srv'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
