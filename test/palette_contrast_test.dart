import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vps_tell_you/core/app_palette.dart';
import 'package:vps_tell_you/core/ui/app_list.dart';

double _lum(Color c) {
  double ch(double v) =>
      v <= .03928 ? v / 12.92 : math.pow((v + .055) / 1.055, 2.4).toDouble();
  return .2126 * ch(c.r) + .7152 * ch(c.g) + .0722 * ch(c.b);
}

double contrast(Color fg, Color bg) {
  final a = _lum(fg), b = _lum(bg);
  return (math.max(a, b) + .05) / (math.min(a, b) + .05);
}

void main() {
  for (final p in [AppPalette.light, AppPalette.dark]) {
    final name = p.isDark ? 'dark' : 'light';
    group('$name palette contrast', () {
      void expectAA(String label, Color fg, Color bg) {
        expect(
          contrast(fg, bg),
          greaterThanOrEqualTo(4.5),
          reason: '$label ${contrast(fg, bg).toStringAsFixed(2)}:1',
        );
      }

      test('text roles on surface', () {
        expectAA('text', p.text, p.surface);
        expectAA('text2', p.text2, p.surface);
        expectAA('text3', p.text3, p.surface);
        expectAA('amber', p.amber, p.surface);
        expectAA('red', p.red, p.surface);
        expectAA('green', p.green, p.surface);
        expectAA('teal category', p.teal, p.surface);
        expectAA('accent', p.primary, p.surface);
      });

      test('text2 and text on the page background', () {
        expectAA('text', p.text, p.bg);
        expectAA('text2', p.text2, p.bg);
        expectAA('teal category', p.teal, p.bg);
        expectAA('text3', p.text3, p.bg);
        expectAA('accent', p.primary, p.bg);
        expectAA('red', p.red, p.bg);
        expectAA('amber', p.amber, p.bg);
        expectAA('idle tab during drag', p.text2, p.primarySoft);
        expectAA('selected segment', p.text, p.segmentThumb);
      });

      test('primary button foreground contrasts with its fill', () {
        expectAA('onPrimary/primary', p.onPrimary, p.primary);
      });

      test('status text on its soft fill', () {
        expectAA('amber/amberSoft', p.amber, p.amberSoft);
        expectAA('red/redSoft', p.red, p.redSoft);
        expectAA('green/greenSoft', p.green, p.greenSoft);
        expectAA('accent/primarySoft', p.primary, p.primarySoft);
        expectAA('onPrimarySoft/primarySoft', p.onPrimarySoft, p.primarySoft);
      });

      test(
        'icon tile glyphs keep 3:1 (and 4.5:1 for text roles) on the tile',
        () {
          for (final tint in [
            AppTints.accent,
            AppTints.amber,
            AppTints.red,
            AppTints.neutral,
          ]) {
            final (bg, fg) = AppIconSquare.colorsFor(p, tint);
            expect(contrast(fg, bg), greaterThanOrEqualTo(3));
          }
          // The accent tile is visibly stronger than the plain soft fill.
          expect(
            AppIconSquare.colorsFor(p, AppTints.accent).$1,
            isNot(p.primarySoft),
          );
        },
      );

      test('text2 on neutral fills (swipe action / avatar)', () {
        final over = Color.alphaBlend(p.fill, p.surface);
        expectAA('text2/fill', p.text2, over);
      });
    });
  }
}
