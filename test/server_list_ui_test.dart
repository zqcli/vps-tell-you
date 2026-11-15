import 'package:flutter/cupertino.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/finance_page.dart';
import 'package:vps_tell_you/home_shell.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/providers/provider_pages.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_list.dart';
import 'package:vps_tell_you/servers/server_list_state.dart';
import 'package:vps_tell_you/servers/server_record.dart';

import 'support/provider_fixture.dart';

void main() {
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;
  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('vps-server-list-');
    DateTime clock() => DateTime(2026, 10, 6, 8);
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite3',
      clock: clock,
    );
    await addTestProvider(store);
    await store.loadDemo();
    ledger = LedgerController(store, clock: clock);
    await ledger.refresh();
  });
  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  Future<void> mount(
    WidgetTester tester, {
    bool shell = false,
    String locale = 'zh',
    double width = 390,
    double height = 844,
    double scale = 1,
    String? font,
  }) async {
    tester.view.physicalSize = Size(width * 2, height * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final theme = appTheme();
    await tester.pumpWidget(
      MaterialApp(
        theme: font == null
            ? theme
            : theme.copyWith(
                textTheme: theme.textTheme.apply(fontFamily: font),
              ),
        locale: Locale(locale),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('filter-layout-capture'),
            child: child!,
          ),
        ),
        home: shell
            ? HomeShell(controller: ledger)
            : ServerList(controller: ledger),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the local ledger list has no pull-to-refresh', (tester) async {
    // The list follows the ledger live; there is no remote state to pull.
    await mount(tester);
    expect(find.byType(CupertinoSliverRefreshControl), findsNothing);
  });

  testWidgets('filter sheet applies group, due status and sort together', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('已过期').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('按名称排序').last);
    await tester.tap(find.text('按名称排序').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('显示 1 台'));
    expect(find.text('显示 1 台'), findsOneWidget);
    // Nothing is applied before the confirm button.
    expect(ledger.listState.dueFilter, DueFilter.all);
    await tester.tap(find.text('显示 1 台'));
    await tester.pumpAndSettle();
    expect(ledger.listState.dueFilter, DueFilter.overdue);
    expect(ledger.listState.sort, ServerSort.name);
    expect(ledger.visible, hasLength(1));
  });

  for (final locale in ['en', 'zh']) {
    for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0)]) {
      testWidgets('$locale filter due labels at $width / ${scale}x', (
        tester,
      ) async {
        final now = DateTime(2026, 10, 6, 8);
        const today = LedgerDate(2026, 10, 6);
        await store.saveGroup('Boundary Fleet');
        final group = (await store.groups())
            .singleWhere((g) => g.name == 'Boundary Fleet')
            .id;
        for (final days in [-1, 0, 29, 30]) {
          await store.saveServer(
            ServerRecord(
              id: 'filter-$days',
              name: 'Boundary $days',
              vendor: '',
              groupId: group,
              createdAt: now,
              updatedAt: now,
              billing: BillingKind.prepaid,
              amountMinor: 1200,
              dueDate: today.addDays(days),
            ),
            isNew: true,
          );
        }
        for (final (id, billing) in [
          ('filter-unknown', BillingKind.unknown),
          ('filter-undated', BillingKind.prepaid),
        ]) {
          await store.saveServer(
            ServerRecord(
              id: id,
              name: 'Boundary $id',
              vendor: '',
              groupId: group,
              createdAt: now,
              updatedAt: now,
              billing: billing,
              amountMinor: billing == BillingKind.prepaid ? 1200 : null,
            ),
            isNew: true,
          );
        }
        await ledger.refresh();
        ledger.listState.updateFilters(
          query: 'Boundary',
          category: ServerFilter.favorites,
          order: ServerSort.updated,
        );
        ledger.listState.setGroup(group);
        final fontPath =
            Platform.environment['VPS_I18N_FONT'] ??
            (File('/Library/Fonts/Arial Unicode.ttf').existsSync()
                ? '/Library/Fonts/Arial Unicode.ttf'
                : 'assets/fonts/DejaVuSansMono.ttf');
        await tester.runAsync(() async {
          final bytes = File(fontPath).readAsBytes();
          for (final family in [
            'Filter layout font',
            'CupertinoSystemText',
            'CupertinoSystemDisplay',
            'Roboto',
          ]) {
            final loader = FontLoader(family)
              ..addFont(bytes.then(ByteData.sublistView));
            await loader.load();
          }
          if (Platform.environment.containsKey('VPS_FILTER_CAPTURE')) {
            final icons = FontLoader('MaterialIcons')
              ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
            await icons.load();
          }
        });
        final semantics = tester.ensureSemantics();
        try {
          await mount(
            tester,
            locale: locale,
            width: width,
            height: 640,
            scale: scale,
            font: 'Filter layout font',
          );
          final l10n = AppLocalizations.of(
            tester.element(find.byType(ServerList)),
          );
          final next = find.byKey(const ValueKey('server-filter-due:next30'));
          final unknown = find.byKey(
            const ValueKey('server-filter-due:unknown'),
          );

          Future<void> openFilter() async {
            final filter = find.byKey(const ValueKey('server-filter'));
            await tester.ensureVisible(filter);
            await tester.tap(filter);
            await tester.pumpAndSettle();
          }

          Future<void> expectWhole(
            Finder chip,
            String text,
            bool selected,
          ) async {
            await tester.ensureVisible(chip);
            await tester.pumpAndSettle();
            final label = find.descendant(of: chip, matching: find.text(text));
            expect(label, findsOneWidget);
            final paragraph = tester.renderObject<RenderParagraph>(label);
            expect(paragraph.didExceedMaxLines, isFalse, reason: text);
            expect(
              paragraph.size.height + 0.1,
              greaterThanOrEqualTo(paragraph.textSize.height),
              reason: text,
            );
            final rect = tester.getRect(label);
            final bounds = tester.getRect(chip);
            expect(rect.left, greaterThanOrEqualTo(bounds.left));
            expect(rect.right, lessThanOrEqualTo(bounds.right));
            expect(rect.top, greaterThanOrEqualTo(bounds.top));
            expect(rect.bottom, lessThanOrEqualTo(bounds.bottom));
            final allBoxes = paragraph.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: text.length),
            );
            expect(allBoxes, isNotEmpty);
            for (final box in allBoxes) {
              expect(rect.left + box.left, greaterThanOrEqualTo(bounds.left));
              expect(rect.left + box.right, lessThanOrEqualTo(bounds.right));
              expect(rect.top + box.top, greaterThanOrEqualTo(bounds.top));
              expect(rect.top + box.bottom, lessThanOrEqualTo(bounds.bottom));
            }
            if (width == 390) expect(allBoxes, hasLength(1));
            if (locale == 'en') {
              for (final word in RegExp(r'[A-Za-z0-9]+').allMatches(text)) {
                expect(
                  paragraph.getBoxesForSelection(
                    TextSelection(
                      baseOffset: word.start,
                      extentOffset: word.end,
                    ),
                  ),
                  hasLength(1),
                  reason: 'The word ${word.group(0)} must not split',
                );
              }
            }
            final node = tester.getSemantics(label).getSemanticsData();
            expect(node.label, contains(text));
            expect(node.flagsCollection.isButton, isTrue);
            expect(
              node.flagsCollection.isSelected,
              selected ? ui.Tristate.isTrue : ui.Tristate.isFalse,
            );
            expect(node.hasAction(ui.SemanticsAction.tap), isTrue);
          }

          await openFilter();
          await expectWhole(next, l10n.serverDueNext30, false);
          await expectWhole(unknown, l10n.serverCostDateUnknown, false);
          await tester.ensureVisible(next);
          await tester.tap(next);
          await tester.pumpAndSettle();
          expect(ledger.listState.dueFilter, DueFilter.all);
          await expectWhole(next, l10n.serverDueNext30, true);
          await expectWhole(unknown, l10n.serverCostDateUnknown, false);
          final out = Platform.environment['VPS_FILTER_CAPTURE'];
          if (out != null && width == 320) {
            await tester.ensureVisible(next);
            await tester.pumpAndSettle();
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('filter-layout-capture')),
            );
            await tester.runAsync(() async {
              final image = await boundary.toImage(pixelRatio: 2);
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              final file = File('$out/$locale-filter-due.png');
              await file.parent.create(recursive: true);
              await file.writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
          final unknownText = find.descendant(
            of: unknown,
            matching: find.text(l10n.serverCostDateUnknown),
          );
          final unknownNode = tester.getSemantics(unknownText);
          unknownNode.owner!.performAction(
            unknownNode.id,
            ui.SemanticsAction.tap,
          );
          await tester.pumpAndSettle();
          await expectWhole(unknown, l10n.serverCostDateUnknown, true);
          await expectWhole(next, l10n.serverDueNext30, false);
          final apply = find.byKey(const ValueKey('server-filter-apply'));
          await tester.ensureVisible(apply);
          await tester.tap(apply);
          await tester.pumpAndSettle();
          expect(ledger.listState.dueFilter, DueFilter.unknown);
          expect(ledger.listState.filter, ServerFilter.all);
          expect(ledger.listState.groupFilter, group);
          expect(ledger.listState.search, 'Boundary');
          expect(ledger.listState.sort, ServerSort.updated);
          expect(ledger.visible.map((s) => s.id).toSet(), {
            'filter-unknown',
            'filter-undated',
          });

          await openFilter();
          final reset = find.byKey(const ValueKey('server-filter-reset'));
          await tester.ensureVisible(reset);
          await tester.tap(reset);
          await tester.pumpAndSettle();
          expect(ledger.listState.dueFilter, DueFilter.unknown);
          await tester.tap(find.byKey(const ValueKey('app-sheet-close')));
          await tester.pumpAndSettle();
          expect(ledger.listState.dueFilter, DueFilter.unknown);
          expect(ledger.listState.groupFilter, group);
          expect(ledger.listState.sort, ServerSort.updated);

          await openFilter();
          await tester.ensureVisible(next);
          await tester.tap(next);
          await tester.pumpAndSettle();
          await tester.ensureVisible(apply);
          await tester.tap(apply);
          await tester.pumpAndSettle();
          expect(ledger.listState.dueFilter, DueFilter.next30);
          expect(ledger.visible.map((s) => s.id).toSet(), {
            'filter-0',
            'filter-29',
          });
          expect(ledger.listState.groupFilter, group);
          expect(ledger.listState.sort, ServerSort.updated);

          await openFilter();
          await tester.ensureVisible(reset);
          await tester.tap(reset);
          await tester.pumpAndSettle();
          await tester.ensureVisible(apply);
          await tester.tap(apply);
          await tester.pumpAndSettle();
          expect(ledger.listState.dueFilter, DueFilter.all);
          expect(ledger.listState.groupFilter, isNull);
          expect(ledger.listState.sort, ServerSort.favorites);
          expect(ledger.listState.search, 'Boundary');
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      });
    }
  }

  testWidgets('metric actions use exact overdue and [0, 30) boundaries', (
    tester,
  ) async {
    final now = DateTime(2026, 10, 6, 8);
    const today = LedgerDate(2026, 10, 6);
    for (final days in [-1, 0, 29, 30]) {
      await store.saveServer(
        ServerRecord(
          id: 'boundary-$days',
          name: 'Boundary $days',
          vendor: '',
          createdAt: now,
          updatedAt: now,
          billing: BillingKind.prepaid,
          amountMinor: 1200,
          dueDate: today.addDays(days),
        ),
        isNew: true,
      );
    }
    await store.saveServer(
      ServerRecord(
        id: 'unknown-date',
        name: 'Unknown date',
        vendor: '',
        createdAt: now,
        updatedAt: now,
        billing: BillingKind.unknown,
      ),
      isNew: true,
    );
    await ledger.refresh();
    await mount(tester);
    expect(ledger.listState.sort, ServerSort.favorites);

    await tester.tap(find.text('已过期'));
    await tester.pumpAndSettle();
    expect(ledger.listState.dueFilter, DueFilter.overdue);
    expect(ledger.listState.filter, ServerFilter.all);
    expect(ledger.visible.map((s) => s.id), contains('boundary--1'));
    expect(ledger.visible.every((s) => ledger.dueIn(s)! < 0), isTrue);
    expect(find.byKey(const ValueKey('server-filter-state')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('server-clear-filters')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 天内到期'));
    await tester.pumpAndSettle();
    expect(ledger.listState.dueFilter, DueFilter.next30);
    final ids = ledger.visible.map((s) => s.id).toSet();
    expect(ids, containsAll(['boundary-0', 'boundary-29']));
    expect(ids, isNot(contains('boundary--1')));
    expect(ids, isNot(contains('boundary-30')));
    expect(ids, isNot(contains('unknown-date')));
    expect(
      ledger.visible.every(
        (s) => ledger.dueIn(s)! >= 0 && ledger.dueIn(s)! < 30,
      ),
      isTrue,
    );
  });

  for (final (locale, caption, spoken) in [
    (
      'en',
      'Due <30d',
      '3 servers due today through 29 days from today, excluding overdue and day 30.',
    ),
    ('zh', '30 天内到期', '3 台服务器在今天至 29 天后到期，不包括已过期及 30 天后到期的服务器。'),
  ]) {
    testWidgets('$locale due metric speaks its exact range and count', (
      tester,
    ) async {
      const today = LedgerDate(2026, 10, 6);
      final now = DateTime(2026, 10, 6, 8);
      for (final days in [-1, 0, 29, 30]) {
        await store.saveServer(
          ServerRecord(
            id: 'spoken-$days',
            name: 'Spoken $days',
            vendor: '',
            createdAt: now,
            updatedAt: now,
            billing: BillingKind.prepaid,
            amountMinor: 1200,
            dueDate: today.addDays(days),
          ),
          isNew: true,
        );
      }
      await ledger.refresh();
      final fontPath =
          Platform.environment['VPS_I18N_FONT'] ??
          (File('/Library/Fonts/Arial Unicode.ttf').existsSync()
              ? '/Library/Fonts/Arial Unicode.ttf'
              : 'assets/fonts/DejaVuSansMono.ttf');
      await tester.runAsync(() async {
        final loader = FontLoader('Server metric font')
          ..addFont(File(fontPath).readAsBytes().then(ByteData.sublistView));
        await loader.load();
      });
      final semantics = tester.ensureSemantics();
      try {
        await mount(
          tester,
          locale: locale,
          width: 320,
          scale: 2,
          font: 'Server metric font',
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(ServerList)),
        );
        if (locale == 'en') {
          expect(
            l10n.r21ServersDueSoonSemantics(0),
            startsWith('No servers due'),
          );
          expect(
            l10n.r21ServersDueSoonSemantics(1),
            startsWith('1 server due'),
          );
          expect(
            l10n.r21ServersDueSoonSemantics(2),
            startsWith('2 servers due'),
          );
        } else {
          expect(l10n.r21ServersDueSoonSemantics(0), startsWith('0 台服务器'));
          expect(l10n.r21ServersDueSoonSemantics(1), startsWith('1 台服务器'));
          expect(l10n.r21ServersDueSoonSemantics(2), startsWith('2 台服务器'));
        }
        final label = find.text(caption);
        expect(label, findsOneWidget);
        if (locale == 'en') {
          expect(
            tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
            isFalse,
          );
        }
        final accessible = find.bySemanticsLabel(spoken);
        expect(accessible, findsOneWidget);
        final node = tester.getSemantics(accessible);
        expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
        expect(
          node.getSemanticsData().hasAction(ui.SemanticsAction.tap),
          isTrue,
        );
        node.owner!.performAction(node.id, ui.SemanticsAction.tap);
        await tester.pumpAndSettle();
        expect(ledger.listState.dueFilter, DueFilter.next30);
        final ids = ledger.visible.map((s) => s.id).toSet();
        expect(ids, containsAll(['spoken-0', 'spoken-29']));
        expect(ids, isNot(contains('spoken--1')));
        expect(ids, isNot(contains('spoken-30')));
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets(
    'monthly metric switches the real Costs tab and keeps its state',
    (tester) async {
      await mount(tester, shell: true);
      await tester.tap(find.byKey(const ValueKey('tab-1')));
      await tester.pumpAndSettle();
      final costsState = tester.state(find.byType(FinancePage));
      await tester.tap(find.byKey(const ValueKey('tab-0')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('月费用参考'));
      await tester.pumpAndSettle();
      expect(tester.widget<AppTabBar>(find.byType(AppTabBar)).selected, 1);
      expect(tester.state(find.byType(FinancePage)), same(costsState));
      expect(find.byType(HomeShell), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tab-0')));
      await tester.pumpAndSettle();
      expect(find.byType(ServerList), findsOneWidget);
    },
  );

  testWidgets(
    'category, pending shortcut, draft reset and clear stay distinct',
    (tester) async {
      await store.saveGroup('Synthetic Group');
      final group = (await store.groups())
          .firstWhere((g) => g.name == 'Synthetic Group')
          .id;
      await ledger.refresh();
      ledger.listState.updateFilters(
        query: 'no-match',
        category: ServerFilter.favorites,
        due: DueFilter.next30,
        order: ServerSort.updated,
      );
      ledger.listState.setGroup(group);
      await mount(tester);

      // Selecting a category clears the group, not search, due or sorting.
      await tester.tap(find.text('全部 ${ledger.active.length}'));
      await tester.pumpAndSettle();
      expect(ledger.listState.groupFilter, isNull);
      expect(ledger.listState.search, 'no-match');
      expect(ledger.listState.dueFilter, DueFilter.next30);
      expect(ledger.listState.sort, ServerSort.updated);

      ledger.listState.setGroup(group);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('server-filter')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('server-filter-group-ungrouped')),
      );
      await tester.tap(find.byKey(const ValueKey('server-filter-due:overdue')));
      await tester.ensureVisible(
        find.byKey(const ValueKey('server-pending-shortcut')),
      );
      await tester.tap(find.byKey(const ValueKey('server-pending-shortcut')));
      await tester.pumpAndSettle();
      expect(ledger.listState.filter, ServerFilter.pending);
      expect(ledger.listState.groupFilter, isNull);
      expect(ledger.listState.search, 'no-match');
      expect(ledger.listState.dueFilter, DueFilter.next30);
      expect(ledger.listState.sort, ServerSort.updated);
      expect(find.textContaining('到期待核对'), findsOneWidget);
      expect(
        tester
            .widget<CupertinoSlidingSegmentedControl<ServerFilter>>(
              find.byType(CupertinoSlidingSegmentedControl<ServerFilter>),
            )
            .groupValue,
        isNull,
      );

      // Reset edits the draft only; cancelling changes nothing.
      await tester.tap(find.byKey(const ValueKey('server-filter')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('server-filter-reset')),
      );
      await tester.tap(find.byKey(const ValueKey('server-filter-reset')));
      await tester.pumpAndSettle();
      expect(ledger.listState.filter, ServerFilter.pending);
      expect(ledger.listState.dueFilter, DueFilter.next30);
      expect(ledger.listState.sort, ServerSort.updated);
      await tester.tap(find.byKey(const ValueKey('app-sheet-close')));
      await tester.pumpAndSettle();
      expect(ledger.listState.filter, ServerFilter.pending);
      expect(ledger.listState.search, 'no-match');

      // Applying reset retains search, resets sort and changes category to all.
      await tester.tap(find.byKey(const ValueKey('server-filter')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('server-filter-reset')),
      );
      await tester.tap(find.byKey(const ValueKey('server-filter-reset')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('server-filter-apply')));
      await tester.pumpAndSettle();
      expect(ledger.listState.search, 'no-match');
      expect(ledger.listState.filter, ServerFilter.all);
      expect(ledger.listState.groupFilter, isNull);
      expect(ledger.listState.dueFilter, DueFilter.all);
      expect(ledger.listState.sort, ServerSort.favorites);

      // Clear removes the search and filters but leaves the chosen sort intact.
      ledger.listState.updateFilters(
        category: ServerFilter.favorites,
        due: DueFilter.overdue,
        order: ServerSort.name,
      );
      ledger.listState.setGroup(group);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('server-filter-state')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('server-clear-filters')));
      await tester.pumpAndSettle();
      expect(ledger.listState.search, isEmpty);
      expect(ledger.listState.filter, ServerFilter.all);
      expect(ledger.listState.groupFilter, isNull);
      expect(ledger.listState.dueFilter, DueFilter.all);
      expect(ledger.listState.sort, ServerSort.name);
    },
  );

  testWidgets('no-results clear also removes search but preserves sort', (
    tester,
  ) async {
    ledger.listState.updateFilters(
      query: 'nothing matches',
      category: ServerFilter.favorites,
      due: DueFilter.overdue,
      order: ServerSort.updated,
    );
    ledger.listState.setGroup(ledger.groups.first.id);
    await mount(tester);
    final clear = find.byKey(const ValueKey('server-empty-clear-filters'));
    await tester.ensureVisible(clear);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(ledger.listState.search, isEmpty);
    expect(ledger.listState.filter, ServerFilter.all);
    expect(ledger.listState.groupFilter, isNull);
    expect(ledger.listState.dueFilter, DueFilter.all);
    expect(ledger.listState.sort, ServerSort.updated);
    expect(ledger.visible, hasLength(ledger.active.length));
  });

  testWidgets('filter preview and apply use all categories with the search', (
    tester,
  ) async {
    final group = ledger.groups.firstWhere((g) => g.name == '演示').id;
    ledger.listState.updateFilters(
      query: 'JP-01',
      category: ServerFilter.favorites,
      order: ServerSort.updated,
    );
    await mount(tester);
    expect(ledger.visible, isEmpty); // JP-01 is not a favourite.
    await tester.tap(find.byKey(const ValueKey('server-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('server-filter-group:$group')));
    await tester.pumpAndSettle();
    final apply = find.byKey(const ValueKey('server-filter-apply'));
    expect(tester.widget<AppButton>(apply).label, '显示 1 台');
    expect(ledger.listState.groupFilter, isNull); // Draft only.
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(ledger.listState.filter, ServerFilter.all);
    expect(ledger.listState.groupFilter, group);
    expect(ledger.listState.search, 'JP-01');
    expect(ledger.listState.sort, ServerSort.updated);
    expect(ledger.visible.single.name, 'JP-01');

    await tester.tap(find.byKey(const ValueKey('server-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('按名称排序').last);
    await tester.pumpAndSettle();
    expect(ledger.listState.groupFilter, group);
    expect(ledger.listState.search, 'JP-01');
    expect(ledger.listState.sort, ServerSort.name);

    await tester.tap(find.text('常用 2'));
    await tester.pumpAndSettle();
    expect(ledger.listState.filter, ServerFilter.favorites);
    expect(ledger.listState.groupFilter, isNull);
    expect(ledger.listState.search, 'JP-01');
    expect(ledger.listState.sort, ServerSort.name);
    expect(ledger.visible, isEmpty);
  });

  testWidgets('providers remain reachable from the more menu', (tester) async {
    await mount(tester);
    await tester.tap(find.byKey(const ValueKey('server-list-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('manage-providers')));
    await tester.pumpAndSettle();
    expect(find.byType(ProvidersPage), findsOneWidget);
  });

  testWidgets('swipe reveals favourite action and toggles the record', (
    tester,
  ) async {
    await mount(tester);
    final server = ledger.visible.first;
    final row = find.byKey(ValueKey('server-${server.id}'));
    await tester.dragFrom(tester.getCenter(row), const Offset(-200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text(server.favorite ? '取消常用' : '常用').last);
    await tester.pumpAndSettle();
    expect(ledger.byId(server.id)!.favorite, !server.favorite);
  });

  testWidgets('long press menu archives after confirmation and can undo', (
    tester,
  ) async {
    await mount(tester);
    final server = ledger.visible.first;
    await tester.longPress(find.byKey(ValueKey('server-${server.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('归档'));
    await tester.pumpAndSettle();
    expect(ledger.byId(server.id)!.archived, isFalse);
    await tester.tap(find.text('归档本地记录'));
    await tester.pumpAndSettle();
    expect(ledger.byId(server.id)!.archived, isTrue);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(ledger.byId(server.id)!.archived, isFalse);
  });

  testWidgets('the archive toast disappears by itself after 5 seconds', (
    tester,
  ) async {
    await mount(tester);
    final server = ledger.visible.first;
    Future<void> archive() async {
      await tester.longPress(find.byKey(ValueKey('server-${server.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('归档'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('归档本地记录'));
      await tester.pumpAndSettle();
    }

    await archive();
    expect(find.text('撤销'), findsOneWidget);
    // Still there (and undoable) just before the 5 s duration, gone after it.
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('撤销'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('撤销'), findsNothing);
    expect(ledger.byId(server.id)!.archived, isTrue);
  });

  group('search field', () {
    Finder cancel() => find.byKey(const ValueKey('search-cancel'));
    EditableText editable(WidgetTester t) =>
        t.widget<EditableText>(find.byType(EditableText).first);

    Future<void> focusAndType(WidgetTester tester, String text) async {
      await tester.tap(find.byType(CupertinoSearchTextField));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).first, text);
      await tester.pumpAndSettle();
    }

    testWidgets('Cancel appears on focus; it clears, restores the list and '
        'puts the keyboard away', (tester) async {
      await mount(tester);
      final all = ledger.visible.length;
      expect(cancel(), findsNothing);
      await focusAndType(tester, 'zzz-nothing');
      expect(cancel(), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      expect(ledger.visible, isEmpty);
      expect(editable(tester).focusNode.hasFocus, isTrue);

      await tester.tap(cancel());
      await tester.pumpAndSettle();
      expect(editable(tester).focusNode.hasFocus, isFalse);
      expect(editable(tester).controller.text, isEmpty);
      expect(ledger.visible, hasLength(all));
      expect(cancel(), findsNothing);
    });

    testWidgets('the Search key puts the keyboard away and keeps the query', (
      tester,
    ) async {
      await mount(tester);
      await focusAndType(tester, 'zzz-nothing');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(editable(tester).focusNode.hasFocus, isFalse);
      expect(editable(tester).controller.text, 'zzz-nothing');
      expect(ledger.visible, isEmpty);
      // The query is still there, so Cancel stays available.
      expect(cancel(), findsOneWidget);
    });

    testWidgets('dragging the page puts the keyboard away', (tester) async {
      await mount(tester);
      await focusAndType(tester, 'a');
      expect(editable(tester).focusNode.hasFocus, isTrue);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(editable(tester).focusNode.hasFocus, isFalse);
    });

    testWidgets('tapping empty page space puts the keyboard away', (
      tester,
    ) async {
      await mount(tester);
      await focusAndType(tester, 'zzz-nothing');
      // The empty-result block has no tappable child above its blank part.
      await tester.tapAt(const Offset(10, 820));
      await tester.pumpAndSettle();
      expect(editable(tester).focusNode.hasFocus, isFalse);
    });
  });
}
