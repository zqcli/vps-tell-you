import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_list.dart';
import 'package:vps_tell_you/servers/server_list_state.dart';
import 'package:vps_tell_you/servers/server_record.dart';

void main() {
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;
  final now = DateTime(2026, 10, 6, 8);

  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('server-category-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite3',
      clock: () => now,
    );
    ledger = LedgerController(store, clock: () => now);
  });

  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  for (final locale in ['en', 'zh']) {
    for (final (width, scale, total, favoriteCount, boldText) in [
      (320.0, 2.0, 14, 12, false),
      (390.0, 1.3, 14, 12, false),
      (390.0, 1.0, 102, 100, false),
      (390.0, 1.0, 4, 2, false),
      (395.0, 1.0, 4, 2, true),
      (408.5, 1.0, 4, 2, true),
    ]) {
      testWidgets(
        '$locale category labels fit at $width / ${scale}x ($total/$favoriteCount, bold=$boldText)',
        (tester) async {
          for (var index = 0; index < total; index++) {
            await store.saveServer(
              ServerRecord(
                id: 'server-$index',
                name: 'Server $index',
                vendor: '',
                createdAt: now,
                updatedAt: now,
                favorite: index < favoriteCount,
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
            final bytes = File(fontPath).readAsBytes();
            for (final family in [
              'Category test font',
              'CupertinoSystemText',
            ]) {
              final loader = FontLoader(family)
                ..addFont(bytes.then(ByteData.sublistView));
              await loader.load();
            }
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
                    fontFamily: 'Category test font',
                  ),
                ),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                    boldText: boldText,
                  ),
                  child: child!,
                ),
                home: ServerList(controller: ledger),
              ),
            );
            await tester.pumpAndSettle();
            final all = find.text('${locale == 'en' ? 'All' : '全部'} $total');
            final due = find.text(locale == 'en' ? 'Due' : '到期');
            final favorites = find.text(
              '${locale == 'en' ? 'Favorites' : '常用'} $favoriteCount',
            );
            final control = find.byType(
              CupertinoSlidingSegmentedControl<ServerFilter>,
            );

            void expectWhole(Finder text) {
              expect(text, findsOneWidget);
              final paragraph = tester.renderObject<RenderParagraph>(text);
              if (boldText) {
                expect(paragraph.text.style?.fontWeight, FontWeight.w700);
              }
              expect(paragraph.didExceedMaxLines, isFalse);
              expect(
                paragraph.size.height + 0.1,
                greaterThanOrEqualTo(paragraph.textSize.height),
                reason:
                    'the segmented control must allocate full wrapped height',
              );
              final rect = tester.getRect(text);
              final bounds = tester.getRect(control);
              expect(rect.left, greaterThanOrEqualTo(0));
              expect(rect.right, lessThanOrEqualTo(width));
              expect(rect.top, greaterThanOrEqualTo(bounds.top));
              expect(rect.bottom, lessThanOrEqualTo(bounds.bottom));
            }

            void expectSelection(Finder text, bool selected) {
              final node = tester.getSemantics(text).getSemanticsData();
              expect(node.label, tester.widget<Text>(text).data);
              expect(node.flagsCollection.isButton, isTrue);
              expect(
                node.flagsCollection.isSelected,
                selected ? ui.Tristate.isTrue : ui.Tristate.isFalse,
              );
              expect(node.hasAction(ui.SemanticsAction.tap), isTrue);
            }

            if (boldText &&
                locale == 'en' &&
                fontPath == '/System/Library/Fonts/SFNS.ttf') {
              final paragraph = tester.renderObject<RenderParagraph>(favorites);
              final widths = <FontWeight, double>{};
              for (final weight in [FontWeight.w600, FontWeight.w700]) {
                final painter = TextPainter(
                  text: TextSpan(
                    text: 'Favorites $favoriteCount',
                    style: paragraph.text.style?.copyWith(fontWeight: weight),
                  ),
                  textDirection: TextDirection.ltr,
                  textScaler: TextScaler.linear(scale),
                )..layout();
                widths[weight] = painter.width;
                painter.dispose();
              }
              expect(
                widths[FontWeight.w700]!,
                greaterThan(widths[FontWeight.w600]!),
              );
            }
            expectWhole(due);
            expectWhole(all);
            expectWhole(favorites);
            if (locale == 'en' &&
                width == 390 &&
                fontPath == '/Library/Fonts/Arial Unicode.ttf') {
              final categoryRect = tester.getRect(control);
              final sortRect = tester.getRect(
                find.byKey(const ValueKey('server-sort')),
              );
              if (scale == 1 && total == 4) {
                expect(sortRect.top, lessThan(categoryRect.bottom));
              } else {
                expect(sortRect.top, greaterThanOrEqualTo(categoryRect.bottom));
              }
            }
            expectSelection(all, true);
            expectSelection(favorites, false);
            await tester.tap(favorites);
            await tester.pumpAndSettle();
            expect(ledger.listState.filter, ServerFilter.favorites);
            expectWhole(all);
            expectWhole(favorites);
            expectSelection(all, false);
            expectSelection(favorites, true);
            final allNode = tester.getSemantics(all);
            allNode.owner!.performAction(allNode.id, ui.SemanticsAction.tap);
            await tester.pumpAndSettle();
            expect(ledger.listState.filter, ServerFilter.all);
            expectSelection(all, true);
            expectSelection(favorites, false);

            await tester.tap(due);
            await tester.pumpAndSettle();
            expect(
              tester
                  .widget<CupertinoSlidingSegmentedControl<ServerFilter>>(
                    control,
                  )
                  .groupValue,
              ServerFilter.pending,
            );
            expectSelection(due, true);
            expectSelection(all, false);
            expectSelection(favorites, false);

            ledger.listState.updateFilters(category: ServerFilter.all);
            ledger.listState.setGroup('');
            await tester.pumpAndSettle();
            expect(
              tester
                  .widget<CupertinoSlidingSegmentedControl<ServerFilter>>(
                    control,
                  )
                  .groupValue,
              ServerFilter.all,
            );
            expectSelection(all, true);
            expectSelection(favorites, false);
            await tester.tap(favorites);
            await tester.pumpAndSettle();
            expect(ledger.listState.groupFilter, '');
            expect(ledger.listState.filter, ServerFilter.favorites);
            expect(tester.takeException(), isNull);
          } finally {
            semantics.dispose();
          }
        },
      );
    }
  }
}
