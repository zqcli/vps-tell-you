import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vps_tell_you/core/ui/app_controls.dart';
import 'package:vps_tell_you/core/ui/app_date_sheet.dart';
import 'package:vps_tell_you/core/value_types.dart';

void main() {
  final done = find.byKey(const ValueKey('date-sheet-done'));
  final unknown = find.byKey(const ValueKey('date-sheet-unknown'));
  late List<String?> results;

  Future<void> open(WidgetTester tester, {bool allowUnknown = true}) async {
    results = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                results.add(
                  await showAppDateSheet(
                    context,
                    title: 'Date',
                    initial: const LedgerDate(2024, 1, 31),
                    allowUnknown: allowUnknown,
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('Done waits for February to correct January 31', (tester) async {
    await open(tester, allowUnknown: false);
    // Default en_US picker order: month, day, year.
    final wheels = find.byType(CupertinoPicker);
    final month = tester
        .widget<CupertinoPicker>(wheels.first)
        .scrollController!;
    final day = tester.widget<CupertinoPicker>(wheels.at(1)).scrollController!;
    await tester.drag(wheels.first, const Offset(0, -32));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(month.selectedItem, 1);
    expect(day.selectedItem, 30);
    expect(month.position.isScrollingNotifier.value, isFalse);
    expect(day.position.isScrollingNotifier.value, isTrue);
    await tester.tap(done);
    expect(tester.widget<AppButton>(done).onPressed, isNull);
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    expect(day.selectedItem, 28);
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(results, ['2024-02-29']);
  });

  testWidgets('Done stays disabled during a drag on a valid date', (
    tester,
  ) async {
    await open(tester);
    final day = find.byType(CupertinoPicker).at(1);
    final gesture = await tester.startGesture(tester.getCenter(day));
    await gesture.moveBy(const Offset(0, 32));
    await tester.pump();
    expect(tester.widget<AppButton>(done).onPressed, isNull);
    await tester.tap(done);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(results, ['2024-01-30']);
  });

  testWidgets('required date can be confirmed immediately', (tester) async {
    await open(tester, allowUnknown: false);
    expect(unknown, findsNothing);
    expect(tester.widget<AppButton>(done).onPressed, isNotNull);
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(results, ['2024-01-31']);
  });

  testWidgets('unknown and dismissal have distinct results', (tester) async {
    await open(tester);
    await tester.tap(unknown);
    await tester.pumpAndSettle();
    expect(results, ['']);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(results, ['', null]);
  });
}
