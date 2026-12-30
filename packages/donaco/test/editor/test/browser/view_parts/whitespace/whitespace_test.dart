import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/uint.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:donaco/view.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../common/core/test_language_id_codec.dart';
import '../../view_model/test_view_model.dart';

/// The scenario `whitespace` compares which characters have a sign with upstream.
void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  /// The text with an `x` in place of each space or tab that has a sign.
  String mark(
    String text,
    RenderWhitespace mode, {
    int indent = 0,
    bool isWrapped = false,
    int limit = -1,
    List<OffsetRange> selected = const [],
  }) {
    final units = text.codeUnits.toList();
    final input = RenderLineInput(
      useMonospaceOptimizations: true,
      canUseHalfwidthRightwardsArrow: true,
      lineContent: text,
      continuesWithWrappedLine: isWrapped,
      isBasicAscii: true,
      containsRtl: false,
      fauxIndentLength: indent,
      lineTokens: LineTokens.empty(text, TestLanguageIdCodec()),
      lineDecorations: const [],
      tabSize: 4,
      startVisibleColumn: 0,
      spaceWidth: 10,
      middotWidth: 10,
      wsmiddotWidth: 10,
      stopRenderingLineAfter: limit,
      renderWhitespace: mode,
      renderControlCharacters: false,
      fontLigatures: false,
      selectionsOnLine: null,
      textDirection: null,
      verticalScrollbarSize: 14,
    );
    final offsets = input.findWhitespace(mode, selected: selected);
    expect(offsets.toSet(), hasLength(offsets.length), reason: 'drawn twice');
    for (final offset in offsets) {
      units[offset] = 0x78;
    }
    return String.fromCharCodes(units);
  }

  group('a sign is', () {
    test('at each space and tab, and at no other blank', () {
      expect(mark(' a\tb\u00a0c\u3000 ', .all), 'xaxb\u00a0c\u3000x');
      expect(mark(' a\tb ', .none), ' a\tb ');
    });

    test('not in the indentation that a wrapped line only shows', () {
      for (final mode in const <RenderWhitespace>[.all, .boundary, .trailing]) {
        expect(mark('      ', mode, indent: 4), '    xx');
      }
      expect(
        mark('    a b', .selection, indent: 4, selected: [OffsetRange(0, 7)]),
        '    axb',
      );
    });

    test('not behind the limit for the length of a line', () {
      expect(mark('a b c', .all, limit: 3), 'axb c');
      expect(mark('a b c', .all, limit: 0), 'a b c');
      expect(mark('a    ', .trailing, limit: 3), 'axx  ');
    });

    test('with boundary not at a single space between two words', () {
      expect(mark(' a b  c\td ', .boundary), 'xa bxxcxdx');
      // Where the line goes on in the next one, it is such a space too.
      expect(mark('a b ', .boundary, isWrapped: true), 'a b ');
      expect(mark('a b  ', .boundary, isWrapped: true), 'a bxx');
      expect(mark('a b\t ', .boundary, isWrapped: true), 'a bxx');
      expect(mark('a b\t', .boundary, isWrapped: true), 'a bx');
      expect(mark(' ', .boundary, isWrapped: true), ' ');
      expect(mark('  ', .boundary, isWrapped: true), 'xx');
      expect(mark('\t ', .boundary, isWrapped: true), 'xx');
      // What is not shown does not count.
      expect(mark('a  b', .boundary, limit: 2), 'a  b');
    });

    test('with trailing at the end of the line of the text', () {
      expect(mark(' a b \t', .trailing), ' a bxx');
      expect(mark(' \t', .trailing), 'xx');
      expect(mark('a  ', .trailing, isWrapped: true), 'a  ');
    });

    test('with selection in each selected part', () {
      expect(
        mark(
          'a b c d ',
          .selection,
          selected: [OffsetRange(0, 2), OffsetRange(5, 100)],
        ),
        'axb cxdx',
      );
    });

    test('there once where selected parts overlap', () {
      expect(
        mark(
          ' a b c d ',
          .selection,
          selected: [OffsetRange(0, 5), OffsetRange(1, 3), OffsetRange(2, 7)],
        ),
        'xaxbxcxd ',
      );
    });
  });

  group('the selected parts', () {
    Map<int, List<OffsetRange>> find(
      List<Selection> selections, {
      int first = 1,
      int last = 5,
    }) {
      late Map<int, List<OffsetRange>> result;
      testViewModel(List.filled(5, 'a b c'), EditorOptions(), (
        viewModel,
        _,
        _,
      ) {
        final all = viewModel.viewLayout.getLinesViewportData();
        result = _Viewport(
          first,
          last,
          selections: selections,
          lines: all,
          whitespaces: const [],
          viewModel: viewModel,
        ).findSelectedParts();
      });
      return result;
    }

    final open = OffsetRange(0, kMaxSafeSmallInteger);

    test('are open where the selection goes on', () {
      expect(find([const Selection(2, 3, 4, 2)]), {
        2: [OffsetRange(2, kMaxSafeSmallInteger)],
        3: [open],
        4: [OffsetRange(0, 1)],
      });
      expect(find([const Selection(4, 2, 2, 3)]).keys, [2, 3, 4]);
    });

    test('are there only for lines in view and not for a cursor', () {
      expect(find([const Selection(1, 1, 5, 2)], first: 2, last: 3), {
        2: [open],
        3: [open],
      });
      expect(find([const Selection(3, 2, 3, 2)]), isEmpty);
      // Nothing of the last line
      expect(find([const Selection(1, 1, 2, 1)]).keys, [1]);
    });

    test('are in the order of the text', () {
      expect(
        find([
          const Selection(1, 3, 1, 4),
          const Selection(1, 1, 1, 2),
          const Selection(1, 5, 1, 6),
        ])[1],
        [OffsetRange(0, 1), OffsetRange(2, 3), OffsetRange(4, 5)],
      );
      expect(find([const Selection(1, 5, 1, 6), const Selection(1, 1, 1, 3)]), {
        1: [OffsetRange(0, 2), OffsetRange(4, 5)],
      });
    });
  });
}

/// It has other lines in view than the layout.
class _Viewport(
  @override final int startLineNumber,
  @override final int endLineNumber, {
  required super.selections,
  required super.lines,
  required super.whitespaces,
  required super.viewModel,
}) extends ViewportData;
