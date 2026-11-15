import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';

void main() {
  Future<void> mount(
    WidgetTester tester, {
    required int maxLines,
    required String value,
    required ValueChanged<String> onChanged,
  }) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final loader = FontLoader('Segment Test Font');
      loader.addFont(
        File('assets/fonts/DejaVuSansMono.ttf')
            .readAsBytes()
            .then(ByteData.sublistView),
      );
      await loader.load();
    });
    final theme = appTheme();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme.copyWith(
          textTheme: theme.textTheme.apply(fontFamily: 'Segment Test Font'),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: AppSegmented<String>(
              options: const {'all': 'All 10', 'favorites': 'Favorites 10'},
              value: value,
              onChanged: onChanged,
              maxLines: maxLines,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'optional two-line segments show the full count and stay tappable',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        String? selected;
        await mount(
          tester,
          maxLines: 2,
          value: 'all',
          onChanged: (v) => selected = v,
        );
        final label = find.text('Favorites 10');
        final paragraph = tester.renderObject<RenderParagraph>(label);
        expect(paragraph.didExceedMaxLines, isFalse);
        final painter = TextPainter(
          text: paragraph.text,
          textDirection: TextDirection.ltr,
          textScaler: paragraph.textScaler,
          maxLines: 2,
        )..layout(maxWidth: paragraph.size.width);
        try {
          expect(painter.computeLineMetrics(), hasLength(2));
          expect(
            paragraph.size.height,
            greaterThanOrEqualTo(painter.height - .1),
          );
        } finally {
          painter.dispose();
        }
        expect(paragraph.textScaler.scale(13.5), 27);
        expect(
          tester.getSemantics(label),
          isSemantics(
            label: 'Favorites 10',
            isButton: true,
            hasTapAction: true,
            isInMutuallyExclusiveGroup: true,
            isSelected: false,
          ),
        );
        tester.semantics.tap(find.semantics.byLabel('Favorites 10'));
        expect(selected, 'favorites');
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('default single-line layout and selection stay unchanged', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      expect(
        AppSegmented<String>(
          options: const {'all': 'All', 'favorites': 'Favorites'},
          value: 'all',
          onChanged: (_) {},
        ).maxLines,
        1,
      );
      String? selected;
      await mount(
        tester,
        maxLines: 1,
        value: 'favorites',
        onChanged: (v) => selected = v,
      );
      final label = find.text('Favorites 10');
      expect(tester.widget<Text>(label).maxLines, 1);
      expect(
        tester.getSemantics(label),
        isSemantics(
          label: 'Favorites 10',
          isButton: true,
          hasTapAction: true,
          isInMutuallyExclusiveGroup: true,
          isSelected: true,
        ),
      );
      await tester.tap(find.text('All 10'));
      expect(selected, 'all');
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });
}
