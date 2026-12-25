import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/config/font_info.dart';
import 'package:donaco/src/editor/common/core/word_character_classifier.dart';
import 'package:donaco/src/editor/common/core/word_helper.dart';
import 'package:test/test.dart';

import '../test_font_info.dart';

/// For each option that can be set: its default, another value and how the
/// settings write that one.
const _kSettable = <EditorOption<Object>, (Object, Object, Object)>{
  .autoClosingBrackets: (
    EditorAutoClosingStrategy.languageDefined,
    EditorAutoClosingStrategy.beforeWhitespace,
    'beforeWhitespace',
  ),
  .autoClosingComments: (
    EditorAutoClosingStrategy.languageDefined,
    EditorAutoClosingStrategy.never,
    'never',
  ),
  .autoClosingDelete: (
    EditorAutoClosingEditStrategy.auto,
    EditorAutoClosingEditStrategy.always,
    'always',
  ),
  .autoClosingOvertype: (
    EditorAutoClosingEditStrategy.auto,
    EditorAutoClosingEditStrategy.never,
    'never',
  ),
  .autoClosingQuotes: (
    EditorAutoClosingStrategy.languageDefined,
    EditorAutoClosingStrategy.always,
    'always',
  ),
  .autoIndent: (
    EditorAutoIndentStrategy.full,
    EditorAutoIndentStrategy.brackets,
    'brackets',
  ),
  .autoSurround: (
    EditorAutoSurroundStrategy.languageDefined,
    EditorAutoSurroundStrategy.quotes,
    'quotes',
  ),
  .columnSelection: (false, true, true),
  .stickyTabStops: (false, true, true),
  .copyWithSyntaxHighlighting: (true, false, false),
  .emptySelectionClipboard: (true, false, false),
  .multiCursorMergeOverlapping: (true, false, false),
  .multiCursorPaste: (MultiCursorPaste.spread, MultiCursorPaste.full, 'full'),
  .multiCursorLimit: (10000, 7, 7),
  .overtypeOnPaste: (true, false, false),
  .readOnly: (false, true, true),
  .tabFocusMode: (false, true, true),
  .trimWhitespaceOnDelete: (false, true, true),
  .useTabStops: (true, false, false),
  .wordBreak: (WordBreak.normal, WordBreak.keepAll, 'keepAll'),
  .wordSegmenterLocales: (<String>[], ['ja'], ['ja']),
  .wordSeparators: (kUsualWordSeparators, '-', '-'),
  .wordWrapBreakAfterCharacters: (
    ' \t})]?|/&.,;¢°′″‰℃、。｡､￠，．：；？！％・･ゝゞヽヾーァィゥェォッャュョヮヵヶぁぃぅぇぉっゃゅょゎゕゖ'
        'ㇰㇱㇲㇳㇴㇵㇶㇷㇸㇹㇺㇻㇼㇽㇾㇿ々〻ｧｨｩｪｫｬｭｮｯｰ”〉》」』】〕）］｝｣',
    '-',
    '-',
  ),
  .wordWrapBreakBeforeCharacters: ('([{‘“〈《「『【〔（［｛｢£¥＄￡￥+＋', '-', '-'),
  .wrapOnEscapedLineFeeds: (false, true, true),
};

/// Sets every option through the constructor to the second value of
/// [_kSettable].
final _allSet = EditorOptions(
  autoClosingBrackets: .beforeWhitespace,
  autoClosingComments: .never,
  autoClosingDelete: .always,
  autoClosingOvertype: .never,
  autoClosingQuotes: .always,
  autoIndent: .brackets,
  autoSurround: .quotes,
  columnSelection: true,
  stickyTabStops: true,
  copyWithSyntaxHighlighting: false,
  emptySelectionClipboard: false,
  multiCursorMergeOverlapping: false,
  multiCursorPaste: .full,
  multiCursorLimit: 7,
  overtypeOnPaste: false,
  readOnly: true,
  tabFocusMode: true,
  trimWhitespaceOnDelete: true,
  useTabStops: false,
  wordBreak: .keepAll,
  wordSegmenterLocales: ['ja'],
  wordSeparators: '-',
  wordWrapBreakAfterCharacters: '-',
  wordWrapBreakBeforeCharacters: '-',
  wrapOnEscapedLineFeeds: true,
);

EnvironmentalOptions _environment({
  double outerWidth = 100,
  double outerHeight = 100,
  FontInfo? fontInfo,
  bool emptySelectionClipboard = true,
}) => EnvironmentalOptions(
  outerWidth: outerWidth,
  outerHeight: outerHeight,
  fontInfo: fontInfo ?? createTestFontInfo(),
  emptySelectionClipboard: emptySelectionClipboard,
);

ComputedEditorOptions _compute(
  EditorOptions options, [
  EnvironmentalOptions? environment,
]) => options.validate().compute(environment ?? _environment());

void main() {
  setUp(() {
    WordCharacterClassifier.createSegmenter = (locales) =>
        locales.single == 'xx' ? null : (_) => const [];
  });
  tearDown(() => WordCharacterClassifier.createSegmenter = null);

  final settable = EditorOption.values.where((option) => !option.isComputed);

  group('every option that can be set', () {
    test('is in the lists of this test', () {
      expect(_kSettable.keys.toSet(), settable.toSet());
    });

    test('has its default', () {
      final options = _compute(EditorOptions());
      for (final MapEntry(key: option, value: (defaultValue, _, _))
          in _kSettable.entries) {
        expect(option.defaultValue, defaultValue, reason: option.name);
        expect(options.get(option), defaultValue, reason: option.name);
      }
    });

    test('is set by the constructor', () {
      final options = _compute(_allSet);
      for (final MapEntry(key: option, value: (_, other, _))
          in _kSettable.entries) {
        expect(options.get(option), other, reason: option.name);
      }
    });

    test('is set by the settings, and is the only one that changes', () {
      final defaults = _compute(EditorOptions());
      for (final MapEntry(key: option, value: (_, other, json))
          in _kSettable.entries) {
        final options = _compute(EditorOptions.fromJson({option.name: json}));
        expect(options.get(option), other, reason: option.name);

        final event = options.changesFrom(defaults);
        expect(EditorOption.values.where(event!.hasChanged), [
          option,
        ], reason: option.name);
      }
    });

    test('equals itself when it is made again', () {
      final options = EditorOptions.fromJson({
        for (final MapEntry(key: option, value: (_, _, json))
            in _kSettable.entries)
          // Another list, as a new reading of the settings gives it.
          option.name: json is List<Object?> ? [...json] : json,
      });
      expect(_compute(options).changesFrom(_compute(_allSet)), isNull);
    });

    test('has its default for an object, or is on if it is a switch', () {
      for (final option in settable) {
        final value = _compute(EditorOptions.fromJson({option.name: const {}}))
            .get(option);
        expect(
          value,
          // Upstream takes every object for true.
          option.defaultValue is bool ? true : option.defaultValue,
          reason: option.name,
        );
      }
    });
  });

  test('validation of the settings', () {
    Object? read(EditorOption<Object?> option, Object? value) =>
        option.validate(value);

    for (final (value, expected) in [
      (null, false),
      (false, false),
      ('false', false),
      ('', false),
      (0, false),
      (double.nan, false),
      (true, true),
      ('true', true),
      ('no', true),
      (1, true),
    ]) {
      expect(read(.useTabStops, value), expected, reason: '$value');
    }
    for (final (value, expected) in [
      (0, 1),
      (-5, 1),
      (1, 1),
      (100000, 100000),
      (100001, 100000),
      (double.infinity, 100000),
      (double.nan, 10000),
      (3.9, 3),
      ('12', 12),
      (' 12px', 12),
      ('-3', 1),
      ('99999999999999999999', 100000),
      ('px', 10000),
      ('', 10000),
      (null, 10000),
      (true, 10000),
    ]) {
      expect(read(.multiCursorLimit, value), expected, reason: '$value');
    }
    expect(read(.wordSeparators, ''), '');
    expect(read(.wordSeparators, 1), kUsualWordSeparators);
    expect(read(.autoIndent, 'Full'), EditorAutoIndentStrategy.full);
    expect(read(.autoIndent, 'keep'), EditorAutoIndentStrategy.keep);
    expect(read(.wordSegmenterLocales, 'ja'), ['ja']);
    expect(read(.wordSegmenterLocales, ['ja', 1, 'xx', 'vi']), ['ja', 'vi']);

    WordCharacterClassifier.createSegmenter = null;
    expect(read(.wordSegmenterLocales, 'ja'), isEmpty);
  });

  test('a later option takes the place of an earlier one', () {
    final options = EditorOptions(readOnly: true, multiCursorLimit: 3)
        .updatedWith(EditorOptions(readOnly: false, useTabStops: false))
        .validate();
    expect(options.get(.readOnly), false);
    expect(options.get(.multiCursorLimit), 3);
    expect(options.get(.useTabStops), false);
  });

  test('an option can get its default back', () {
    final options = EditorOptions(
      readOnly: true,
      multiCursorLimit: 3,
    ).without({.readOnly, .useTabStops});
    expect(options.validate().get(.readOnly), false);
    expect(options.validate().get(.multiCursorLimit), 3);
    expect(options.validate().get(.useTabStops), true);
  });

  group('computed options', () {
    test('have a default before anything is measured', () {
      expect(
        EditorOption.layoutInfo.defaultValue,
        const EditorLayoutInfo(width: 0, height: 0),
      );
      // As `FONT_INFO_DEFAULT` of upstream, but without a name.
      final FontInfo font = EditorOption.fontInfo.defaultValue;
      expect([
        font.pixelRatio,
        font.fontSize,
        font.lineHeight,
        font.letterSpacing,
        font.typicalHalfwidthCharacterWidth,
        font.typicalFullwidthCharacterWidth,
        font.spaceWidth,
        font.middotWidth,
        font.wsmiddotWidth,
        font.maxDigitWidth,
      ], everyElement(0));
      expect([
        font.fontFamily,
        font.fontWeight,
        font.fontFeatureSettings,
        font.fontVariationSettings,
      ], everyElement(''));
      expect([
        font.isMonospace,
        font.canUseHalfwidthRightwardsArrow,
        font.isTrusted,
      ], everyElement(false));
    });

    test('come from the environment', () {
      final fontInfo = createTestFontInfo();
      final options = _compute(
        EditorOptions(),
        _environment(outerWidth: 640.7, outerHeight: 480.9, fontInfo: fontInfo),
      );
      expect(options.get(.fontInfo), same(fontInfo));
      expect(
        options.get(.layoutInfo),
        const EditorLayoutInfo(width: 640, height: 480),
      );
    });

    test('a size without a limit counts as none', () {
      for (final size in [double.infinity, double.nan]) {
        final options = _compute(
          EditorOptions(),
          _environment(outerWidth: size, outerHeight: size),
        );
        expect(
          options.get(.layoutInfo),
          const EditorLayoutInfo(width: 0, height: 0),
        );
      }
    });

    test('cannot be set', () {
      final options = _compute(
        EditorOptions.fromJson({
          'fontInfo': const FontInfo.unknown(),
          'layoutInfo': const EditorLayoutInfo(width: 1, height: 1),
          'unknown': 1,
        }),
      );
      expect(options.changesFrom(_compute(EditorOptions())), isNull);
    });

    test('change with the environment', () {
      final before = _compute(EditorOptions());
      List<EditorOption<Object?>> changes(EnvironmentalOptions environment) => [
        ...EditorOption.values.where(
          _compute(
            EditorOptions(),
            environment,
          ).changesFrom(before)!.hasChanged,
        ),
      ];
      expect(changes(_environment(outerHeight: 50)), [EditorOption.layoutInfo]);
      expect(changes(_environment(outerWidth: 50)), [EditorOption.layoutInfo]);
      expect(changes(_environment(fontInfo: const .unknown())), [
        EditorOption.fontInfo,
      ]);
      expect(changes(_environment(emptySelectionClipboard: false)), [
        EditorOption.emptySelectionClipboard,
      ]);
    });
  });

  test('two fonts are equal if all of them is', () {
    FontInfo font({
      double pixelRatio = 1,
      String fontFamily = 'a',
      String fontWeight = 'b',
      double fontSize = 2,
      String fontFeatureSettings = 'c',
      String fontVariationSettings = 'd',
      int lineHeight = 3,
      double letterSpacing = 4,
      bool isMonospace = true,
      double typicalHalfwidthCharacterWidth = 5,
      double typicalFullwidthCharacterWidth = 6,
      bool canUseHalfwidthRightwardsArrow = true,
      double spaceWidth = 7,
      double middotWidth = 8,
      double wsmiddotWidth = 9,
      double maxDigitWidth = 10,
      bool isTrusted = true,
    }) => FontInfo(
      pixelRatio: pixelRatio,
      fontFamily: fontFamily,
      fontWeight: fontWeight,
      fontSize: fontSize,
      fontFeatureSettings: fontFeatureSettings,
      fontVariationSettings: fontVariationSettings,
      lineHeight: lineHeight,
      letterSpacing: letterSpacing,
      isMonospace: isMonospace,
      typicalHalfwidthCharacterWidth: typicalHalfwidthCharacterWidth,
      typicalFullwidthCharacterWidth: typicalFullwidthCharacterWidth,
      canUseHalfwidthRightwardsArrow: canUseHalfwidthRightwardsArrow,
      spaceWidth: spaceWidth,
      middotWidth: middotWidth,
      wsmiddotWidth: wsmiddotWidth,
      maxDigitWidth: maxDigitWidth,
      isTrusted: isTrusted,
    );

    expect(font(), font());
    expect(font().hashCode, font().hashCode);
    for (final (i, other) in [
      font(pixelRatio: 0),
      font(fontFamily: ''),
      font(fontWeight: ''),
      font(fontSize: 0),
      font(fontFeatureSettings: ''),
      font(fontVariationSettings: ''),
      font(lineHeight: 0),
      font(letterSpacing: 0),
      font(isMonospace: false),
      font(typicalHalfwidthCharacterWidth: 0),
      font(typicalFullwidthCharacterWidth: 0),
      font(canUseHalfwidthRightwardsArrow: false),
      font(spaceWidth: 0),
      font(middotWidth: 0),
      font(wsmiddotWidth: 0),
      font(maxDigitWidth: 0),
      font(isTrusted: false),
    ].indexed) {
      expect(other, isNot(font()), reason: '$i');
    }

    // The base class compares less, and does not take them for equal either.
    const bare = BareFontInfo(
      pixelRatio: 1,
      fontFamily: 'a',
      fontWeight: 'b',
      fontSize: 2,
      fontFeatureSettings: 'c',
      fontVariationSettings: 'd',
      lineHeight: 3,
      letterSpacing: 4,
    );
    expect(bare, isNot(font()));
    expect(font(), isNot(bare));
  });
}
