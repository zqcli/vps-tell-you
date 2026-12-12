import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/finance/calculation_result_page.dart';
import 'package:vps_tell_you/finance/finance_math.dart';
import 'package:vps_tell_you/finance/finance_models.dart';
import 'package:vps_tell_you/finance/finance_widgets.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';

/// "Approx." is only shown when an amount was really converted: a result in
/// the display currency has no converted line, and a total made only of
/// display-currency amounts is exact.
void main() {
  const today = LedgerDate(2026, 10, 7);
  const due = LedgerDate(2027, 1, 1);

  Valuation valuation(Money money) => valueOfPeriods(
    renewal: money,
    periods: const [
      ServicePeriod(
        id: 'p',
        serverId: 's',
        start: LedgerDate(2026, 1, 1),
        end: due,
      ),
    ],
    asOf: today,
  )!;

  Future<void> mount(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget result(Money money, FxSettings fx) => CalculationResultPage(
    renewal: money,
    cycleMonths: 12,
    asOf: today,
    due: due,
    value: valuation(money),
    fx: fx,
    usesKnownPeriods: true,
  );

  const usd = Money('USD', 5000);

  testWidgets(
    'monthly hero distinguishes a foreign subtotal, missing data, empty scope and free service',
    (tester) async {
      const fx = FxSettings();
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      for (final (amounts, expected) in [
        (<FinanceAmount>[], l10n.financeNoServersInRange),
        ([const FinanceAmount.unknown('CNY')], l10n.r22CostNoMonthly),
        ([FinanceAmount.money(usd)], l10n.r22CostNoFx('CNY')),
        ([FinanceAmount.money(const Money('CNY', 0))], '¥0.00'),
      ]) {
        await mount(
          tester,
          Scaffold(
            body: FinanceTotalView(
              total: aggregateAmounts(amounts, fx),
              fx: fx,
              layout: FinanceTotalLayout.hero,
            ),
          ),
        );
        expect(find.text(expected), findsOneWidget);
        expect(find.text('—'), findsNothing);
      }
    },
  );

  testWidgets('calculator hides "Approx." when the result is already in the '
      'display currency', (tester) async {
    await mount(
      tester,
      result(
        usd,
        const FxSettings(
          displayCurrency: 'USD',
          usdToCny: '7.2',
          rateDate: today,
        ),
      ),
    );
    expect(find.textContaining('Approx.'), findsNothing);
  });

  testWidgets('calculator shows "Approx." for a converted result', (
    tester,
  ) async {
    await mount(
      tester,
      result(
        usd,
        const FxSettings(
          displayCurrency: 'CNY',
          usdToCny: '7.2',
          rateDate: today,
        ),
      ),
    );
    expect(find.textContaining('Approx.'), findsWidgets);
  });

  test(
    'convertedAmountOrNull is null only for known same-currency amounts',
    () {
      const fx = FxSettings(displayCurrency: 'USD', usdToCny: '7.2');
      expect(convertedAmountOrNull(FinanceAmount.money(usd), fx), isNull);
      expect(
        convertedAmountOrNull(
          FinanceAmount.money(const Money('CNY', 5000)),
          fx,
        ),
        isNotNull,
      );
      // Unknown amounts keep their "data unknown" line.
      expect(
        convertedAmountOrNull(const FinanceAmount.unknown('USD'), fx),
        isNotNull,
      );
    },
  );

  FinanceTotal total(String display, Map<String, int> originals) =>
      FinanceTotal(
        currency: display,
        convertedMinor: Rational.of(originals.values.fold(0, (a, b) => a + b)),
        originals: {
          for (final e in originals.entries) e.key: Rational.of(e.value),
        },
        covered: originals.length,
        total: originals.length,
        unknown: 0,
        notApplicable: 0,
        missingFx: 0,
      );

  testWidgets('totals hero: no "Approx." when every amount is in the display '
      'currency, "Approx." once one was converted', (tester) async {
    await mount(
      tester,
      Scaffold(
        body: FinanceTotalView(
          total: total('USD', {'USD': 5000}),
          fx: const FxSettings(displayCurrency: 'USD', usdToCny: '7.2'),
        ),
      ),
    );
    expect(find.textContaining('Approx.'), findsNothing);
    await mount(
      tester,
      Scaffold(
        body: FinanceTotalView(
          total: total('USD', {'USD': 5000, 'CNY': 700}),
          fx: const FxSettings(displayCurrency: 'USD', usdToCny: '7.2'),
        ),
      ),
    );
    expect(find.textContaining('Approx.'), findsOneWidget);
  });

  testWidgets('a missing foreign rate does not make a same-currency known '
      'portion approximate', (tester) async {
    const fx = FxSettings(displayCurrency: 'USD');
    final partial = aggregateAmounts([
      FinanceAmount.money(const Money('USD', 5000)),
      FinanceAmount.money(const Money('EUR', 2400)),
    ], fx);
    await mount(
      tester,
      Scaffold(
        body: FinanceTotalView(total: partial, fx: fx),
      ),
    );
    expect(partial.formatted, r'$50.00');
    expect(partial.missingFx, 1);
    expect(find.textContaining('Approx.'), findsNothing);
  });

  testWidgets('a genuinely converted portion is still approximate when '
      'another currency has no rate', (tester) async {
    const fx = FxSettings(displayCurrency: 'USD', usdToCny: '7.2');
    final partial = aggregateAmounts([
      FinanceAmount.money(const Money('USD', 5000)),
      FinanceAmount.money(const Money('CNY', 720)),
      FinanceAmount.money(const Money('EUR', 2400)),
    ], fx);
    await mount(
      tester,
      Scaffold(
        body: FinanceTotalView(total: partial, fx: fx),
      ),
    );
    expect(partial.formatted, r'$51.00');
    expect(partial.missingFx, 1);
    expect(find.text('Approx. \$51.00 USD'), findsOneWidget);
  });
}
