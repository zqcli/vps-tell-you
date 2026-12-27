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
import 'package:vps_tell_you/finance/finance_snapshot.dart';
import 'package:vps_tell_you/home_shell.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_record.dart';

enum _MonthlyCase {
  unknown,
  missingFx,
  expired,
  complete,
  zero,
  partialZero,
  allUnknown,
}

void main() {
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;
  final now = DateTime(2026, 10, 6, 8);

  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('monthly-home-');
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

  ServerRecord record(
    String id, {
    BillingKind billing = BillingKind.metered,
    String currency = 'CNY',
    int? amountMinor = 10000,
    LedgerDate? dueDate,
  }) => ServerRecord(
    id: id,
    name: id,
    vendor: '',
    createdAt: now,
    updatedAt: now,
    billing: billing,
    currency: currency,
    amountMinor: amountMinor,
    dueDate: dueDate,
  );

  for (final locale in ['en', 'zh']) {
    for (final scenario in _MonthlyCase.values) {
      testWidgets('$locale home monthly metric: ${scenario.name}', (
        tester,
      ) async {
        final records = switch (scenario) {
          _MonthlyCase.unknown => [
            record('known'),
            record('unknown', billing: BillingKind.unknown, amountMinor: null),
          ],
          _MonthlyCase.missingFx => [
            record('known'),
            record('missing-rate', currency: 'USD'),
          ],
          _MonthlyCase.expired => [
            record('known'),
            record(
              'expired',
              billing: BillingKind.prepaid,
              dueDate: const LedgerDate(2026, 10, 5),
            ),
          ],
          _MonthlyCase.complete => [record('known')],
          _MonthlyCase.zero => [record('free', amountMinor: 0)],
          _MonthlyCase.partialZero => [
            record('free', amountMinor: 0),
            record('unknown', billing: BillingKind.unknown, amountMinor: null),
          ],
          _MonthlyCase.allUnknown => [
            record('unknown', billing: BillingKind.unknown, amountMinor: null),
          ],
        };
        for (final server in records) {
          await store.saveServer(server, isNew: true);
        }
        await ledger.refresh();
        final monthly = FinanceScope.of(ledger, null).monthly;
        expect(monthly.total, records.length);
        switch (scenario) {
          case _MonthlyCase.unknown:
          case _MonthlyCase.partialZero:
          case _MonthlyCase.allUnknown:
            expect(monthly.unknown, 1);
          case _MonthlyCase.missingFx:
            expect(monthly.missingFx, 1);
          case _MonthlyCase.expired:
            expect(monthly.notApplicable, 1);
          case _MonthlyCase.complete:
          case _MonthlyCase.zero:
            expect(monthly.complete, isTrue);
        }

        final fontPath =
            Platform.environment['VPS_I18N_FONT'] ??
            (File('/Library/Fonts/Arial Unicode.ttf').existsSync()
                ? '/Library/Fonts/Arial Unicode.ttf'
                : 'assets/fonts/DejaVuSansMono.ttf');
        await tester.runAsync(() async {
          final loader = FontLoader('Home monthly test font')
            ..addFont(File(fontPath).readAsBytes().then(ByteData.sublistView));
          await loader.load();
        });
        tester.view.physicalSize = const Size(320, 844);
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
                  fontFamily: 'Home monthly test font',
                ),
              ),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: HomeShell(controller: ledger),
            ),
          );
          await tester.pumpAndSettle();
          final context = tester.element(find.byType(HomeShell));
          final l10n = AppLocalizations.of(context);
          final strip = find.byType(AppKpiStrip).first;
          final hasAmount = monthly.covered > 0 && monthly.missingFx == 0;
          final partial = hasAmount && !monthly.complete;
          final expected = hasAmount ? monthly.formatted : '—';
          expect(
            find.descendant(
              of: strip,
              matching: find.text(partial ? '$expected*' : expected),
            ),
            findsOneWidget,
          );
          if (scenario == _MonthlyCase.unknown) {
            expect(monthly.formatted, '¥100.00');
            expect(partial, isTrue);
          }
          if (scenario == _MonthlyCase.zero ||
              scenario == _MonthlyCase.partialZero) {
            expect(monthly.formatted, '¥0.00');
          }
          final knownPart = locale == 'en'
              ? 'Monthly cost: known portion'
              : '月费用仅含已知部分';
          final legend = find.text('* $knownPart');
          expect(legend, partial ? findsOneWidget : findsNothing);
          if (partial) {
            expect(
              tester.renderObject<RenderParagraph>(legend).didExceedMaxLines,
              isFalse,
            );
            expect(tester.getRect(legend).right, lessThanOrEqualTo(320));
            expect(tester.getRect(legend).bottom, lessThanOrEqualTo(844));
          }
          final caption = find.descendant(
            of: strip,
            matching: find.text(l10n.r20ServersMonthlyCost),
          );
          expect(caption, findsOneWidget);
          final captionClipped = tester
              .renderObject<RenderParagraph>(caption)
              .didExceedMaxLines;
          await tester.tap(find.byKey(const ValueKey('tab-1')));
          await tester.pumpAndSettle();
          final costsState = tester.state(find.byType(FinancePage));
          if (scenario == _MonthlyCase.complete) {
            Future<void> tap(String key) async {
              final action = find.byKey(ValueKey(key));
              await tester.ensureVisible(action);
              await tester.pumpAndSettle();
              await tester.tap(action);
              await tester.pumpAndSettle();
            }

            await tap('finance-group-pill');
            await tap('finance-group-none');
            final scope = find.descendant(
              of: find.byKey(const ValueKey('finance-group-pill')),
              matching: find.textContaining(l10n.financeUngrouped),
            );
            await tap('tab-1'); // Re-tap to reveal the summary at the top.
            expect(scope, findsOneWidget, reason: 'picked the ungrouped scope');
            await tap('tab-0');
            expect(find.byType(FinancePage), findsNothing);
            await tap('tab-1');
            expect(scope, findsOneWidget, reason: 'ordinary tab retains scope');
            await tester.drag(
              find.byKey(const ValueKey('metric-monthly')),
              const Offset(0, -450),
            );
            await tester.pumpAndSettle();
          }
          await tester.tap(find.byKey(const ValueKey('tab-0')));
          await tester.pumpAndSettle();
          final spoken = partial
              ? '$knownPart $expected'
              : hasAmount
              ? '${l10n.financeMonthlyReference} $expected'
              : '${l10n.financeMonthlyReference}. ${l10n.financeUnknownZeroNote}';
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
          expect(tester.widget<AppTabBar>(find.byType(AppTabBar)).selected, 1);
          expect(tester.state(find.byType(FinancePage)), same(costsState));
          if (scenario == _MonthlyCase.complete) {
            expect(find.textContaining(l10n.financeUngrouped), findsNothing);
            expect(
              find.byKey(const ValueKey('metric-monthly')).hitTestable(),
              findsOneWidget,
            );
          }
          expect(
            captionClipped,
            isFalse,
            reason: 'The monthly KPI label must fit',
          );
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      });
    }
  }
}
