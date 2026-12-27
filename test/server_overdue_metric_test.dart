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
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_list.dart';
import 'package:vps_tell_you/servers/server_list_state.dart';
import 'package:vps_tell_you/servers/server_record.dart';

void main() {
  final now = DateTime(2026, 10, 6, 8);
  const today = LedgerDate(2026, 10, 6);
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;

  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('overdue-metric-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite3',
      clock: () => now,
    );
    for (final days in [-1, 0, 29, 30]) {
      await store.saveServer(
        ServerRecord(
          id: 'due-$days',
          name: 'Due $days',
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
      ),
      isNew: true,
    );
    ledger = LedgerController(store, clock: () => now);
    await ledger.refresh();
  });

  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  for (final locale in ['en', 'zh']) {
    for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0)]) {
      testWidgets('$locale overdue metric at $width / ${scale}x', (
        tester,
      ) async {
        final fontPath =
            Platform.environment['VPS_I18N_FONT'] ??
            (File('/Library/Fonts/Arial Unicode.ttf').existsSync()
                ? '/Library/Fonts/Arial Unicode.ttf'
                : 'assets/fonts/DejaVuSansMono.ttf');
        await tester.runAsync(() async {
          final loader = FontLoader('Overdue metric font')
            ..addFont(File(fontPath).readAsBytes().then(ByteData.sublistView));
          await loader.load();
        });
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final theme = appTheme();
        final semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(locale),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: theme.copyWith(
                textTheme: theme.textTheme.apply(
                  fontFamily: 'Overdue metric font',
                ),
              ),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: ServerList(controller: ledger),
            ),
          );
          await tester.pumpAndSettle();
          final stripFinder = find.byType(AppKpiStrip).first;
          final strip = tester.widget<AppKpiStrip>(stripFinder);
          expect(
            find.descendant(of: stripFinder, matching: find.byType(InkWell)),
            findsNWidgets(3),
          );
          expect(strip.items, hasLength(3));
          expect(strip.items.first.label, locale == 'en' ? 'Past due' : '已过期');
          final caption = find.descendant(
            of: stripFinder,
            matching: find.text(strip.items.first.label),
          );
          expect(caption, findsOneWidget);
          final paragraph = tester.renderObject<RenderParagraph>(caption);
          expect(paragraph.didExceedMaxLines, isFalse);
          expect(
            paragraph.size.height + 0.1,
            greaterThanOrEqualTo(paragraph.textSize.height),
          );
          if (locale == 'en') {
            for (final word in RegExp(
              r'\S+',
            ).allMatches(strip.items.first.label)) {
              final boxes = paragraph.getBoxesForSelection(
                TextSelection(baseOffset: word.start, extentOffset: word.end),
              );
              expect(
                boxes,
                hasLength(1),
                reason: 'A caption word must not break across lines',
              );
            }
          }

          final overdue = ledger.active.where((server) {
            final days = ledger.dueIn(server);
            return days != null && days < 0;
          }).length;
          expect(overdue, greaterThanOrEqualTo(1));
          expect(strip.items.first.value, '$overdue');
          final l10n = AppLocalizations.of(
            tester.element(find.byType(ServerList)),
          );
          if (locale == 'en') {
            expect(
              l10n.r21ServersOverdueSemantics(0),
              'No overdue servers, excluding servers due today.',
            );
            expect(
              l10n.r21ServersOverdueSemantics(1),
              '1 overdue server, excluding servers due today.',
            );
            expect(
              l10n.r21ServersOverdueSemantics(2),
              '2 overdue servers, excluding servers due today.',
            );
          } else {
            expect(l10n.r21ServersOverdueSemantics(0), '0 台服务器已过期，不包括今天到期。');
            expect(l10n.r21ServersOverdueSemantics(2), '2 台服务器已过期，不包括今天到期。');
          }
          final spoken = locale == 'en'
              ? overdue == 1
                    ? '1 overdue server, excluding servers due today.'
                    : '$overdue overdue servers, excluding servers due today.'
              : '$overdue 台服务器已过期，不包括今天到期。';
          final metric = find.bySemanticsLabel(spoken);
          expect(metric, findsOneWidget);
          final node = tester.getSemantics(metric);
          expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
          expect(
            node.getSemanticsData().hasAction(ui.SemanticsAction.tap),
            isTrue,
          );
          final widths = [
            for (final item in strip.items)
              tester
                  .getRect(
                    find.bySemanticsLabel(
                      item.semanticLabel ?? '${item.label} ${item.value}',
                    ),
                  )
                  .width,
          ];
          expect(widths[0], closeTo(widths[1], 0.1));
          expect(widths[1], closeTo(widths[2], 0.1));

          void expectOverdueFilter() {
            expect(ledger.listState.dueFilter, DueFilter.overdue);
            final ids = ledger.visible.map((server) => server.id).toSet();
            expect(ids, contains('due--1'));
            expect(ids, isNot(contains('due-0')));
            expect(ids, isNot(contains('due-29')));
            expect(ids, isNot(contains('due-30')));
            expect(ids, isNot(contains('unknown-date')));
            expect(
              ledger.visible.every((server) => ledger.dueIn(server)! < 0),
              isTrue,
            );
          }

          node.owner!.performAction(node.id, ui.SemanticsAction.tap);
          await tester.pumpAndSettle();
          expectOverdueFilter();
          ledger.listState.updateFilters(due: DueFilter.all);
          await tester.pumpAndSettle();
          await tester.tap(caption);
          await tester.pumpAndSettle();
          expectOverdueFilter();
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      });
    }
  }
}
