// Upstream: src/vs/editor/test/common/viewModel/monospaceLineBreaksComputer.test.ts
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/config/font_info.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_model/monospace_line_breaks_computer.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

String parseAnnotatedText(String annotatedText) =>
    annotatedText.replaceAll('|', '');

/// Insert line break markers again, according to algorithm
String toAnnotatedText(String text, ModelLineProjectionData? data) {
  if (data == null) {
    // No wrapping
    return text;
  }
  final result = StringBuffer();
  var previousLineIndex = 0;
  for (var i = 0; i < text.length; i++) {
    final OutputPosition(:outputLineIndex) = data.translateToOutputPosition(i);
    if (previousLineIndex != outputLineIndex) {
      previousLineIndex = outputLineIndex;
      result.write('|');
    }
    result.write(text[i]);
  }
  return result.toString();
}

MonospaceLineBreaksComputerFactory factory(
  String breakBeforeCharacters,
  String breakAfterCharacters,
) => MonospaceLineBreaksComputerFactory(
  breakBeforeCharacters: breakBeforeCharacters,
  breakAfterCharacters: breakAfterCharacters,
);

MonospaceLineBreaksComputerFactory defaultFactory() => factory(
  EditorOption.wordWrapBreakBeforeCharacters.defaultValue,
  EditorOption.wordWrapBreakAfterCharacters.defaultValue,
);

LineInjectedText injected(int column, String content, double? widthInEm) =>
    LineInjectedText(
      ownerId: 0,
      lineNumber: 1,
      column: column,
      options: InjectedTextOptions(content: content, widthInEm: widthInEm),
      order: 0,
    );

class const _Line(final String _text, final List<LineInjectedText>? _injected)
    implements ILineBreaksComputerContext {
  @override
  String getLineContent(int lineNumber) => _text;

  @override
  Map<int, List<LineInjectedText>> getInjectedTexts(List<int> lineNumbers) => {
    if (_injected case final texts? when texts.isNotEmpty)
      for (final lineNumber in lineNumbers) lineNumber: texts,
  };
}

/// Wraps [text] after the column [breakAfter], with a tab size of 4.
ModelLineProjectionData? wrap(
  ILineBreaksComputerFactory factory,
  String text,
  int breakAfter, {
  double columnsForFullWidthChar = 2,
  double halfwidth = 7,
  WrappingIndent wrappingIndent = .none,
  WordBreak wordBreak = .normal,
  bool wrapOnEscapedLineFeeds = false,
  bool useTwoCells = false,
  FontInfo? fontInfo,
  List<LineInjectedText>? injectedTexts,
  ModelLineProjectionData? previous,
}) => (factory.createLineBreaksComputer(
  _Line(text, injectedTexts),
  fontInfo:
      fontInfo ??
      FontInfo(
        pixelRatio: 1,
        fontFamily: 'testFontFamily',
        fontWeight: 'normal',
        fontSize: 14,
        fontFeatureSettings: '',
        fontVariationSettings: '',
        lineHeight: 19,
        letterSpacing: 0,
        isMonospace: true,
        typicalHalfwidthCharacterWidth: halfwidth,
        typicalFullwidthCharacterWidth: halfwidth * columnsForFullWidthChar,
        canUseHalfwidthRightwardsArrow: true,
        spaceWidth: halfwidth,
        middotWidth: halfwidth,
        wsmiddotWidth: halfwidth,
        maxDigitWidth: halfwidth,
        isTrusted: false,
      ),
  tabSize: 4,
  wrappingColumn: breakAfter,
  wrappingIndent: wrappingIndent,
  wordBreak: wordBreak,
  wrapOnEscapedLineFeeds: wrapOnEscapedLineFeeds,
  useTwoCellFullwidthCharacters: useTwoCells,
)..addRequest(1, previous)).finalize().single;

ModelLineProjectionData? assertLineBreaks(
  ILineBreaksComputerFactory factory,
  int breakAfter,
  String annotatedText, {
  WrappingIndent wrappingIndent = .none,
  WordBreak wordBreak = .normal,
}) {
  // Create version of [annotatedText] with line break markers removed
  final text = parseAnnotatedText(annotatedText);
  final data = wrap(
    factory,
    text,
    breakAfter,
    wrappingIndent: wrappingIndent,
    wordBreak: wordBreak,
  );
  expect(toAnnotatedText(text, data), annotatedText);
  return data;
}

void assertLineBreakDataEqual(
  ModelLineProjectionData? a,
  ModelLineProjectionData? b,
) {
  expect(a?.breakOffsets, b?.breakOffsets);
  expect(a?.wrappedTextIndentLength, b?.wrappedTextIndentLength);
  if (a != null && b != null) {
    expect(a.breakOffsetsVisibleColumn, [
      for (final column in b.breakOffsetsVisibleColumn) closeTo(column, 0.001),
    ]);
  }
}

void assertIncrementalLineBreaks(
  ILineBreaksComputerFactory factory,
  String text,
  int breakAfter1,
  String annotatedText1,
  int breakAfter2,
  String annotatedText2, {
  WrappingIndent wrappingIndent = .none,
  double columnsForFullWidthChar = 2,
  bool useTwoCells = false,
}) {
  // sanity check the test
  expect(parseAnnotatedText(annotatedText1), text);
  expect(parseAnnotatedText(annotatedText2), text);

  ModelLineProjectionData? wrapAt(
    int breakAfter, [
    ModelLineProjectionData? previous,
  ]) => wrap(
    factory,
    text,
    breakAfter,
    wrappingIndent: wrappingIndent,
    columnsForFullWidthChar: columnsForFullWidthChar,
    useTwoCells: useTwoCells,
    previous: previous,
  );

  // check that the direct mapping is ok for 1
  final direct1 = wrapAt(breakAfter1);
  expect(toAnnotatedText(text, direct1), annotatedText1);

  // check that the direct mapping is ok for 2
  final direct2 = wrapAt(breakAfter2);
  expect(toAnnotatedText(text, direct2), annotatedText2);

  // check that going from 1 to 2 is ok
  final from1 = wrapAt(breakAfter2, direct1);
  expect(toAnnotatedText(text, from1), annotatedText2);
  assertLineBreakDataEqual(from1, direct2);

  // check that going from 2 to 1 is ok
  final from2 = wrapAt(breakAfter1, direct2);
  expect(toAnnotatedText(text, from2), annotatedText1);
  assertLineBreakDataEqual(from2, direct1);
}

void main() {
  group('Editor ViewModel - MonospaceLineBreaksComputer', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('MonospaceLineBreaksComputer', () {
      final computer = factory('(', '\t).');

      // Empty string
      assertLineBreaks(computer, 5, '');

      // No wrapping if not necessary
      assertLineBreaks(computer, 5, 'aaa');
      assertLineBreaks(computer, 5, 'aaaaa');
      assertLineBreaks(computer, -1, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');

      // Acts like hard wrapping if no char found
      assertLineBreaks(computer, 5, 'aaaaa|a');

      // Honors wrapping character
      assertLineBreaks(computer, 5, 'aaaaa|.');
      assertLineBreaks(computer, 5, 'aaaaa|a.|aaa.|aa');
      assertLineBreaks(computer, 5, 'aaaaa|a..|aaa.|aa');
      assertLineBreaks(computer, 5, 'aaaaa|a...|aaa.|aa');
      assertLineBreaks(computer, 5, 'aaaaa|a....|aaa.|aa');

      // Honors tabs when computing wrapping position
      assertLineBreaks(computer, 5, '\t');
      assertLineBreaks(computer, 5, '\t|aaa');
      assertLineBreaks(computer, 5, '\t|a\t|aa');
      assertLineBreaks(computer, 5, 'aa\ta');
      assertLineBreaks(computer, 5, 'aa\t|aa');

      // Honors wrapping before characters (& gives it priority)
      assertLineBreaks(computer, 5, 'aaa.|aa');
      assertLineBreaks(computer, 5, 'aaa(.|aa');

      // Honors wrapping after characters (& gives it priority)
      assertLineBreaks(computer, 5, 'aaa))|).aaa');
      assertLineBreaks(computer, 5, 'aaa))|).|aaaa');
      assertLineBreaks(computer, 5, 'aaa)|().|aaa');
      assertLineBreaks(computer, 5, 'aaa|(().|aaa');
      assertLineBreaks(computer, 5, 'aa.|(().|aaa');
      assertLineBreaks(computer, 5, 'aa.|(.).|aaa');
    });

    test('accounts for fixed injected text width when wrapping', () {
      final data = wrap(
        factory('', ''),
        'abcdef',
        5,
        injectedTexts: [injected(5, '\xa0', 1)],
      );

      expect(data?.breakOffsets, [4, 7]);
      expect(data?.breakOffsetsVisibleColumn, [4, 7]);
    });

    test(
      'treats multi-character fixed-width injected text as an atomic span',
      () {
        final data = wrap(
          factory('', ''),
          'abcdef',
          5,
          injectedTexts: [injected(4, 'hello', 1)],
        );

        expect(data?.breakOffsets, [8, 11]);
        expect(data?.breakOffsetsVisibleColumn, [8, 11]);
      },
    );

    test(
      'wraps after an escaped line feed followed by fixed-width injected text',
      () {
        final data = wrap(
          factory('', ''),
          '"a\\nb"',
          100,
          injectedTexts: [injected(5, 'hint', 1)],
          wrapOnEscapedLineFeeds: true,
        );

        expect(data?.breakOffsets, [4, 10]);
      },
    );

    test(
      'treats adjacent fixed-width injected texts as separate atomic spans',
      () {
        final data = wrap(
          factory('', ''),
          'abcdef',
          5,
          injectedTexts: [injected(4, 'x', 0.5), injected(4, 'y', 1)],
        );

        expect(data?.breakOffsets, [4, 8]);
        expect(data?.breakOffsetsVisibleColumn, [4, 8]);
      },
    );

    test(
      'keeps fixed-width injected text wider than the wrap column atomic',
      () {
        final data = wrap(
          factory('', ''),
          'abcdef',
          5,
          injectedTexts: [injected(4, 'x', 3)],
        );

        expect(data?.breakOffsets, [3, 4, 7]);
        expect(data?.breakOffsetsVisibleColumn, [3, 4, 7]);
      },
    );

    test(
      'wraps before a tab that no longer fits after fixed-width injected text',
      () {
        final data = wrap(
          factory('', ''),
          'ab\tcd',
          4,
          injectedTexts: [injected(3, '\xa0', 0.75)],
        );

        // `ab` plus a 0.75em wide injection fills 2.75 columns worth of pixels, so the tab (which
        // expands from character column 3 to character column 4) no longer fits and the line wraps
        // right before it.
        expect(data?.breakOffsets, [3, 6]);
        expect(data?.breakOffsetsVisibleColumn, [3, 6]);
      },
    );

    test('expands a tab following fixed-width injected text from the character column', () {
      final data = wrap(
        factory('', ''),
        'ab\tcdefgh',
        10,
        injectedTexts: [injected(3, '\xa0', 1.5)],
      );

      // The injection counts as a single character column, so the tab at character column 3 expands
      // to character column 4 and the whole line spans 10 columns. Its 1.5em is spent on the wrapping
      // decision alone, which runs out of room at `g`. Were that width to leak into the column
      // accumulator, the injection would count as 3 columns, the tab would expand to character
      // column 8, and the line would already run out of room at `e`.
      expect(data?.breakOffsets, [8, 10]);
      expect(data?.breakOffsetsVisibleColumn, [8, 10]);
    });

    test(
      'reserves width for a spacing-only injection at the beginning of a line',
      () {
        final data = wrap(
          factory('', ''),
          'abcdef',
          6,
          injectedTexts: [injected(1, '', 1)],
        );

        // 1em is two columns wide here, so the spacer pushes the last two characters onto a second
        // line. It consumes no character, so the offsets still refer to the original text.
        expect(data?.breakOffsets, [4, 6]);
        expect(data?.breakOffsetsVisibleColumn, [4, 6]);
      },
    );

    test(
      'does not create empty lines for oversized spacing-only injected text',
      () {
        final data = wrap(
          factory('', ''),
          'abc',
          2,
          injectedTexts: [injected(1, '', 2)],
        );

        // The spacer alone already overflows the wrap width, but there is no character before it to
        // wrap, so it must share the first line with `a` rather than emit an empty leading line.
        expect(data?.breakOffsets, [1, 3]);
      },
    );

    test('lets a spacing-only injection in the middle of a line inherit surrounding break opportunities', () {
      final data = wrap(
        factory('', ' '),
        'ab cdef',
        8,
        injectedTexts: [injected(4, '', 1)],
      );

      // The spacer is transparent for break opportunities: it neither creates nor suppresses one, so
      // the break after the space is still recorded even though the spacer sits on top of it, and the
      // line breaks there rather than at `f` where it runs out of room. Its 1em is what makes the line
      // run out of room at all: without it the seven characters fit in the eight available columns.
      expect(data?.breakOffsets, [3, 7]);
      expect(data?.breakOffsetsVisibleColumn, [3, 7]);
    });

    test('ignores a spacing-only injection at the end of a line', () {
      final data = wrap(
        factory('', ''),
        'abcdef',
        6,
        injectedTexts: [injected(7, '', 1)],
      );

      // The line is exactly full, and there is no character after the spacer that could be moved to a
      // following line, so the spacer cannot introduce a break.
      expect(data?.breakOffsets, [6]);
      expect(data?.breakOffsetsVisibleColumn, [6]);
    });

    test('expands a tab following a spacing-only injection from the character column', () {
      final data = wrap(
        factory('', ''),
        'ab\tcd',
        6,
        injectedTexts: [injected(3, '', 1)],
      );

      // The spacer occupies no character column, so the tab still expands from character column 2 to
      // character column 4. Were its 1em width to leak into the column accumulator, the tab would
      // start at character column 4 and expand to character column 8 instead.
      expect(data?.breakOffsets, [3, 5]);
      expect(data?.breakOffsetsVisibleColumn, [4, 6]);
    });

    test('does not use fixed-width injected whitespace as continuation indentation', () {
      final data = wrap(
        factory('', ''),
        'abcdef',
        5,
        injectedTexts: [injected(1, ' ', 0.75)],
        wrappingIndent: .same,
      );

      expect(data?.breakOffsets, [4, 7]);
      expect(data?.wrappedTextIndentLength, 0);
    });

    test('MonospaceLineBreaksComputer incremental 1', () {
      final computer = defaultFactory();
      assertIncrementalLineBreaks(
        computer,
        'just some text and more',
        10,
        'just some |text and |more',
        15,
        'just some text |and more',
      );
      assertIncrementalLineBreaks(
        computer,
        'Cu scripserit suscipiantur eos, in affert pericula contentiones sed, cetero sanctus et pro. Ius vidit magna regione te, sit ei elaboraret liberavisse. Mundi verear eu mea, eam vero scriptorem in, vix in menandri assueverit. Natum definiebas cu vim. Vim doming vocibus efficiantur id. In indoctum deseruisse voluptatum vim, ad debitis verterem sed.',
        47,
        'Cu scripserit suscipiantur eos, in affert |pericula contentiones sed, cetero sanctus et |pro. Ius vidit magna regione te, sit ei |elaboraret liberavisse. Mundi verear eu mea, |eam vero scriptorem in, vix in menandri |assueverit. Natum definiebas cu vim. Vim |doming vocibus efficiantur id. In indoctum |deseruisse voluptatum vim, ad debitis verterem |sed.',
        142,
        'Cu scripserit suscipiantur eos, in affert pericula contentiones sed, cetero sanctus et pro. Ius vidit magna regione te, sit ei elaboraret |liberavisse. Mundi verear eu mea, eam vero scriptorem in, vix in menandri assueverit. Natum definiebas cu vim. Vim doming vocibus efficiantur |id. In indoctum deseruisse voluptatum vim, ad debitis verterem sed.',
      );
      assertIncrementalLineBreaks(
        computer,
        'An his legere persecuti, oblique delicata efficiantur ex vix, vel at graecis officiis maluisset. Et per impedit voluptua, usu discere maiorum at. Ut assum ornatus temporibus vis, an sea melius pericula. Ea dicunt oblique phaedrum nam, eu duo movet nobis. His melius facilis eu, vim malorum temporibus ne. Nec no sale regione, meliore civibus placerat id eam. Mea alii fabulas definitionem te, agam volutpat ad vis, et per bonorum nonumes repudiandae.',
        57,
        'An his legere persecuti, oblique delicata efficiantur ex |vix, vel at graecis officiis maluisset. Et per impedit |voluptua, usu discere maiorum at. Ut assum ornatus |temporibus vis, an sea melius pericula. Ea dicunt |oblique phaedrum nam, eu duo movet nobis. His melius |facilis eu, vim malorum temporibus ne. Nec no sale |regione, meliore civibus placerat id eam. Mea alii |fabulas definitionem te, agam volutpat ad vis, et per |bonorum nonumes repudiandae.',
        58,
        'An his legere persecuti, oblique delicata efficiantur ex |vix, vel at graecis officiis maluisset. Et per impedit |voluptua, usu discere maiorum at. Ut assum ornatus |temporibus vis, an sea melius pericula. Ea dicunt oblique |phaedrum nam, eu duo movet nobis. His melius facilis eu, |vim malorum temporibus ne. Nec no sale regione, meliore |civibus placerat id eam. Mea alii fabulas definitionem |te, agam volutpat ad vis, et per bonorum nonumes |repudiandae.',
      );
      assertIncrementalLineBreaks(
        computer,
        '\t\t"owner": "vscode",',
        14,
        '\t\t"owner|": |"vscod|e",',
        16,
        '\t\t"owner":| |"vscode"|,',
        wrappingIndent: .same,
      );
      assertIncrementalLineBreaks(
        computer,
        '🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇&👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬',
        51,
        '🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇&|👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬',
        50,
        '🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇|&|👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬',
        wrappingIndent: .same,
      );
      assertIncrementalLineBreaks(
        computer,
        '🐇👬&🌞🌖',
        5,
        '🐇👬&|🌞🌖',
        4,
        '🐇👬|&|🌞🌖',
        wrappingIndent: .same,
      );
      assertIncrementalLineBreaks(
        computer,
        '\t\tfunc(\'🌞🏇🍼🌞🏇🍼🐇&👬🌖🌞👬🌖🌞🏇🍼🐇👬\', WrappingIndent.Same);',
        26,
        '\t\tfunc|(\'🌞🏇🍼🌞🏇🍼🐇&|👬🌖🌞👬🌖🌞🏇🍼🐇|👬\', |WrappingIndent.|Same);',
        27,
        '\t\tfunc|(\'🌞🏇🍼🌞🏇🍼🐇&|👬🌖🌞👬🌖🌞🏇🍼🐇|👬\', |WrappingIndent.|Same);',
        wrappingIndent: .same,
      );
      assertIncrementalLineBreaks(
        computer,
        'factory, "xtxtfunc(x"🌞🏇🍼🌞🏇🍼🐇&👬🌖🌞👬🌖🌞🏇🍼🐇👬x"',
        16,
        'factory, |"xtxtfunc|(x"🌞🏇🍼🌞🏇🍼|🐇&|👬🌖🌞👬🌖🌞🏇🍼|🐇👬x"',
        17,
        'factory, |"xtxtfunc|(x"🌞🏇🍼🌞🏇🍼🐇|&👬🌖🌞👬🌖🌞🏇🍼|🐇👬x"',
        wrappingIndent: .same,
      );
    });

    test(
      'issue #95686: CRITICAL: loop forever on the monospaceLineBreaksComputer',
      () {
        final computer = defaultFactory();
        assertIncrementalLineBreaks(
          computer,
          '						<tr dmx-class:table-danger="(alt <= 50)" dmx-class:table-warning="(alt <= 200)" dmx-class:table-primary="(alt <= 400)" dmx-class:table-info="(alt <= 800)" dmx-class:table-success="(alt >= 400)">',
          179,
          '						<tr dmx-class:table-danger="(alt <= 50)" dmx-class:table-warning="(alt <= 200)" dmx-class:table-primary="(alt <= 400)" dmx-class:table-info="(alt <= 800)" |dmx-class:table-success="(alt >= 400)">',
          1,
          '	|	|	|	|	|	|<|t|r| |d|m|x|-|c|l|a|s|s|:|t|a|b|l|e|-|d|a|n|g|e|r|=|"|(|a|l|t| |<|=| |5|0|)|"| |d|m|x|-|c|l|a|s|s|:|t|a|b|l|e|-|w|a|r|n|i|n|g|=|"|(|a|l|t| |<|=| |2|0|0|)|"| |d|m|x|-|c|l|a|s|s|:|t|a|b|l|e|-|p|r|i|m|a|r|y|=|"|(|a|l|t| |<|=| |4|0|0|)|"| |d|m|x|-|c|l|a|s|s|:|t|a|b|l|e|-|i|n|f|o|=|"|(|a|l|t| |<|=| |8|0|0|)|"| |d|m|x|-|c|l|a|s|s|:|t|a|b|l|e|-|s|u|c|c|e|s|s|=|"|(|a|l|t| |>|=| |4|0|0|)|"|>',
          wrappingIndent: .same,
        );
      },
    );

    test(
      'issue #110392: Occasional crash when resize with panel on the right',
      () {
        final computer = defaultFactory();
        assertIncrementalLineBreaks(
          computer,
          '你好 **hello** **hello** **hello-world** hey there!',
          15,
          '你好 **hello** |**hello** |**hello-world**| hey there!',
          1,
          '你|好| |*|*|h|e|l|l|o|*|*| |*|*|h|e|l|l|o|*|*| |*|*|h|e|l|l|o|-|w|o|r|l|d|*|*| |h|e|y| |t|h|e|r|e|!',
          wrappingIndent: .same,
          columnsForFullWidthChar: 1.6605405405405405,
        );
      },
    );

    test('MonospaceLineBreaksComputer - CJK and Kinsoku Shori', () {
      final computer = factory('(', '\t)');
      assertLineBreaks(computer, 5, 'aa \u5b89|\u5b89');
      assertLineBreaks(computer, 5, '\u3042 \u5b89|\u5b89');
      assertLineBreaks(computer, 5, '\u3042\u3042|\u5b89\u5b89');
      assertLineBreaks(computer, 5, 'aa |\u5b89)\u5b89|\u5b89');
      assertLineBreaks(computer, 5, 'aa \u3042|\u5b89\u3042)|\u5b89');
      assertLineBreaks(computer, 5, 'aa |(\u5b89aa|\u5b89');
    });

    test(
      'MonospaceLineBreaksComputer - two-cell full-width character width',
      () {
        const text = '\u3042\u3042\u3042\u3042';
        String wrapWith(
          double columnsForFullWidthChar, {
          required bool useTwoCells,
        }) => toAnnotatedText(
          text,
          wrap(
            factory('(', '\t)'),
            text,
            5,
            columnsForFullWidthChar: columnsForFullWidthChar,
            useTwoCells: useTwoCells,
          ),
        );

        // A font that lies about its full-width ratio
        expect(wrapWith(3, useTwoCells: false), '\u3042|\u3042|\u3042|\u3042');
        expect(wrapWith(3, useTwoCells: true), '\u3042\u3042|\u3042\u3042');
        expect(wrapWith(2, useTwoCells: false), '\u3042\u3042|\u3042\u3042');
      },
    );

    test('MonospaceLineBreaksComputer - two-cell width determines whether continuation indentation fits', () {
      int? wrappedIndentWith(
        int breakAfter,
        double columnsForFullWidthChar, {
        required bool useTwoCells,
      }) => wrap(
        factory('(', '\t)'),
        '    \u3042\u3042\u3042',
        breakAfter,
        columnsForFullWidthChar: columnsForFullWidthChar,
        wrappingIndent: .same,
        useTwoCells: useTwoCells,
      )?.wrappedTextIndentLength;

      expect(wrappedIndentWith(6, 3, useTwoCells: false), 0);
      expect(wrappedIndentWith(6, 3, useTwoCells: true), 4);
      expect(wrappedIndentWith(5, 1, useTwoCells: false), 4);
      expect(wrappedIndentWith(5, 1, useTwoCells: true), 0);
    });

    test('MonospaceLineBreaksComputer - two-cell width uses shared full-width classification', () {
      String wrapWith(String text, {required bool useTwoCells}) =>
          toAnnotatedText(
            text,
            wrap(
              factory('(', '\t)'),
              text,
              5,
              columnsForFullWidthChar: 3,
              useTwoCells: useTwoCells,
            ),
          );
      final fullwidthAscii = '\uFF21' * 4;
      final vaiSyllables = '\uA500' * 4;

      expect(
        wrapWith(fullwidthAscii, useTwoCells: false),
        '\uFF21|\uFF21|\uFF21|\uFF21',
      );
      expect(
        wrapWith(fullwidthAscii, useTwoCells: true),
        '\uFF21\uFF21|\uFF21\uFF21',
      );
      expect(
        wrapWith(vaiSyllables, useTwoCells: false),
        '\uA500|\uA500|\uA500|\uA500',
      );
      expect(
        wrapWith(vaiSyllables, useTwoCells: true),
        '\uA500\uA500|\uA500\uA500',
      );
    });

    test('MonospaceLineBreaksComputer - two-cell width preserves natural control-character metrics', () {
      ModelLineProjectionData? wrapWith(
        String text,
        int breakAfter, {
        required bool useTwoCells,
      }) => wrap(
        factory('(', '\t)'),
        text,
        breakAfter,
        columnsForFullWidthChar: 3,
        useTwoCells: useTwoCells,
      );
      const controlCharacters = '\u0001\u0001';
      const controlCharacterWithTab = '\u0001\t';

      for (final useTwoCells in [false, true]) {
        expect(
          toAnnotatedText(
            controlCharacters,
            wrapWith(controlCharacters, 4, useTwoCells: useTwoCells),
          ),
          '\u0001|\u0001',
        );
        expect(
          wrapWith(
            controlCharacterWithTab,
            3,
            useTwoCells: useTwoCells,
          )?.breakOffsetsVisibleColumn,
          [3, 4],
        );
      }
    });

    test('MonospaceLineBreaksComputer - two-cell width treats combining marks independently', () {
      const combinedCharacter = '\u3042\u0301aa';
      for (final useTwoCells in [false, true]) {
        expect(
          toAnnotatedText(
            combinedCharacter,
            wrap(
              factory('(', '\t)'),
              combinedCharacter,
              4,
              columnsForFullWidthChar: 3,
              useTwoCells: useTwoCells,
            ),
          ),
          '\u3042|\u0301aa',
        );
      }
    });

    test('MonospaceLineBreaksComputer - two-cell width supports incremental line breaks', () {
      final computer = defaultFactory();
      assertIncrementalLineBreaks(
        computer,
        'ああああああ',
        5,
        'ああ|ああ|ああ',
        7,
        'あああ|あああ',
        columnsForFullWidthChar: 3,
        useTwoCells: true,
      );
      assertIncrementalLineBreaks(
        computer,
        '    ああああ',
        8,
        '    ああ|ああ',
        10,
        '    あああ|あ',
        wrappingIndent: .same,
        columnsForFullWidthChar: 3,
        useTwoCells: true,
      );
      assertIncrementalLineBreaks(
        computer,
        '你好 **hello** **hello** **hello-world** hey there!',
        15,
        '你好 **hello** |**hello** |**hello-world**| hey there!',
        1,
        '你|好| |*|*|h|e|l|l|o|*|*| |*|*|h|e|l|l|o|*|*| |*|*|h|e|l|l|o|-|w|o|r|l|d|*|*| |h|e|y| |t|h|e|r|e|!',
        wrappingIndent: .same,
        columnsForFullWidthChar: 1.6605405405405405,
        useTwoCells: true,
      );
    });

    test('MonospaceLineBreaksComputer - WrappingIndent.Same', () {
      final computer = factory('', '\t ');
      assertLineBreaks(
        computer,
        38,
        ' *123456789012345678901234567890123456|7890',
        wrappingIndent: .same,
      );
    });

    test('issue #16332: Scroll bar overlaying on top of text', () {
      final computer = factory('', '\t ');
      assertLineBreaks(
        computer,
        24,
        'a/ very/long/line/of/tex|t/that/expands/beyon|d/your/typical/line/|of/code/',
        wrappingIndent: .indent,
      );
    });

    test('issue #35162: wrappingIndent not consistently working', () {
      final computer = factory('', '\t ');
      expect(
        assertLineBreaks(
          computer,
          24,
          '                t h i s |i s |a l |o n |g l |i n |e',
          wrappingIndent: .indent,
        )!.wrappedTextIndentLength,
        '                    '.length,
      );
    });

    test('issue #75494: surrogate pairs', () {
      final computer = factory('\t', ' ');
      assertLineBreaks(
        computer,
        49,
        '🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼|🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼|🐇👬',
        wrappingIndent: .same,
      );
    });

    test('issue #75494: surrogate pairs overrun 1', () {
      final computer = defaultFactory();
      assertLineBreaks(computer, 4, '🐇👬|&|🌞🌖', wrappingIndent: .same);
    });

    test('issue #75494: surrogate pairs overrun 2', () {
      final computer = defaultFactory();
      assertLineBreaks(
        computer,
        17,
        'factory, |"xtxtfunc|(x"🌞🏇🍼🌞🏇🍼🐇|&👬🌖🌞👬🌖🌞🏇🍼|🐇👬x"',
        wrappingIndent: .same,
      );
    });

    test('MonospaceLineBreaksComputer - WrappingIndent.DeepIndent', () {
      final computer = factory('', '\t ');
      expect(
        assertLineBreaks(
          computer,
          26,
          '        W e A r e T e s t |i n g D e |e p I n d |e n t a t |i o n',
          wrappingIndent: .deepIndent,
        )!.wrappedTextIndentLength,
        '                '.length,
      );
    });

    test('issue #33366: Word wrap algorithm behaves differently around punctuation', () {
      final computer = defaultFactory();
      assertLineBreaks(
        computer,
        23,
        'this is a line of |text, text that sits |on a line',
        wrappingIndent: .same,
      );
    });

    test('issue #152773: Word wrap algorithm behaves differently with bracket followed by comma', () {
      final computer = defaultFactory();
      assertLineBreaks(
        computer,
        24,
        'this is a line of |(text), text that sits |on a line',
        wrappingIndent: .same,
      );
    });

    test(
      'issue #112382: Word wrap doesn\'t work well with control characters',
      () {
        final computer = defaultFactory();
        assertLineBreaks(
          computer,
          6,
          '\x06\x06\x06|\x06\x06\x06',
          wrappingIndent: .same,
        );
      },
    );

    test('Word break work well with Chinese/Japanese/Korean (CJK) text when setting normal', () {
      final computer = defaultFactory();
      assertLineBreaks(
        computer,
        5,
        '你好|1111',
        wrappingIndent: .same,
        wordBreak: .normal,
      );
    });

    test('Word break work well with Chinese/Japanese/Korean (CJK) text when setting keepAll', () {
      final computer = defaultFactory();
      assertLineBreaks(
        computer,
        8,
        '你好1111',
        wrappingIndent: .same,
        wordBreak: .keepAll,
      );
    });

    test('issue #258022: wrapOnEscapedLineFeeds: should work correctly after editor resize', () {
      final computer = defaultFactory();
      // Test text with escaped line feeds - simulates a JSON string with \n
      // The \n should trigger a soft wrap when wrapOnEscapedLineFeeds is enabled
      const text =
          r'"Short text with\nescaped newline and an escaped\\nbackslash"';
      ModelLineProjectionData? wrapWith(
        int breakAfter, [
        ModelLineProjectionData? previous,
      ]) => wrap(
        computer,
        text,
        breakAfter,
        wrapOnEscapedLineFeeds: true,
        previous: previous,
      );

      final initial = wrapWith(30);
      expect(toAnnotatedText(text, initial), contains(r'with\n'));

      // Now simulate editor resize by computing line breaks with different width
      // using previous data
      final fresh = toAnnotatedText(text, wrapWith(35));
      expect(fresh, contains(r'with\n'));
      expect(toAnnotatedText(text, wrapWith(35, initial)), fresh);
    });
  });

  group('not in upstream', () {
    const texts = [
      '',
      'a',
      '  foo(bar, baz) => "tổng số lượng dòng ở đây".length;',
      '\t\tif (a) {\tb = c;\t}\t// the end',
      '          ',
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      '\u0001a\u001bb \u0002cd\u0003 ef',
      '「漢字」とかな、カナ。 mixed with text',
      '😀😀 😀😀a😀',
      r'"one\ntwo\\nthree\n"',
    ];

    test('after a change of the width a line is wrapped as if it were new', () {
      for (final text in texts) {
        for (final indent in WrappingIndent.values) {
          for (final injectedTexts in [
            null,
            [
              injected(1 + text.length ~/ 3, 'in ject', null),
              injected(1 + text.length, 'x', 2.5),
            ],
          ]) {
            ModelLineProjectionData? wrapAt(
              int breakAfter, [
              ModelLineProjectionData? previous,
            ]) => wrap(
              defaultFactory(),
              text,
              breakAfter,
              wrappingIndent: indent,
              halfwidth: 7.224609375,
              columnsForFullWidthChar: 12 / 7.224609375,
              wrapOnEscapedLineFeeds: true,
              injectedTexts: injectedTexts,
              previous: previous,
            );
            final fresh = {
              for (final width in [-1, 1, 2, 3, 5, 8, 13, 21, 34, 55])
                width: wrapAt(width),
            };
            for (final previous in fresh.values) {
              for (final MapEntry(key: width, value: expected)
                  in fresh.entries) {
                final data = wrapAt(width, previous);
                final reason = '$text at $width, $indent';
                expect(
                  data?.breakOffsets,
                  expected?.breakOffsets,
                  reason: reason,
                );
                expect(
                  data?.breakOffsetsVisibleColumn,
                  expected?.breakOffsetsVisibleColumn,
                  reason: reason,
                );
                expect(
                  data?.wrappedTextIndentLength,
                  expected?.wrappedTextIndentLength,
                  reason: reason,
                );
              }
            }
          }
        }
      }
    });

    test('no part of a wrapped line is empty, and all belong together', () {
      for (final text in texts) {
        for (var width = 1; width < 30; width++) {
          final data = wrap(
            defaultFactory(),
            text,
            width,
            wrappingIndent: .same,
          );
          if (data == null) continue;
          expect(data.breakOffsets.length, greaterThan(1));
          expect(data.breakOffsets.last, text.length);
          expect(
            data.breakOffsets.length,
            data.breakOffsetsVisibleColumn.length,
          );
          var last = 0;
          for (final offset in data.breakOffsets) {
            expect(offset, greaterThan(last), reason: '$text at $width');
            last = offset;
          }
        }
      }
    });

    test('a font that was not measured yet', () {
      // Without a width all fits. With one for half a cell only, no character
      // fits behind the indentation, and each gets a line.
      expect(
        wrap(
          defaultFactory(),
          '    foo bar',
          4,
          wrappingIndent: .same,
          halfwidth: 0,
        ),
        isNull,
      );
      for (final text in ['foo bar', '漢漢漢\tfoo bar']) {
        expect(wrap(defaultFactory(), text, 4, halfwidth: 0), isNull);
      }
      expect(
        wrap(
          defaultFactory(),
          '漢\tfoo bar',
          4,
          halfwidth: 0,
          injectedTexts: const [
            LineInjectedText(
              ownerId: 0,
              lineNumber: 1,
              column: 3,
              options: InjectedTextOptions(content: 'x'),
              order: 0,
            ),
          ],
        )?.breakOffsetsVisibleColumn,
        [12],
      );
      expect(
        wrap(
          defaultFactory(),
          '    foo bar',
          4,
          wrappingIndent: .same,
          columnsForFullWidthChar: 0,
        )?.breakOffsets,
        [4, 5, 6, 7, 8, 9, 10, 11],
      );
    });

    test('the columns of a font that was not measured yet', () {
      const font = FontInfo.unknown();
      final byLineFeed = wrap(
        defaultFactory(),
        r'"ab\ncd"',
        20,
        fontInfo: font,
        wrapOnEscapedLineFeeds: true,
      )!;
      expect(byLineFeed.breakOffsets, [5, 8]);
      expect(byLineFeed.breakOffsetsVisibleColumn, [5, 8]);
      final withInjectedText = wrap(
        defaultFactory(),
        '\tfoo bar',
        4,
        fontInfo: font,
        injectedTexts: const [
          LineInjectedText(
            ownerId: 0,
            lineNumber: 1,
            column: 3,
            options: InjectedTextOptions(content: 'x'),
            order: 0,
          ),
        ],
      )!;
      expect(withInjectedText.breakOffsets, [9]);
      expect(withInjectedText.breakOffsetsVisibleColumn, [12]);
      expect(
        wrap(
          defaultFactory(),
          r'"漢\n漢"',
          20,
          fontInfo: font,
          wrapOnEscapedLineFeeds: true,
          useTwoCells: true,
        )!.breakOffsetsVisibleColumn,
        [5, 8],
      );
    });

    test('as many characters fit as there are columns', () {
      // 100 times 7.2 is less than the sum of 100 widths of 7.2.
      for (final text in ['a' * 100, 'aaa\t${'a' * 96}', '漢${'a' * 98}']) {
        expect(wrap(defaultFactory(), text, 100, halfwidth: 7.2), isNull);
        expect(
          wrap(defaultFactory(), '${text}a', 100, halfwidth: 7.2),
          isNotNull,
        );
      }
    });

    test('a tab behind wide characters ends exactly at its column', () {
      // In parts of a pixel, so that they are whole numbers.
      for (final (half, full) in const [
        (7168, 16875),
        (7398, 12288),
        (7398, 14796),
        (8640, 12288),
        (8640, 8448),
        (1024, 1700),
        (512, 768),
      ]) {
        // 45 characters of 12288 are 64 columns of 8640, where a tab stops.
        for (var count = 1; count < 100; count++) {
          for (final start in ['', 'a', '\u0001']) {
            // Of a tab size of 4
            final before =
                (start == 'a' ? half : start.length * full) + count * full;
            final end = (before ~/ (4 * half) + 1) * 4 + 3;
            ModelLineProjectionData? wrapAt(int column, {String before = ''}) =>
                wrap(
                  defaultFactory(),
                  '$before$start${'漢' * count}\tabc',
                  column,
                  halfwidth: half / 1024,
                  columnsForFullWidthChar: full / half,
                  wordBreak: .keepAll,
                );
            final reason = '$half $full $count $start';
            expect(wrapAt(end), isNull, reason: reason);
            expect(wrapAt(end - 1)!.breakOffsetsVisibleColumn.last, end);

            // The same in a line that goes on.
            if (end > 8) {
              const word = 'aaaaaaa ';
              final length = word.length + start.length + count + 4;
              final data = wrapAt(end, before: word)!;
              expect(data.breakOffsets, [8, length], reason: reason);
              expect(data.breakOffsetsVisibleColumn, [8, end + 8]);
              expect(
                wrapAt(end - 1, before: word)!.breakOffsets,
                hasLength(3),
                reason: reason,
              );
            }
          }
        }
      }
    });

    test('an indentation can be broken inside', () {
      expect(
        wrap(
          factory('', ' '),
          ' \t \tabcdefgh',
          10,
          wrappingIndent: .none,
        )?.breakOffsets,
        [3, 11, 12],
      );
    });

    test('an escaped line feed is a break only in a text with quotes', () {
      for (final (text, wrapOnEscapedLineFeeds, expected) in [
        (r'"ab\ncd"', true, [5, 8]),
        (r'"ab\ncd"', false, null),
        (r'ab\ncd', true, null),
      ]) {
        expect(
          wrap(
            defaultFactory(),
            text,
            20,
            wrapOnEscapedLineFeeds: wrapOnEscapedLineFeeds,
          )?.breakOffsets,
          expected,
          reason: '$text, $wrapOnEscapedLineFeeds',
        );
      }
    });

    test('a line can be broken at Han and Kana, and only there', () {
      for (final (first, last) in [
        (0x3040, 0x30FF),
        (0x3400, 0x4DBF),
        (0x4E00, 0x9FFF),
      ]) {
        for (final (charCode, isGoodPlace) in [
          (first - 1, false),
          (first, true),
          (last, true),
          (last + 1, false),
        ]) {
          // Without a good place the line has at least four characters.
          final text = 'ab${String.fromCharCode(charCode)}cdef';
          expect(
            wrap(factory('', ''), text, 5)?.breakOffsets.first == 3,
            isGoodPlace,
            reason: charCode.toRadixString(16),
          );
        }
      }
    });

    test('there is no good place for a break before the first character', () {
      // The injected text without characters fills the line, and `(` stands where
      // a break would be good.
      expect(
        wrap(
          factory('(', ''),
          '(bc',
          2,
          injectedTexts: [injected(1, '', 2)],
        )?.breakOffsets,
        [1, 3],
      );
    });

    test(
      'a tab in fixed-width injected text ends at a multiple of the tab size',
      () {
        final data = wrap(
          factory('', ''),
          'xxyy',
          5,
          injectedTexts: [injected(3, 'a\tb', 1)],
        );
        // Columns: xx to 2, a to 3, the tab to 4, b to 5, y to 6 and 7
        expect(data?.breakOffsets, [6, 7]);
        expect(data?.breakOffsetsVisibleColumn, [6, 7]);
      },
    );

    test('injected text with a width one behind the end of the line', () {
      ModelLineProjectionData? wrapOne(int breakAfter) => wrap(
        defaultFactory(),
        'x',
        breakAfter,
        // Between the two characters of a line ending
        injectedTexts: [injected(3, 'one', 1)],
      );
      final whole = wrapOne(10)!;
      expect(whole.breakOffsets, [4]);
      // As in upstream, where the character that is not there takes a column.
      expect(whole.breakOffsetsVisibleColumn, [5]);
      expect(wrapOne(3)!.breakOffsets, [2, 4]);
    });

    test('a line that is not wrapped keeps its injected text', () {
      for (final (text, width) in [('abc', -1), ('', 5), ('abc', 80)]) {
        final data = wrap(
          defaultFactory(),
          text,
          width,
          injectedTexts: [injected(1, 'x', null)],
        );
        expect(data?.injections.single.options.content, 'x');
        expect(data?.breakOffsets, [text.length + 1]);
        expect(data?.wrappedTextIndentLength, 0);
        expect(wrap(defaultFactory(), text, width), isNull);
      }
    });
  });
}
