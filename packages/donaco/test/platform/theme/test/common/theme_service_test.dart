// No upstream test covers themeService.ts.
import 'package:donaco/src/base/common/color.dart';
import 'package:donaco/src/platform/theme/common/theme.dart';
import 'package:donaco/src/platform/theme/common/theme_service.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import 'test_theme_service.dart';

void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  final red = EditorColor.red;
  final green = EditorColor.green;
  final blue = EditorColor.blue;

  test('EditorColorScheme', () {
    expect(EditorColorScheme.values.where((scheme) => scheme.isDark), [
      EditorColorScheme.dark,
      EditorColorScheme.highContrastDark,
    ]);
    expect(EditorColorScheme.values.where((scheme) => scheme.isHighContrast), [
      EditorColorScheme.highContrastDark,
      EditorColorScheme.highContrastLight,
    ]);
  });

  test('ClassStyle is a value', () {
    final style = ClassStyle(color: red, backgroundColor: blue);

    expect(style, ClassStyle(color: red, backgroundColor: blue));
    expect(
      style.hashCode,
      ClassStyle(color: red, backgroundColor: blue).hashCode,
    );
    expect(style, isNot(ClassStyle(color: green, backgroundColor: blue)));
    expect(style, isNot(ClassStyle(color: red, backgroundColor: green)));
    expect('$style', 'ClassStyle(color: #ff0000, backgroundColor: #0000ff)');
  });

  group('ThemingRegistry', () {
    test('participants get the theme, and later rules count', () {
      final theme = TestColorTheme();
      final registry = ThemingRegistry([
        (given, addStyle) {
          expect(given, same(theme));
          addStyle('a', ClassStyle(color: red, backgroundColor: red));
          addStyle('b', ClassStyle(color: green));
        },
        (theme, addStyle) => addStyle('a', ClassStyle(backgroundColor: blue)),
      ]);
      final styles = registry.createStyles(theme);

      expect(styles['a'], ClassStyle(color: red, backgroundColor: blue));
      expect(styles['b'], ClassStyle(color: green));
      expect(styles['c'], isNull);
      expect(styles[''], isNull);
      expect(styles.rules, [
        ('a', ClassStyle(color: red, backgroundColor: red)),
        ('b', ClassStyle(color: green)),
        ('a', ClassStyle(backgroundColor: blue)),
      ]);
    });

    test('several class names merge by property in the order of the rules', () {
      final styles = ThemingRegistry([
        (theme, addStyle) {
          addStyle('a', ClassStyle(color: red));
          addStyle('b', ClassStyle(color: green, backgroundColor: green));
          addStyle('a', ClassStyle(color: blue));
        },
      ]).createStyles(TestColorTheme());
      final merged = ClassStyle(color: blue, backgroundColor: green);

      expect(styles['a b'], merged);
      expect(styles['b a'], merged);
      expect(styles['  b  unknown a a '], merged);
      expect(styles['a b'], same(styles['a b']));
    });

    test('a higher priority counts before a later rule', () {
      final styles = ThemingRegistry([
        (theme, addStyle) {
          addStyle('a', ClassStyle(color: red), priority: 1);
          addStyle('b', ClassStyle(color: blue), priority: -1);
        },
        (theme, addStyle) {
          addStyle('b', ClassStyle(color: green, backgroundColor: green));
          addStyle('c', ClassStyle(color: blue));
          addStyle('b', ClassStyle(color: blue), priority: 1);
        },
      ]).createStyles(TestColorTheme());

      expect(styles['a c'], ClassStyle(color: red));
      expect(styles['a b'], ClassStyle(color: blue, backgroundColor: green));
      expect(styles.rules, [
        ('b', ClassStyle(color: blue)),
        ('b', ClassStyle(color: green, backgroundColor: green)),
        ('c', ClassStyle(color: blue)),
        ('a', ClassStyle(color: red)),
        ('b', ClassStyle(color: blue)),
      ]);
    });

    test('register adds a participant until it is disposed', () {
      final registry = ThemingRegistry();
      void participant(IColorTheme theme, AddStyle addStyle) =>
          addStyle('a', ClassStyle(color: red));
      ClassStyles styles() => registry.createStyles(TestColorTheme());

      final before = styles();
      final registration = registry.register(participant);
      expect(styles()['a'], ClassStyle(color: red));
      expect(before['a'], isNull);

      registration.dispose();
      expect(styles().rules, isEmpty);
    });
  });
}
