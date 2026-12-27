import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vps_tell_you/core/ui/ui.dart';

import 'ui_components_test.dart' show pumpApp;

class _StatefulRow extends StatefulWidget {
  const _StatefulRow(this.id);
  final int id;
  @override
  State<_StatefulRow> createState() => _StatefulRowState();
}

class _StatefulRowState extends State<_StatefulRow> {
  int taps = 0;
  @override
  Widget build(BuildContext context) =>
      AppRow(title: '${widget.id}: $taps', onTap: () => setState(() => taps++));
}

void main() {
  testWidgets(
    'lazy sections share eager row heights and use list-specific gutters',
    (tester) async {
      for (final scale in [1.0, 2.0]) {
        for (final header in [null, 'Section']) {
          const rows = [
            AppRow(key: ValueKey('first'), title: 'First', icon: Icons.dns),
            AppRow(
              key: ValueKey('second'),
              title: 'Second',
              subtitle: 'Details',
            ),
          ];
          await pumpApp(
            tester,
            Scaffold(
              body: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: AppSection(
                      header: header,
                      footer: 'Footer',
                      children: rows,
                    ),
                  ),
                ],
              ),
            ),
            scale: scale,
          );
          final first = tester.getRect(find.byKey(const ValueKey('first')));
          final second = tester.getRect(find.byKey(const ValueKey('second')));
          final footer = tester.getRect(find.text('Footer'));
          final title = header == null
              ? null
              : tester.getTopLeft(find.text(header));
          await pumpApp(
            tester,
            Scaffold(
              body: CustomScrollView(
                slivers: [
                  AppLazySections(
                    sections: [
                      AppListSection(
                        header: header,
                        footer: 'Footer',
                        topSpacing: header == null ? 14 : 18,
                        count: rows.length,
                        itemBuilder: (_, i) => rows[i],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            scale: scale,
          );
          // Both cards paint the border over the row. Lazy section headers
          // and footers align with list text rather than the card edge.
          final lazyFirst = tester.getRect(find.byKey(const ValueKey('first')));
          final lazySecond = tester.getRect(
            find.byKey(const ValueKey('second')),
          );
          final lazyFooter = tester.getRect(find.text('Footer'));
          expect(lazyFirst.height, first.height);
          expect(lazyFirst.left, first.left);
          expect(lazyFirst.right, first.right);
          expect(lazySecond.height, second.height);
          expect(lazySecond.left, lazyFirst.left);
          expect(lazySecond.right, lazyFirst.right);
          expect(lazySecond.top - lazyFirst.bottom, second.top - first.bottom);
          expect(lazyFooter.left, 32);
          expect(lazyFooter.height, footer.height);
          expect(lazyFooter.top - lazySecond.bottom, 7);
          if (header != null) {
            final lazyTitle = tester.getRect(find.text(header));
            expect(lazyTitle.top, title!.dy);
            expect(lazyTitle.left, 32);
            expect(lazyFirst.top - lazyTitle.bottom, 7);
          } else {
            expect(lazyFirst.top, first.top);
          }
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets('stable keys retain row state when a list is reordered', (
    tester,
  ) async {
    final order = ValueNotifier([1, 2, 3]);
    addTearDown(order.dispose);
    await pumpApp(
      tester,
      Scaffold(
        body: ValueListenableBuilder<List<int>>(
          valueListenable: order,
          builder: (_, ids, _) => CustomScrollView(
            slivers: [
              AppLazySections(
                sections: [
                  AppListSection(
                    count: ids.length,
                    itemKey: (i) => ValueKey(ids[i]),
                    itemBuilder: (_, i) => _StatefulRow(ids[i]),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('2: 0'));
    await tester.pump();
    order.value = [3, 1, 2];
    await tester.pumpAndSettle();
    expect(find.text('2: 1'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('3: 0')).dy,
      lessThan(tester.getTopLeft(find.text('2: 1')).dy),
    );
    expect(tester.takeException(), isNull);
  });
}
