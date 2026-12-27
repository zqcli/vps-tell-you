import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/servers/hardware_information_card.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_detail.dart';
import 'package:vps_tell_you/servers/server_form.dart';
import 'package:vps_tell_you/servers/server_record.dart';
import 'package:vps_tell_you/servers/server_resources.dart';

void main() {
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;
  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('hardware-detail-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite3',
    );
    ledger = LedgerController(store);
    await store.saveServer(
      ServerRecord(
        id: 'hardware-detail',
        name: 'Synthetic VPS',
        vendor: 'Synthetic vendor',
        createdAt: DateTime.utc(2026, 10, 6),
        updatedAt: DateTime.utc(2026, 10, 6),
      ),
      isNew: true,
    );
    await ledger.refresh();
  });
  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  test('capacities display in the best binary unit, bytes only below 1 KiB', () {
    String f(int b) => ServerResources.formatBytes(b);
    expect(f(0), '0 B');
    expect(f(1023), '1023 B');
    expect(f(1024), '1 KiB');
    expect(f(1073741824), '1 GiB');
    expect(f(1073741825), '1 GiB');
    // Decimal "2 GB" / "50 GB" style API values: true binary size, 2 decimals.
    expect(f(2000000000), '1.86 GiB');
    expect(f(50000000000), '46.57 GiB');
    expect(f(1610612736), '1.5 GiB');
    expect(f(1048575 * 1024), '1 GiB');
    expect(f(1099511627776), '1 TiB');
    expect(f(9007199254740991), '8 PiB');
  });

  test('editable amount picks MiB / GiB / TiB with short decimals', () {
    ({int factor, String text}) e(int b) => ServerResources.editableAmount(b);
    expect(e(2000000000), (factor: 1073741824, text: '1.86'));
    expect(e(1610612736), (factor: 1073741824, text: '1.5'));
    expect(e(1099511627776), (factor: 1099511627776, text: '1'));
    expect(e(512), (factor: 1, text: '512'));
    expect(e(1048576 * 1023 + 1048000).factor, 1073741824);
  });

  testWidgets(
    'detail expands complete hardware and edits the correct section',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: ServerDetail(controller: ledger, id: 'hardware-detail'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('硬件规格'), findsOneWidget);
      expect(find.byType(HardwareInformationCard), findsOneWidget);
      expect(
        find.byKey(const ValueKey('server-hardware-expand')),
        findsNothing,
      );
      final edit = find.widgetWithText(AppLinkButton, '编辑');
      await tester.scrollUntilVisible(
        edit,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(find.byType(ServerForm), findsOneWidget);
      for (final key in [
        'resource-vcpu',
        'resource-ramBytes',
        'resource-diskBytes',
      ]) {
        final field = find.byKey(ValueKey(key));
        expect(field.hitTestable(), findsOneWidget, reason: key);
        expect(tester.getRect(field).top, greaterThan(0));
        expect(tester.getRect(field).bottom, lessThan(844));
      }
      final hostname = find.byKey(const ValueKey('resource-hostname'));
      await Scrollable.ensureVisible(tester.element(hostname), alignment: .5);
      await tester.pumpAndSettle();
      expect(hostname.hitTestable(), findsOneWidget);
      expect(tester.getRect(hostname).top, greaterThan(0));
      expect(tester.getRect(hostname).bottom, lessThan(844));
      expect(
        find.descendant(
          of: find.byType(ServerForm),
          matching: find.text('硬件信息'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.byType(ServerForm), findsNothing);
      expect((await store.servers()).single.resources, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  for (final memory in [true, false]) {
    testWidgets(
      'partial ${memory ? 'memory' : 'disk'} summary keeps its label and legacy details',
      (tester) async {
        const capacity = 2 * 1024 * 1024 * 1024;
        final resources = ServerResources(
          ramBytes: memory ? capacity : null,
          diskBytes: memory ? null : capacity,
        );
        final date = DateTime.utc(2026, 10, 6);
        await store.saveServer(
          ServerRecord(
            id: 'partial',
            name: 'Partial',
            vendor: '',
            createdAt: date,
            updatedAt: date,
            host: 'legacy.example',
            spec: 'Custom hardware note',
            resources: resources,
          ),
          isNew: true,
        );
        await ledger.refresh();
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(),
            home: ServerDetail(controller: ledger, id: 'partial'),
          ),
        );
        await tester.pumpAndSettle();
        final expand = find.byKey(const ValueKey('server-hardware-expand'));
        expect(find.text('legacy.example'), findsOneWidget);
        await tester.ensureVisible(expand);
        await tester.pumpAndSettle();
        for (final label in ['内存容量', '磁盘容量']) {
          final tile = find
              .ancestor(of: find.text(label), matching: find.byType(Column))
              .first;
          expect(
            find.descendant(of: tile, matching: find.text('2 GiB')),
            (label == '内存容量') == memory ? findsOneWidget : findsNothing,
          );
        }
        expect(find.text('2 GiB'), findsOneWidget);
        expect(find.text('Custom hardware note'), findsNothing);
        await tester.tap(expand);
        await tester.pumpAndSettle();
        expect(find.text('2 GiB'), findsOneWidget);
        final note = find.text('Custom hardware note');
        await tester.ensureVisible(note);
        await tester.pumpAndSettle();
        expect(note.hitTestable(), findsOneWidget);
        expect(ledger.byId('partial')!.spec, 'Custom hardware note');
        expect(ledger.byId('partial')!.host, 'legacy.example');
      },
    );
  }

  testWidgets(
    'hardware card shows exact quota, independent period and unknowns',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final evidence = Platform.environment['VPS_UI_EVIDENCE_DIR'];
      if (evidence != null) {
        await tester.runAsync(() async {
          final font = FontLoader('QA Noto');
          font.addFont(
            File('/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc')
                .readAsBytes()
                .then((bytes) => ByteData.sublistView(bytes)),
          );
          await font.load();
        });
      }
      final theme = appTheme();
      await tester.pumpWidget(
        MaterialApp(
          theme: evidence == null
              ? theme
              : theme.copyWith(
                  textTheme: theme.textTheme.apply(fontFamily: 'QA Noto'),
                  appBarTheme: theme.appBarTheme.copyWith(
                    titleTextStyle: const TextStyle(
                      fontFamily: 'QA Noto',
                      fontSize: 20,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                ),
          home: RepaintBoundary(
            key: const ValueKey('hardware-evidence'),
            child: Scaffold(
              appBar: AppBar(title: const Text('硬件信息 · 合成验收')),
              body: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  HardwareInformationCard(
                    ServerResources(
                      ip: '192.0.2.45',
                      hostname: 'synthetic.example',
                      diskBytes: 21474836480,
                      trafficBytes: 1099511627776,
                      trafficPeriodMonths: 3,
                      ramBytes: 1073741824,
                      vcpu: 2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 TiB/季'), findsOneWidget);
      expect(find.textContaining('API 观测'), findsNothing);
      if (evidence != null) {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('hardware-evidence')),
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory(evidence).create(recursive: true);
          await File('$evidence/hardware-quarter.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: HardwareInformationCard(null))),
      );
      // IPv6 is only added when present; the other six unknowns stay explicit.
      expect(find.byKey(const ValueKey('hardware-ipv6')), findsNothing);
      expect(find.text('未填写'), findsNWidgets(6));
      expect(find.textContaining('周期未设置'), findsNothing);
    },
  );

  testWidgets(
    'IPv4 and IPv6 tiles: IPv6 is full width and wraps, never clips',
    (tester) async {
      // The longest possible canonical IPv6 (39 characters).
      const canonical = 'fedc:ba98:7654:3210:fedc:ba98:7654:3210';
      for (final (width, scale) in [(390.0, 1.0), (320.0, 2.0), (844.0, 1.0)]) {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: ListView(
                children: [
                  HardwareInformationCard(
                    ServerResources(
                      ip: '192.0.2.45',
                      ipv6: canonical,
                      hostname: 'synthetic.example',
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('IPv4'), findsOneWidget);
        expect(find.text('IPv6'), findsOneWidget);
        expect(find.text('192.0.2.45'), findsOneWidget);
        expect(find.text(canonical), findsOneWidget);
        final v4 = tester.getRect(find.text('192.0.2.45'));
        final v6 = tester.getRect(find.byKey(const ValueKey('hardware-ipv6')));
        expect(
          v6.top,
          greaterThan(v4.bottom),
          reason: 'IPv6 sits below the grid',
        );
        expect(v6.width, greaterThan(width - 40), reason: 'full width $width');
        expect(tester.takeException(), isNull, reason: '$width x$scale');
      }
      expect(canonical.length, 39);
    },
  );

  testWidgets(
    'long IPv6 wraps completely at 320 pt with real font and 2x text',
    (tester) async {
      const addresses = [
        '2001:db8:1234:5678:90ab:cdef:1234:5678',
        'fedc:ba98:7654:3210:fedc:ba98:7654:3210',
      ];
      expect(addresses.last.length, 39);
      final fontPath =
          Platform.environment['VPS_I18N_FONT'] ??
          (File('/Library/Fonts/Arial Unicode.ttf').existsSync()
              ? '/Library/Fonts/Arial Unicode.ttf'
              : 'assets/fonts/DejaVuSansMono.ttf');
      await tester.runAsync(() async {
        // The address has an explicit Menlo family; load real glyphs for that
        // family rather than accidentally measuring the default Ahem test font.
        final loader = FontLoader('Menlo')
          ..addFont(File(fontPath).readAsBytes().then(ByteData.sublistView));
        await loader.load();
      });
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final scale in [2.0, 3.0]) {
        for (final address in addresses) {
          await tester.pumpWidget(
            MaterialApp(
              theme: appTheme(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: HardwareInformationCard(
                    ServerResources(ipv6: address),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final tile = find.byKey(const ValueKey('hardware-ipv6'));
          final value = find.descendant(of: tile, matching: find.text(address));
          expect(value, findsOneWidget);
          await tester.ensureVisible(value);
          await tester.pumpAndSettle();
          final paragraph = tester.renderObject<RenderParagraph>(value);
          expect(
            paragraph.didExceedMaxLines,
            isFalse,
            reason: '$address must not be truncated at ${scale}x',
          );
          expect(
            paragraph.size.height,
            greaterThan(14 * scale * 1.25),
            reason: 'address wraps',
          );
          expect(
            tester.getRect(value).bottom,
            lessThanOrEqualTo(tester.getRect(tile).bottom),
          );
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  for (final locale in ['en', 'zh']) {
    for (final width in [390.0, 440.0]) {
      testWidgets('$locale traffic value is one unbroken line at '
          '${width.toInt()} pt', (tester) async {
        // Real glyph metrics (Ahem would make every character 16 px wide).
        final font =
            Platform.environment['VPS_I18N_FONT'] ??
            (File('/Library/Fonts/Arial Unicode.ttf').existsSync()
                ? '/Library/Fonts/Arial Unicode.ttf'
                : 'assets/fonts/DejaVuSansMono.ttf');
        await tester.runAsync(() async {
          final loader = FontLoader('Tile Font')
            ..addFont(File(font).readAsBytes().then(ByteData.sublistView));
          await loader.load();
        });
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final theme = appTheme();
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(locale),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: theme.copyWith(
              textTheme: theme.textTheme.apply(fontFamily: 'Tile Font'),
            ),
            home: Scaffold(
              body: HardwareInformationCard(
                ServerResources(
                  diskBytes: 21474836480,
                  trafficBytes: 1073741824000,
                  trafficPeriodMonths: 1,
                  ramBytes: 1073741824,
                  vcpu: 2,
                  hostname: 'a-rather-long-hostname.example.com',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final en = locale == 'en';
        for (final label
            in en
                ? ['vCPUs', 'Memory', 'Disk', 'Traffic']
                : ['vCPU 核数', '内存容量', '磁盘容量', '流量额度']) {
          expect(find.text(label), findsOneWidget);
        }
        final value = find.text(en ? '1000 GiB/mo' : '1000 GiB/月');
        expect(value, findsOneWidget);
        final render = tester.renderObject<RenderParagraph>(value);
        // One line (a 16 pt line is ~20 px tall), shrunk but not ellipsized.
        expect(render.size.height, lessThan(26), reason: 'wrapped');
        expect(render.didExceedMaxLines, isFalse, reason: 'ellipsized');
        // A long hostname scales down first, then ellipsizes - never wraps.
        final host = tester.renderObject<RenderParagraph>(
          find.text('a-rather-long-hostname.example.com'),
        );
        expect(host.size.height, lessThan(26), reason: 'hostname wrapped');
        expect(tester.takeException(), isNull);
      });
    }
  }
}
