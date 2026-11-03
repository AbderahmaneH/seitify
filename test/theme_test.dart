import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seitify/ui/theme.dart';

double _contrast(Color a, Color b) {
  final hi = max(a.computeLuminance(), b.computeLuminance());
  final lo = min(a.computeLuminance(), b.computeLuminance());
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  for (final (name, p) in const [('light', Palette.light), ('dark', Palette.dark)]) {
    group('$name palette stays readable', () {
      test('body text and secondary text on every background', () {
        for (final back in [p.background, p.surface, p.raised]) {
          expect(_contrast(p.text, back), greaterThanOrEqualTo(7));
          expect(_contrast(p.muted, back), greaterThanOrEqualTo(4.5));
        }
      });

      test('hints and quiet icons are still visible', () {
        expect(_contrast(p.faint, p.background), greaterThanOrEqualTo(3));
      });

      test('the accent works as text and as a button', () {
        expect(_contrast(p.accent, p.background), greaterThanOrEqualTo(4.5));
        expect(_contrast(p.accent, p.surface), greaterThanOrEqualTo(4.5));
        expect(_contrast(p.onAccent, p.accent), greaterThanOrEqualTo(4.5));
      });

      test('status colours read on the sheets they appear on', () {
        expect(_contrast(p.success, p.surface), greaterThanOrEqualTo(4.5));
        expect(_contrast(p.danger, p.surface), greaterThanOrEqualTo(4.5));
      });

      test('nothing is pure black or pure white', () {
        for (final color in [p.background, p.surface, p.text]) {
          expect(color, isNot(const Color(0xFFFFFFFF)));
          expect(color, isNot(const Color(0xFF000000)));
        }
      });

      test('text stays readable on placeholder covers', () {
        for (final cover in p.covers) {
          expect(_contrast(p.text, cover), greaterThanOrEqualTo(4.5));
        }
      });
    });
  }

  for (final accent in accents) {
    for (final (name, base) in const [('light', Palette.light), ('dark', Palette.dark)]) {
      test('the ${accent.label} accent reads well in the $name theme', () {
        final p = base.withAccent(accent);
        expect(_contrast(p.accent, p.background), greaterThanOrEqualTo(4.5));
        expect(_contrast(p.accent, p.surface), greaterThanOrEqualTo(4.5));
        expect(_contrast(p.onAccent, p.accent), greaterThanOrEqualTo(4.5));
      });
    }
  }

  test('an unknown accent falls back to the default', () {
    expect(accentFor('neon').id, 'apricot');
  });

  test('palettes fade into each other for the theme change animation', () {
    final middle = Palette.light.lerp(Palette.dark, 0.5);
    expect(middle.covers.length, Palette.dark.covers.length);
    expect(Palette.light.lerp(Palette.dark, 1).background, Palette.dark.background);
  });

  test('both themes carry their palette', () {
    expect(seitifyTheme(Palette.light).extension<Palette>(), Palette.light);
    expect(seitifyTheme(Palette.dark).brightness, Brightness.dark);
    expect(seitifyTheme(Palette.light).brightness, Brightness.light);
  });
}
