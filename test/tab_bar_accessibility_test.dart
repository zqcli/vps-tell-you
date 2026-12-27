import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';

void main() {
  testWidgets('English tabs stay whole at 320px and 2x in both glass styles', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final loader = FontLoader('Tab Test Font');
      loader.addFont(
        File('assets/fonts/DejaVuSansMono.ttf')
            .readAsBytes()
            .then(ByteData.sublistView),
      );
      await loader.load();
    });

    const labels = ['Servers', 'Costs', 'Tools', 'Settings'];
    final items = [
      AppTabItem(icon: Icons.dns, selectedIcon: Icons.dns, label: labels[0]),
      AppTabItem(
        icon: Icons.bar_chart,
        selectedIcon: Icons.bar_chart,
        label: labels[1],
      ),
      AppTabItem(
        icon: Icons.build,
        selectedIcon: Icons.build,
        label: labels[2],
      ),
      AppTabItem(
        icon: Icons.settings,
        selectedIcon: Icons.settings,
        label: labels[3],
      ),
    ];
    final theme = appTheme();
    for (final glass in AppGlassStyle.values) {
      for (final selected in [0, 3]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme.copyWith(
              textTheme: theme.textTheme.apply(fontFamily: 'Tab Test Font'),
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: AppGlassScope(style: glass, child: child!),
            ),
            home: Scaffold(
              bottomNavigationBar: AppTabBar(
                items: items,
                selected: selected,
                onSelect: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (var i = 0; i < labels.length; i++) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.byKey(ValueKey('tab-$i')),
              matching: find.text(labels[i]),
            ),
          );
          expect(
            paragraph.didExceedMaxLines,
            isFalse,
            reason: '${labels[i]}, $glass, selected $selected',
          );
          expect(paragraph.textScaler.scale(12), 24);
          expect(
            tester.getSize(find.byKey(ValueKey('tab-$i'))).height,
            greaterThanOrEqualTo(44),
          );
        }
        expect(tester.takeException(), isNull);
      }
    }
  });
}
