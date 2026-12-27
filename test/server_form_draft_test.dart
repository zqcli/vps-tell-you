import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_form.dart';
import 'package:vps_tell_you/servers/server_record.dart';

import 'support/form_test_helpers.dart';

class _Ledger extends LedgerController {
  _Ledger(super.store);
  Completer<void>? pending;

  @override
  Future<T> mutate<T>(Future<T> Function() action) async {
    await pending?.future;
    return super.mutate(action);
  }
}

void main() {
  late Directory directory;
  late LedgerStore store;
  late _Ledger ledger;
  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('server-draft-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite3',
    );
    ledger = _Ledger(store);
    await ledger.refresh();
  });
  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  Finder key(String id) => find.byKey(ValueKey(id));
  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    ServerRecord? record,
    bool hardware = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showAppModal<String>(
                context,
                builder: (_) => ServerForm(
                  controller: ledger,
                  record: record,
                  focusHardware: hardware,
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tap(tester, find.text('Open'));
  }

  Future<void> toggle(WidgetTester tester, String id) async {
    await tester.ensureVisible(key(id));
    await tester.pumpAndSettle();
    await tap(tester, key(id));
  }

  Future<void> pull(WidgetTester tester) async {
    await tester.dragFrom(const Offset(190, 90), const Offset(0, 550));
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  testWidgets(
    'first screen prioritizes addresses and billing; restored draft exits directly',
    (tester) async {
      await open(tester);
      var y = 0.0;
      for (final id in [
        'field-name',
        'form-provider',
        'field-group',
        'resource-ip',
        'resource-ipv6',
        'resource-hostname',
        'field-billing',
      ]) {
        expect(key(id).hitTestable(), findsOneWidget);
        final next = tester.getCenter(key(id)).dy;
        expect(next, greaterThan(y));
        y = next;
      }
      for (final id in [
        'field-tags',
        'field-panel-url',
        'resource-vcpu',
        'resource-trafficBytes',
        'field-notes',
      ]) {
        expect(key(id), findsNothing);
      }
      await tester.enterText(key('field-name'), 'Tokyo-2');
      await tap(tester, find.text('取消'));
      await tap(tester, find.text('继续编辑'));
      expect(
        tester.widget<TextField>(key('field-name')).controller!.text,
        'Tokyo-2',
      );
      await tester.enterText(key('field-name'), '');
      await toggle(tester, 'resource-toggle');
      await back(tester);
      expect(find.byType(ServerForm), findsNothing);
      expect(await store.servers(), isEmpty);
    },
  );

  testWidgets(
    'sheet drag and system back protect an unsaved provider even without a name',
    (tester) async {
      await open(tester);
      await tap(tester, key('form-provider'));
      await tester.enterText(key('list-search'), 'Draft Host');
      await tester.pumpAndSettle();
      await tap(tester, key('picker-provider-new-named'));
      await pull(tester);
      await tap(tester, find.text('继续编辑'));
      expect(find.text('Draft Host'), findsOneWidget);
      await back(tester);
      await tap(tester, find.text('放弃更改'));
      expect(find.byType(ServerForm), findsNothing);
      expect(await store.providers(), isEmpty);
      expect(await store.servers(), isEmpty);
    },
  );

  testWidgets('group and billing choices compare against opening values', (
    tester,
  ) async {
    await ledger.saveGroup('Tokyo');
    await open(tester);
    await toggle(tester, 'form-details-toggle');
    await chooseOption(tester, key('field-group'), 'Tokyo');
    await back(tester);
    await tap(tester, find.text('继续编辑'));
    await chooseOption(tester, key('field-group'), '未分组');
    final billing = key('field-billing');
    await tester.ensureVisible(billing);
    await tap(tester, find.descendant(of: billing, matching: find.text('预付')));
    expect(find.text('到期日默认为开始日加一个周期，可修改。'), findsOneWidget);
    expect(find.text('免费填 0，不确定选“未知”。'), findsOneWidget);
    await back(tester);
    await tap(tester, find.text('继续编辑'));
    await tap(tester, find.descendant(of: billing, matching: find.text('未知')));
    await tap(tester, find.text('取消'));
    expect(find.byType(ServerForm), findsNothing);
  });

  testWidgets(
    'invalid collapsed capacity reopens at the error; notes and legacy IP survive',
    (tester) async {
      final now = DateTime.utc(2026);
      await store.saveServer(
        ServerRecord(
          id: 'old',
          name: 'Legacy',
          vendor: '',
          host: '192.0.2.4',
          createdAt: now,
          updatedAt: now,
        ),
        isNew: true,
      );
      await ledger.refresh();
      await open(tester, record: ledger.byId('old'), hardware: true);
      expect(key('resource-vcpu').hitTestable(), findsOneWidget);
      final disk = key('resource-diskBytes');
      await tester.enterText(disk, '0');
      await toggle(tester, 'resource-toggle');
      await back(tester);
      await tap(tester, find.text('继续编辑'));
      await toggle(tester, 'form-notes-toggle');
      await tester.enterText(key('field-notes'), 'Local note');
      await toggle(tester, 'form-notes-toggle');
      await tap(tester, find.text('保存'));
      expect(disk.hitTestable(), findsOneWidget);
      expect(find.text('请填写大于 0 的容量，精确到整字节').hitTestable(), findsOneWidget);
      expect(fieldController(tester, 'resource-diskBytes').text, '0');
      await tester.enterText(disk, '20');
      await tap(tester, find.text('保存'));
      expect(find.byType(ServerForm), findsNothing);
      final saved = (await store.servers()).single;
      expect(saved.notes, 'Local note');
      expect(saved.host, isEmpty);
      expect(saved.resources!.ip, '192.0.2.4');
      expect(saved.resources!.diskBytes, 20 << 30);
    },
  );

  testWidgets('restoring traffic options allows direct drag dismissal', (
    tester,
  ) async {
    await open(tester);
    await toggle(tester, 'resource-traffic-toggle');
    final unlimited = key('resource-traffic-unlimited');
    await tap(tester, unlimited);
    await back(tester);
    await tap(tester, find.text('继续编辑'));
    await tap(tester, unlimited);
    await tester.ensureVisible(key('field-name'));
    await tester.pumpAndSettle();
    await pull(tester);
    expect(find.byType(ServerForm), findsNothing);
    expect(await store.servers(), isEmpty);
  });

  testWidgets('saving blocks all dismissal paths and exits on success', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(key('field-name'), 'Pending');
    ledger.pending = Completer<void>();
    await tester.tap(find.text('保存'));
    await tester.pump();
    await tester.tap(find.text('取消'));
    await tester.binding.handlePopRoute();
    await tester.dragFrom(const Offset(190, 90), const Offset(0, 550));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ServerForm), findsOneWidget);
    expect(find.text('继续编辑'), findsNothing);
    ledger.pending!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(ServerForm), findsNothing);
    expect((await store.servers()).single.name, 'Pending');
  });
}
