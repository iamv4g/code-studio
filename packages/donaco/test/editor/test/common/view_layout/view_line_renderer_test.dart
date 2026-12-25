// Upstream: src/vs/editor/test/common/viewLayout/viewLineRenderer.test.ts
import 'package:donaco/src/base/common/strings.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/core/ranges/offset_range.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:donaco/src/editor/common/view_layout/line_decorations.dart';
import 'package:donaco/src/editor/common/view_layout/view_line_html.dart';
import 'package:donaco/src/editor/common/view_layout/view_line_renderer.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../core/test_line_token.dart';
import 'view_line_renderer_snapshots.dart';

TestLineToken createPart(int endIndex, int foreground) =>
    TestLineToken(endIndex, TokenMetadata(foreground << kForegroundOffset));

RenderLineInput createInput({
  bool useMonospaceOptimizations = false,
  bool canUseHalfwidthRightwardsArrow = true,
  String lineContent = '',
  bool continuesWithWrappedLine = false,
  bool isBasicAscii = true,
  bool containsRtl = false,
  int fauxIndentLength = 0,
  IViewLineTokens lineTokens = const TestLineTokens([]),
  List<LineDecoration> lineDecorations = const [],
  int tabSize = 4,
  double startVisibleColumn = 0,
  double spaceWidth = 10,
  double middotWidth = 10,
  double wsmiddotWidth = 10,
  int stopRenderingLineAfter = -1,
  RenderWhitespace renderWhitespace = .none,
  bool renderControlCharacters = false,
  bool fontLigatures = false,
  List<OffsetRange>? selectionsOnLine,
  EditorTextDirection? textDirection,
  double verticalScrollbarSize = 14,
  bool renderNewLineWhenEmpty = false,
  bool useTwoCellFullwidthCharacters = false,
}) => RenderLineInput(
  useMonospaceOptimizations: useMonospaceOptimizations,
  canUseHalfwidthRightwardsArrow: canUseHalfwidthRightwardsArrow,
  lineContent: lineContent,
  continuesWithWrappedLine: continuesWithWrappedLine,
  isBasicAscii: isBasicAscii,
  containsRtl: containsRtl,
  fauxIndentLength: fauxIndentLength,
  lineTokens: lineTokens,
  lineDecorations: lineDecorations,
  tabSize: tabSize,
  startVisibleColumn: startVisibleColumn,
  spaceWidth: spaceWidth,
  middotWidth: middotWidth,
  wsmiddotWidth: wsmiddotWidth,
  stopRenderingLineAfter: stopRenderingLineAfter,
  renderWhitespace: renderWhitespace,
  renderControlCharacters: renderControlCharacters,
  fontLigatures: fontLigatures,
  selectionsOnLine: selectionsOnLine,
  textDirection: textDirection,
  verticalScrollbarSize: verticalScrollbarSize,
  renderNewLineWhenEmpty: renderNewLineWhenEmpty,
  useTwoCellFullwidthCharacters: useTwoCellFullwidthCharacters,
);

/// The HTML of [line] without the element around all others.
String innerHtml(RenderedLine line) {
  final html = line.toHtml();
  expect(html, startsWith('<span>'));
  expect(html, endsWith('</span>'));
  return html.substring('<span>'.length, html.length - '</span>'.length);
}

/// Compares [line] with what upstream has stored for the test [name].
void expectSnapshot(RenderedLine line, String name, {bool isWhole = false}) {
  final (html, mapping) = kRenderedLines[name]!;
  expect(isWhole ? line.toHtml() : innerHtml(line), html);
  if (mapping != null) {
    expect(line.characterMapping.inflate(), mapping);
  }
}

/// Checks the part, the offset in it and the horizontal offset of each
/// character, and the way back.
void expectMapping(CharacterMapping actual, List<(int, int, int)> expected) {
  expect(actual.inflate(), expected);
  for (final (i, (partIndex, charIndex, horizontalOffset))
      in expected.indexed) {
    final position = PartPosition(partIndex, charIndex);
    expect(actual.getPartPosition(i + 1), position);
    var partLength = charIndex + 1;
    for (final (nextPartIndex, nextCharIndex, _) in expected.skip(i + 1)) {
      if (nextPartIndex != partIndex) {
        break;
      }
      partLength = nextCharIndex + 1;
    }
    expect(actual.getColumn(position, partLength), i + 1);
    expect(actual.getHorizontalOffset(i + 1), horizontalOffset);
  }
}

void expectParts(
  String lineContent,
  List<TestLineToken> parts,
  String expected,
  List<(int, int, int)> mapping,
) {
  final line = createInput(
    lineContent: lineContent,
    isBasicAscii: isBasicAscii(lineContent),
    lineTokens: TestLineTokens(parts),
    spaceWidth: 0,
    middotWidth: 0,
    wsmiddotWidth: 0,
  ).render();
  expect(innerHtml(line), expected);
  expectMapping(line.characterMapping, mapping);
}

void expectReplaced(String lineContent, String expected, List<int> offsets) =>
    expectParts(
      lineContent,
      [TestLineToken(lineContent.length, const TokenMetadata(0))],
      '<span class="mtk0">$expected</span>',
      [for (final offset in offsets) (0, offset, offset)],
    );

void expectSplit(
  String lineContent,
  List<String> expected, {
  bool fontLigatures = false,
}) => expect(
  innerHtml(
    createInput(
      lineContent: lineContent,
      lineTokens: TestLineTokens([createPart(lineContent.length, 1)]),
      fontLigatures: fontLigatures,
    ).render(),
  ),
  [
    for (final part in expected)
      '<span class="mtk1">${part.replaceAll(' ', '\u00a0')}</span>',
  ].join(),
);

/// Checks the column of each offset in each part, up to its end.
void expectColumns(
  String lineContent,
  int tabSize,
  List<TestLineToken> parts,
  List<List<int>> expected,
) {
  final CharacterMapping mapping = createInput(
    lineContent: lineContent,
    tabSize: tabSize,
    lineTokens: TestLineTokens(parts),
  ).render().characterMapping;
  for (final (partIndex, columns) in expected.indexed) {
    expect([
      for (var offset = 0; offset < columns.length; offset++)
        mapping.getColumn(PartPosition(partIndex, offset), columns.length - 1),
    ], columns);
  }
}

void main() {
  group('renderViewLine', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('replaces spaces', () {
      expectReplaced(' ', '\u00a0', [0, 1]);
      expectReplaced('  ', '\u00a0\u00a0', [0, 1, 2]);
      expectReplaced('a  b', 'a\u00a0\u00a0b', [0, 1, 2, 3, 4]);
    });

    test('escapes HTML markup', () {
      expectReplaced('a<b', 'a&lt;b', [0, 1, 2, 3]);
      expectReplaced('a>b', 'a&gt;b', [0, 1, 2, 3]);
      expectReplaced('a&b', 'a&amp;b', [0, 1, 2, 3]);
    });

    test('replaces some bad characters', () {
      expectReplaced('a\u0000b', 'a&#00;b', [0, 1, 2, 3]);
      expectReplaced('a\ufeffb', 'a\ufffdb', [0, 1, 2, 3]);
      expectReplaced('a\u2028b', 'a\ufffdb', [0, 1, 2, 3]);
    });

    test('handles tabs', () {
      expectReplaced('\t', '\u00a0\u00a0\u00a0\u00a0', [0, 4]);
      expectReplaced('x\t', 'x\u00a0\u00a0\u00a0', [0, 1, 4]);
      expectReplaced('xx\t', 'xx\u00a0\u00a0', [0, 1, 2, 4]);
      expectReplaced('xxx\t', 'xxx\u00a0', [0, 1, 2, 3, 4]);
      expectReplaced('xxxx\t', 'xxxx\u00a0\u00a0\u00a0\u00a0', [
        0,
        1,
        2,
        3,
        4,
        8,
      ]);
    });

    test('empty line', () {
      expectParts('', [], '<span></span>', []);
    });

    test('uses part type', () {
      for (final color in [10, 20, 30]) {
        expectParts(
          'x',
          [createPart(1, color)],
          '<span class="mtk$color">x</span>',
          const [(0, 0, 0), (0, 1, 1)],
        );
      }
    });

    test('two parts', () {
      expectParts(
        'xy',
        [createPart(1, 1), createPart(2, 2)],
        '<span class="mtk1">x</span><span class="mtk2">y</span>',
        const [(0, 0, 0), (1, 0, 1), (1, 1, 2)],
      );
      expectParts(
        'xyz',
        [createPart(1, 1), createPart(3, 2)],
        '<span class="mtk1">x</span><span class="mtk2">yz</span>',
        const [(0, 0, 0), (1, 0, 1), (1, 1, 2), (1, 2, 3)],
      );
      expectParts(
        'xyz',
        [createPart(2, 1), createPart(3, 2)],
        '<span class="mtk1">xy</span><span class="mtk2">z</span>',
        const [(0, 0, 0), (0, 1, 1), (1, 0, 2), (1, 1, 3)],
      );
    });

    // overflow
    test('overflow', () {
      final actual = createInput(
        lineContent: 'Hello world!',
        lineTokens: TestLineTokens([
          createPart(1, 0),
          createPart(2, 1),
          createPart(3, 2),
          createPart(4, 3),
          createPart(5, 4),
          createPart(6, 5),
          createPart(7, 6),
          createPart(8, 7),
          createPart(9, 8),
          createPart(10, 9),
          createPart(11, 10),
          createPart(12, 11),
        ]),
        stopRenderingLineAfter: 6,
        renderWhitespace: .boundary,
      ).render();
      expectSnapshot(actual, 'renderViewLine overflow');
    });

    // typical line
    test('typical', () {
      final lineContent = '\t    export class Game { // http://test.com     ';
      final lineTokens = TestLineTokens([
        createPart(5, 1),
        createPart(11, 2),
        createPart(12, 3),
        createPart(17, 4),
        createPart(18, 5),
        createPart(22, 6),
        createPart(23, 7),
        createPart(24, 8),
        createPart(25, 9),
        createPart(28, 10),
        createPart(43, 11),
        createPart(48, 12),
      ]);
      final actual = createInput(
        lineContent: lineContent,
        lineTokens: lineTokens,
        renderWhitespace: .boundary,
      ).render();
      expectSnapshot(actual, 'renderViewLine typical');
    });

    // issue #2255: Weird line rendering part 1
    test('issue-2255-1', () {
      final lineContent =
          '\t\t\tcursorStyle:\t\t\t\t\t\t(prevOpts.cursorStyle !== newOpts.cursorStyle),';
      final lineTokens = TestLineTokens([
        createPart(3, 1), // 3 chars
        createPart(15, 2), // 12 chars
        createPart(21, 3), // 6 chars
        createPart(22, 4), // 1 char
        createPart(43, 5), // 21 chars
        createPart(45, 6), // 2 chars
        createPart(46, 7), // 1 char
        createPart(66, 8), // 20 chars
        createPart(67, 9), // 1 char
        createPart(68, 10), // 2 chars
      ]);
      final actual = createInput(
        lineContent: lineContent,
        lineTokens: lineTokens,
      ).render();
      expectSnapshot(actual, 'renderViewLine issue-2255-1');
    });

    // issue #2255: Weird line rendering part 2
    test('issue-2255-2', () {
      final lineContent =
          ' \t\t\tcursorStyle:\t\t\t\t\t\t(prevOpts.cursorStyle !== newOpts.cursorStyle),';

      final lineTokens = TestLineTokens([
        createPart(4, 1), // 4 chars
        createPart(16, 2), // 12 chars
        createPart(22, 3), // 6 chars
        createPart(23, 4), // 1 char
        createPart(44, 5), // 21 chars
        createPart(46, 6), // 2 chars
        createPart(47, 7), // 1 char
        createPart(67, 8), // 20 chars
        createPart(68, 9), // 1 char
        createPart(69, 10), // 2 chars
      ]);
      final actual = createInput(
        lineContent: lineContent,
        lineTokens: lineTokens,
      ).render();
      expectSnapshot(actual, 'renderViewLine issue-2255-2');
    });

    // issue #91178: after decoration type shown before cursor
    test('issue-91178', () {
      final lineContent = '//just a comment';
      final lineTokens = TestLineTokens([createPart(16, 1)]);
      final actual = createInput(
        useMonospaceOptimizations: true,
        canUseHalfwidthRightwardsArrow: false,
        lineContent: lineContent,
        lineTokens: lineTokens,
        lineDecorations: [
          const LineDecoration(13, 13, 'dec1', .after),
          const LineDecoration(13, 13, 'dec2', .before),
        ],
      ).render();
      expectSnapshot(actual, 'renderViewLine issue-91178');
    });

    // issue microsoft/monaco-editor#280: Improved source code rendering for RTL languages
    test('monaco-280', () {
      final lineContent =
          'var קודמות = "מיותר קודמות צ\'ט של, אם לשון העברית שינויים ויש, אם";';
      final lineTokens = TestLineTokens([
        createPart(3, 6),
        createPart(13, 1),
        createPart(66, 20),
        createPart(67, 1),
      ]);
      final actual = createInput(
        lineContent: lineContent,
        isBasicAscii: false,
        containsRtl: true,
        lineTokens: lineTokens,
      ).render();
      expectSnapshot(actual, 'renderViewLine monaco-280');
    });

    // issue #137036: Issue in RTL languages in recent versions
    test('issue-137036', () {
      final lineContent = '<option value="العربية">العربية</option>';
      final lineTokens = TestLineTokens([
        createPart(1, 2),
        createPart(7, 3),
        createPart(8, 4),
        createPart(13, 5),
        createPart(14, 4),
        createPart(23, 6),
        createPart(24, 2),
        createPart(31, 4),
        createPart(33, 2),
        createPart(39, 3),
        createPart(40, 2),
      ]);
      final actual = createInput(
        lineContent: lineContent,
        isBasicAscii: false,
        containsRtl: true,
        lineTokens: lineTokens,
      ).render();
      expectSnapshot(actual, 'renderViewLine issue-137036');
    });

    // issue #99589: Rendering whitespace influences bidi layout
    test('issue-99589', () {
      final lineContent = '    ["🖨️ چاپ فاکتور","🎨 تنظیمات"]';
      final lineTokens = TestLineTokens([
        createPart(5, 2),
        createPart(21, 3),
        createPart(22, 2),
        createPart(34, 3),
        createPart(35, 2),
      ]);
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: lineContent,
        isBasicAscii: false,
        containsRtl: true,
        lineTokens: lineTokens,
        renderWhitespace: .all,
      ).render();
      expectSnapshot(actual, 'renderViewLine issue-99589');
    });

    // issue #260239: HTML containing bidirectional text is rendered incorrectly
    test('issue-260239', () {
      // Simulating HTML like: <p class="myclass" title="العربي">نشاط التدويل!</p>
      // The line contains both LTR (class="myclass") and RTL (title="العربي") attribute values
      final lineContent = '<p class="myclass" title="العربي">نشاط التدويل!</p>';
      final lineTokens = TestLineTokens([
        createPart(1, 1), // <
        createPart(2, 2), // p
        createPart(3, 3), // (space)
        createPart(8, 4), // class
        createPart(9, 5), // =
        createPart(10, 6), // "
        createPart(17, 7), // myclass
        createPart(18, 6), // "
        createPart(19, 3), // (space)
        createPart(24, 4), // title
        createPart(25, 5), // =
        createPart(26, 6), // "
        createPart(
          32,
          8,
        ), // العربي (RTL text) - 6 Arabic characters from position 26-31
        createPart(33, 6), // " - closing quote at position 32
        createPart(34, 1), // >
        createPart(
          47,
          9,
        ), // نشاط التدويل! (RTL text) - 13 characters from position 34-46
        createPart(48, 1), // <
        createPart(49, 2), // /
        createPart(50, 2), // p
        createPart(51, 1), // >
      ]);
      final actual = createInput(
        lineContent: lineContent,
        isBasicAscii: false,
        containsRtl: true,
        lineTokens: lineTokens,
      ).render();

      expectSnapshot(actual, 'renderViewLine issue-260239');
    });

    // issue #274604: Mixed LTR and RTL in a single token
    test('issue-274604', () {
      final lineContent = 'test.com##a:-abp-contains(إ)';
      final lineTokens = TestLineTokens([createPart(lineContent.length, 1)]);
      final actual = createInput(
        lineContent: lineContent,
        isBasicAscii: false,
        containsRtl: true,
        lineTokens: lineTokens,
      ).render();
      expectSnapshot(actual, 'renderViewLine issue-274604');
    });

    // issue #277693: Mixed LTR and RTL in a single token with template literal
    test('issue-277693', () {
      final lineContent = 'نام کاربر: \${user.firstName}';
      final lineTokens = TestLineTokens([
        createPart(9, 1), // نام کاربر (RTL string content)
        createPart(11, 1), // : (space)
        createPart(13, 2), // \${ (template expression punctuation)
        createPart(17, 3), // user (variable)
        createPart(18, 4), // . (punctuation)
        createPart(27, 3), // firstName (property)
        createPart(28, 2), // } (template expression punctuation)
      ]);
      final actual = createInput(
        lineContent: lineContent,
        isBasicAscii: false,
        containsRtl: true,
        lineTokens: lineTokens,
      ).render();
      expectSnapshot(actual, 'renderViewLine issue-277693');
    });

    // issue #6885: Splits large tokens
    test('issue-6885', () {
      const first = 'This is just a long line that contains very intere';
      const second = 'sting text. This is just a long line that contains';
      expectSplit(first.substring(0, 49), [first.substring(0, 49)]);
      expectSplit(first, [first]);
      expectSplit('${first}s', [first, 's']);
      expectSplit('$first${second.substring(0, 49)}', [
        first,
        second.substring(0, 49),
      ]);
      expectSplit('$first$second', [first, second]);
      expectSplit('$first$second ', [first, second, ' ']);
    });

    // issue #21476: Does not split large tokens when ligatures are on
    test('issue-21476', () {
      const parts = [
        'This is just a long line that contains very ',
        'interesting text. This is just a long line that ',
        'contains ',
      ];
      expectSplit(parts.join(), parts, fontLigatures: true);
    });

    // issue #20624: Unaligned surrogate pairs are corrupted at multiples of 50 columns
    test('issue-20624', () {
      final lineContent =
          'a𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷𠮷';
      final lineTokens = TestLineTokens([createPart(lineContent.length, 1)]);
      final actual = createInput(
        lineContent: lineContent,
        isBasicAscii: false,
        lineTokens: lineTokens,
      ).render();
      expectSnapshot(actual, 'renderViewLine issue-20624');
    });

    // issue #6885: Does not split large tokens in RTL text
    test('issue-6885-rtl', () {
      final lineContent =
          'את גרמנית בהתייחסות שמו, שנתי המשפט אל חפש, אם כתב אחרים ולחבר. של התוכן אודות בויקיפדיה כלל, של עזרה כימיה היא. על עמוד יוצרים מיתולוגיה סדר, אם שכל שתפו לעברית שינויים, אם שאלות אנגלית עזה. שמות בקלות מה סדר.';
      final lineTokens = TestLineTokens([createPart(lineContent.length, 1)]);
      final actual = createInput(
        lineContent: lineContent,
        isBasicAscii: false,
        containsRtl: true,
        lineTokens: lineTokens,
      ).render();
      expectSnapshot(actual, 'renderViewLine issue-6885-rtl', isWhole: true);
    });

    // issue #95685: Uses unicode replacement character for Paragraph Separator
    test('issue-95685', () {
      final lineContent = 'var ftext = [\u2029"Und", "dann", "eines"];';
      final lineTokens = TestLineTokens([createPart(lineContent.length, 1)]);
      final actual = createInput(
        lineContent: lineContent,
        isBasicAscii: false,
        lineTokens: lineTokens,
      ).render();
      expectSnapshot(actual, 'renderViewLine issue-95685');
    });

    // issue #19673: Monokai Theme bad-highlighting in line wrap
    test('issue-19673', () {
      final lineContent = '    MongoCallback<string>): void {';
      final lineTokens = TestLineTokens([
        createPart(17, 1),
        createPart(18, 2),
        createPart(24, 3),
        createPart(26, 4),
        createPart(27, 5),
        createPart(28, 6),
        createPart(32, 7),
        createPart(34, 8),
      ]);
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: lineContent,
        fauxIndentLength: 4,
        lineTokens: lineTokens,
      ).render();
      expectSnapshot(actual, 'renderViewLine issue-19673');
    });
  });

  group('renderViewLine2', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    // issue #18616: Inline decorations ending at the text length are no longer rendered
    test('issue-18616', () {
      final lineContent = 'https://microsoft.com';
      final actual = createInput(
        lineContent: lineContent,
        lineTokens: TestLineTokens([createPart(21, 3)]),
        lineDecorations: [const LineDecoration(1, 22, 'link', .regular)],
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-18616');
    });

    // issue #19207: Link in Monokai is not rendered correctly
    test('issue-19207', () {
      final lineContent =
          '\'let url = `http://***/_api/web/lists/GetByTitle(\\\'Teambuildingaanvragen\\\')/items`;\'';
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: lineContent,
        lineTokens: TestLineTokens([
          createPart(49, 6),
          createPart(51, 4),
          createPart(72, 6),
          createPart(74, 4),
          createPart(84, 6),
        ]),
        lineDecorations: [
          const LineDecoration(13, 51, 'detected-link', .regular),
        ],
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-19207');
    });

    // createLineParts simple
    test('simple', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: 'Hello world!',
        lineTokens: TestLineTokens([createPart(12, 1)]),
        fauxIndentLength: 0,
        renderWhitespace: .none,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 simple');
    });

    // createLineParts simple two tokens
    test('two-tokens', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: 'Hello world!',
        lineTokens: TestLineTokens([createPart(6, 1), createPart(12, 2)]),
        fauxIndentLength: 0,
        renderWhitespace: .none,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 two-tokens');
    });

    // createLineParts render whitespace - 4 leading spaces
    test('ws-4-leading', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: '    Hello world!    ',
        lineTokens: TestLineTokens([
          createPart(4, 1),
          createPart(6, 2),
          createPart(20, 3),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .boundary,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-4-leading');
    });

    // createLineParts render whitespace - 8 leading spaces
    test('ws-8-leading', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: '        Hello world!        ',
        lineTokens: TestLineTokens([
          createPart(8, 1),
          createPart(10, 2),
          createPart(28, 3),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .boundary,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-8-leading');
    });

    // createLineParts render whitespace - 2 leading tabs
    test('ws-2-tabs', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: '\t\tHello world!\t',
        lineTokens: TestLineTokens([
          createPart(2, 1),
          createPart(4, 2),
          createPart(15, 3),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .boundary,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-2-tabs');
    });

    // createLineParts render whitespace - mixed leading spaces and tabs
    test('ws-mixed', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: '  \t\t  Hello world! \t  \t   \t    ',
        lineTokens: TestLineTokens([
          createPart(6, 1),
          createPart(8, 2),
          createPart(31, 3),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .boundary,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-mixed');
    });

    // createLineParts render whitespace skips faux indent
    test('ws-faux-indent', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: '\t\t  Hello world! \t  \t   \t    ',
        lineTokens: TestLineTokens([
          createPart(4, 1),
          createPart(6, 2),
          createPart(29, 3),
        ]),
        fauxIndentLength: 2,
        renderWhitespace: .boundary,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-faux-indent');
    });

    // createLineParts does not emit width for monospace fonts
    test('ws-monospace', () {
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: '\t\t  Hello world! \t  \t   \t    ',
        lineTokens: TestLineTokens([
          createPart(4, 1),
          createPart(6, 2),
          createPart(29, 3),
        ]),
        fauxIndentLength: 2,
        renderWhitespace: .boundary,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-monospace');
    });

    // createLineParts render whitespace in middle but not for one space
    test('ws-middle', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: 'it  it it  it',
        lineTokens: TestLineTokens([
          createPart(6, 1),
          createPart(7, 2),
          createPart(13, 3),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .boundary,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-middle');
    });

    // createLineParts render whitespace for all in middle
    test('ws-all-middle', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: ' Hello world!\t',
        lineTokens: TestLineTokens([
          createPart(4, 0),
          createPart(6, 1),
          createPart(14, 2),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .all,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-all-middle');
    });

    // createLineParts render whitespace for selection with no selections
    test('ws-sel-none', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: ' Hello world!\t',
        lineTokens: TestLineTokens([
          createPart(4, 0),
          createPart(6, 1),
          createPart(14, 2),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .selection,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-sel-none');
    });

    // createLineParts render whitespace for selection with whole line selection
    test('ws-sel-whole', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: ' Hello world!\t',
        lineTokens: TestLineTokens([
          createPart(4, 0),
          createPart(6, 1),
          createPart(14, 2),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .selection,
        selectionsOnLine: [OffsetRange(0, 14)],
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-sel-whole');
    });

    // createLineParts render whitespace for selection with selection spanning part of whitespace
    test('ws-sel-partial', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: ' Hello world!\t',
        lineTokens: TestLineTokens([
          createPart(4, 0),
          createPart(6, 1),
          createPart(14, 2),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .selection,
        selectionsOnLine: [OffsetRange(0, 5)],
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-sel-partial');
    });

    // createLineParts render whitespace for selection with multiple selections
    test('ws-sel-multiple', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: ' Hello world!\t',
        lineTokens: TestLineTokens([
          createPart(4, 0),
          createPart(6, 1),
          createPart(14, 2),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .selection,
        selectionsOnLine: [OffsetRange(0, 5), OffsetRange(9, 14)],
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-sel-multiple');
    });

    // createLineParts render whitespace for selection with multiple, initially unsorted selections
    test('ws-sel-unsorted', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: ' Hello world!\t',
        lineTokens: TestLineTokens([
          createPart(4, 0),
          createPart(6, 1),
          createPart(14, 2),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .selection,
        selectionsOnLine: [OffsetRange(9, 14), OffsetRange(0, 5)],
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-sel-unsorted');
    });

    // createLineParts render whitespace for selection with selections next to each other
    test('ws-sel-adjacent', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: ' * S',
        lineTokens: TestLineTokens([createPart(4, 0)]),
        fauxIndentLength: 0,
        renderWhitespace: .selection,
        selectionsOnLine: [
          OffsetRange(0, 1),
          OffsetRange(1, 2),
          OffsetRange(2, 3),
        ],
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-sel-adjacent');
    });

    // createLineParts render whitespace for trailing with leading, inner, and without trailing whitespace
    test('ws-trail-no-trail', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: ' Hello world!',
        lineTokens: TestLineTokens([
          createPart(4, 0),
          createPart(6, 1),
          createPart(14, 2),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .trailing,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-trail-no-trail');
    });

    // createLineParts render whitespace for trailing with leading, inner, and trailing whitespace
    test('ws-trail-with-trail', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: ' Hello world! \t',
        lineTokens: TestLineTokens([
          createPart(4, 0),
          createPart(6, 1),
          createPart(15, 2),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .trailing,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-trail-with-trail');
    });

    // createLineParts render whitespace for trailing with 8 leading and 8 trailing whitespaces
    test('ws-trail-8-8', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: '        Hello world!        ',
        lineTokens: TestLineTokens([
          createPart(8, 1),
          createPart(10, 2),
          createPart(28, 3),
        ]),
        fauxIndentLength: 0,
        renderWhitespace: .trailing,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-trail-8-8');
    });

    // createLineParts render whitespace for trailing with line containing only whitespaces
    test('ws-trail-only', () {
      final actual = createInput(
        useMonospaceOptimizations: false,
        lineContent: ' \t ',
        lineTokens: TestLineTokens([createPart(2, 0), createPart(3, 1)]),
        fauxIndentLength: 0,
        renderWhitespace: .trailing,
        selectionsOnLine: null,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 ws-trail-only');
    });

    // createLineParts can handle unsorted inline decorations
    test('unsorted-deco', () {
      final actual = createInput(
        lineContent: 'Hello world',
        lineTokens: TestLineTokens([createPart(11, 0)]),
        lineDecorations: [
          const LineDecoration(5, 7, 'a', .regular),
          const LineDecoration(1, 3, 'b', .regular),
          const LineDecoration(2, 8, 'c', .regular),
        ],
      ).render();

      // 01234567890
      // Hello world
      // ----aa-----
      // bb---------
      // -cccccc----
      expectSnapshot(actual, 'renderViewLine2 unsorted-deco');
    });

    // issue #11485: Visible whitespace conflicts with before decorator attachment
    test('issue-11485', () {
      final lineContent = '\tbla';

      final actual = createInput(
        lineContent: lineContent,
        lineTokens: TestLineTokens([createPart(4, 3)]),
        lineDecorations: [const LineDecoration(1, 2, 'before', .before)],
        renderWhitespace: .all,
        fontLigatures: true,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-11485');
    });

    // issue #32436: Non-monospace font + visible whitespace + After decorator causes line to "jump"
    test('issue-32436', () {
      final lineContent = '\tbla';

      final actual = createInput(
        lineContent: lineContent,
        lineTokens: TestLineTokens([createPart(4, 3)]),
        lineDecorations: [const LineDecoration(2, 3, 'before', .before)],
        renderWhitespace: .all,
        fontLigatures: true,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-32436');
    });

    // issue #30133: Empty lines don't render inline decorations
    test('issue-30133', () {
      final lineContent = '';

      final actual = createInput(
        lineContent: lineContent,
        lineTokens: TestLineTokens([createPart(0, 3)]),
        lineDecorations: [const LineDecoration(1, 2, 'before', .before)],
        renderWhitespace: .all,
        fontLigatures: true,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-30133');
    });

    // issue #37208: Collapsing bullet point containing emoji in Markdown document results in [??] character
    test('issue-37208', () {
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: '  1. 🙏',
        isBasicAscii: false,
        lineTokens: TestLineTokens([createPart(7, 3)]),
        lineDecorations: [const LineDecoration(7, 8, 'inline-folded', .after)],
        tabSize: 2,
        stopRenderingLineAfter: 10000,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-37208');
    });

    // issue #37401 #40127: Allow both before and after decorations on empty line
    test('issue-37401', () {
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: '',
        lineTokens: TestLineTokens([createPart(0, 3)]),
        lineDecorations: [
          const LineDecoration(1, 1, 'before', .before),
          const LineDecoration(1, 1, 'after', .after),
        ],
        tabSize: 2,
        stopRenderingLineAfter: 10000,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-37401');
    });

    // issue #118759: enable multiple text editor decorations in empty lines
    test('issue-118759', () {
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: '',
        lineTokens: TestLineTokens([createPart(0, 3)]),
        lineDecorations: [
          const LineDecoration(1, 1, 'after1', .after),
          const LineDecoration(1, 1, 'after2', .after),
          const LineDecoration(1, 1, 'before1', .before),
          const LineDecoration(1, 1, 'before2', .before),
        ],
        tabSize: 2,
        stopRenderingLineAfter: 10000,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-118759');
    });

    // issue #38935: GitLens end-of-line blame no longer rendering
    test('issue-38935', () {
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: '\t}',
        lineTokens: TestLineTokens([createPart(2, 3)]),
        lineDecorations: [
          const LineDecoration(
            3,
            3,
            'ced-TextEditorDecorationType2-5e9b9b3f-3 ced-TextEditorDecorationType2-3',
            .before,
          ),
          const LineDecoration(
            3,
            3,
            'ced-TextEditorDecorationType2-5e9b9b3f-4 ced-TextEditorDecorationType2-4',
            .after,
          ),
        ],
        stopRenderingLineAfter: 10000,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-38935');
    });

    // issue #136622: Inline decorations are not rendering on non-ASCII lines when renderControlCharacters is on
    test('issue-136622', () {
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: 'some text £',
        isBasicAscii: false,
        lineTokens: TestLineTokens([createPart(11, 3)]),
        lineDecorations: [
          const LineDecoration(5, 5, 'inlineDec1', .after),
          const LineDecoration(6, 6, 'inlineDec2', .before),
        ],
        stopRenderingLineAfter: 10000,
        renderControlCharacters: true,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-136622');
    });

    // issue #22832: Consider fullwidth characters when rendering tabs
    test('issue-22832-1', () {
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: 'asd = "擦"\t\t#asd',
        isBasicAscii: false,
        lineTokens: TestLineTokens([createPart(15, 3)]),
        stopRenderingLineAfter: 10000,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-22832-1');
    });

    // issue #22832: Consider fullwidth characters when rendering tabs (render whitespace)
    test('issue-22832-2', () {
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: 'asd = "擦"\t\t#asd',
        isBasicAscii: false,
        lineTokens: TestLineTokens([createPart(15, 3)]),
        stopRenderingLineAfter: 10000,
        renderWhitespace: .all,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-22832-2');
    });

    // issue #22352: COMBINING ACUTE ACCENT (U+0301)
    test('issue-22352-1', () {
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: '12345689012345678901234568901234567890123456890abába',
        isBasicAscii: false,
        lineTokens: TestLineTokens([createPart(53, 3)]),
        stopRenderingLineAfter: 10000,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-22352-1');
    });

    // issue #22352: Partially Broken Complex Script Rendering of Tamil
    test('issue-22352-2', () {
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: ' JoyShareல் பின்தொடர்ந்து, விடீயோ, ஜோக்குகள், அனிமேசன், நகைச்சுவை படங்கள் மற்றும் செய்திகளை பெறுவீர்',
        isBasicAscii: false,
        lineTokens: TestLineTokens([createPart(100, 3)]),
        stopRenderingLineAfter: 10000,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-22352-2');
    });

    // issue #42700: Hindi characters are not being rendered properly
    test('issue-42700', () {
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent: ' वो ऐसा क्या है जो हमारे अंदर भी है और बाहर भी है। जिसकी वजह से हम सब हैं। जिसने इस सृष्टि की रचना की है।',
        isBasicAscii: false,
        lineTokens: TestLineTokens([createPart(105, 3)]),
        stopRenderingLineAfter: 10000,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-42700');
    });

    // issue #38123: editor.renderWhitespace: "boundary" renders whitespace at line wrap point when line is wrapped
    test('issue-38123', () {
      final actual = createInput(
        useMonospaceOptimizations: true,
        lineContent:
            'This is a long line which never uses more than two spaces. ',
        continuesWithWrappedLine: true,
        lineTokens: TestLineTokens([createPart(59, 3)]),
        stopRenderingLineAfter: 10000,
        renderWhitespace: .boundary,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-38123');
    });

    // issue #33525: Long line with ligatures takes a long time to paint decorations
    test('issue-33525-1', () {
      final actual = createInput(
        canUseHalfwidthRightwardsArrow: false,
        lineContent: 'append data to append data to append data to append data to append data to append data to append data to append data to append data to append data to append data to append data to append data to',
        lineTokens: TestLineTokens([createPart(194, 3)]),
        stopRenderingLineAfter: 10000,
        fontLigatures: true,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-33525-1');
    });

    // issue #33525: Long line with ligatures takes a long time to paint decorations - not possible
    test('issue-33525-2', () {
      final actual = createInput(
        canUseHalfwidthRightwardsArrow: false,
        lineContent: 'appenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatatoappenddatato',
        lineTokens: TestLineTokens([createPart(194, 3)]),
        stopRenderingLineAfter: 10000,
        fontLigatures: true,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-33525-2');
    });

    // issue #91936: Semantic token color highlighting fails on line with selected text
    test('issue-91936', () {
      final actual = createInput(
        lineContent: '                    else if (\$s = 08) then \'\\b\'',
        lineTokens: TestLineTokens([
          createPart(20, 1),
          createPart(24, 15),
          createPart(25, 1),
          createPart(27, 15),
          createPart(28, 1),
          createPart(29, 1),
          createPart(29, 1),
          createPart(31, 16),
          createPart(32, 1),
          createPart(33, 1),
          createPart(34, 1),
          createPart(36, 6),
          createPart(36, 1),
          createPart(37, 1),
          createPart(38, 1),
          createPart(42, 15),
          createPart(43, 1),
          createPart(47, 11),
        ]),
        stopRenderingLineAfter: 10000,
        renderWhitespace: .selection,
        selectionsOnLine: [OffsetRange(0, 47)],
        middotWidth: 11,
        wsmiddotWidth: 11,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-91936');
    });

    // issue #119416: Delete Control Character (U+007F / &#127;) displayed as space
    test('issue-119416', () {
      final actual = createInput(
        canUseHalfwidthRightwardsArrow: false,
        lineContent: '[\u007f] [\u0000]',
        lineTokens: TestLineTokens([createPart(7, 3)]),
        stopRenderingLineAfter: 10000,
        renderControlCharacters: true,
        fontLigatures: true,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-119416');
    });

    // issue #116939: Important control characters aren't rendered
    test('issue-116939', () {
      final actual = createInput(
        canUseHalfwidthRightwardsArrow: false,
        lineContent: 'transferBalance(5678,\u202e6776,4321\u202c,"USD");',
        isBasicAscii: false,
        lineTokens: TestLineTokens([createPart(42, 3)]),
        stopRenderingLineAfter: 10000,
        renderControlCharacters: true,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-116939');
    });

    // issue #124038: Multiple end-of-line text decorations get merged
    test('issue-124038', () {
      final actual = createInput(
        useMonospaceOptimizations: true,
        canUseHalfwidthRightwardsArrow: false,
        lineContent: '    if',
        lineTokens: TestLineTokens([createPart(4, 1), createPart(6, 2)]),
        lineDecorations: [
          const LineDecoration(
            7,
            7,
            'ced-1-TextEditorDecorationType2-17c14d98-3 ced-1-TextEditorDecorationType2-3',
            .before,
          ),
          const LineDecoration(
            7,
            7,
            'ced-1-TextEditorDecorationType2-17c14d98-4 ced-1-TextEditorDecorationType2-4',
            .after,
          ),
          const LineDecoration(7, 7, 'ced-ghost-text-1-4', .after),
        ],
        stopRenderingLineAfter: 10000,
        renderWhitespace: .all,
      ).render();
      expectSnapshot(actual, 'renderViewLine2 issue-124038');
    });

    test('getColumnOfLinePartOffset 1 - simple text', () {
      expectColumns(
        'hello world',
        4,
        [createPart(11, 1)],
        const [
          [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
        ],
      );
    });

    test('getColumnOfLinePartOffset 2 - regular JS', () {
      expectColumns(
        'var x = 3;',
        4,
        [
          createPart(3, 1),
          createPart(4, 2),
          createPart(5, 3),
          createPart(8, 4),
          createPart(9, 5),
          createPart(10, 6),
        ],
        const [
          [1, 2, 3, 4],
          [4, 5],
          [5, 6],
          [6, 7, 8, 9],
          [9, 10],
          [10, 11],
        ],
      );
    });

    test('getColumnOfLinePartOffset 3 - tab with tab size 6', () {
      expectColumns(
        '\t',
        6,
        [createPart(1, 1)],
        const [
          [1, 1, 1, 1, 2, 2, 2],
        ],
      );
    });

    test('getColumnOfLinePartOffset 4 - once indented line, tab size 4', () {
      expectColumns(
        '\tfunction',
        4,
        [createPart(1, 1), createPart(9, 2)],
        const [
          [1, 1, 1, 2, 2],
          [2, 3, 4, 5, 6, 7, 8, 9, 10],
        ],
      );
    });

    test('getColumnOfLinePartOffset 5 - twice indented line, tab size 4', () {
      expectColumns(
        '\t\tfunction',
        4,
        [createPart(2, 1), createPart(10, 2)],
        const [
          [1, 1, 1, 2, 2, 2, 2, 3, 3],
          [3, 4, 5, 6, 7, 8, 9, 10, 11],
        ],
      );
    });
  });

  group('renderViewLine - useTwoCellFullwidthCharacters', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    /// A character that is centered in two character cells.
    String cell(String text, {String className = 'mtk1', int width = 20}) =>
        '<span style="width:${width}px" class="$className mtkfullwidth">$text</span>';
    String part(String text, {String className = 'mtk1'}) =>
        '<span class="$className">$text</span>';

    List<String> render(
      String lineContent, {
      IViewLineTokens? lineTokens,
      List<LineDecoration> lineDecorations = const [],
      bool useTwoCells = true,
      bool useMonospaceOptimizations = false,
      RenderWhitespace renderWhitespace = .none,
      double spaceWidth = 10,
      int stopRenderingLineAfter = -1,
    }) {
      final html = innerHtml(
        createInput(
          lineContent: lineContent,
          isBasicAscii: isBasicAscii(lineContent),
          containsRtl: containsRtl(lineContent),
          lineTokens:
              lineTokens ?? TestLineTokens([createPart(lineContent.length, 1)]),
          lineDecorations: lineDecorations,
          useTwoCellFullwidthCharacters: useTwoCells,
          useMonospaceOptimizations: useMonospaceOptimizations,
          renderWhitespace: renderWhitespace,
          spaceWidth: spaceWidth,
          stopRenderingLineAfter: stopRenderingLineAfter,
        ).render(),
      );
      return html.split(RegExp('(?=<span)'));
    }

    test('a lone full-width character is centered in two cells', () {
      expect(render('漢'), [cell('漢')]);
    });

    test('every full-width character of a run gets its own cell', () {
      expect(render('漢字'), [cell('漢'), cell('字')]);
    });

    test(
      'narrow characters around a full-width character stay in shared parts',
      () {
        expect(render('ab漢cd'), [part('ab'), cell('漢'), part('cd')]);
      },
    );

    test('a full-width character at either end of the line is centered', () {
      expect(render('漢a漢'), [cell('漢'), part('a'), cell('漢')]);
    });

    test('full-width forms of ASCII characters are centered', () {
      expect(render('Ａ１！'), [cell('Ａ'), cell('１'), cell('！')]);
    });

    test('CJK punctuation is centered', () {
      expect(render('あ、い。'), [cell('あ'), cell('、'), cell('い'), cell('。')]);
    });

    test(
      'Hangul Jamo outside the shared full-width classification is left alone',
      () {
        expect(render('\u1100'), [part('\u1100')]);
      },
    );

    test('half-width katakana is left alone', () {
      expect(render('ｱｲｳ'), [part('ｱｲｳ')]);
    });

    test('non-ASCII narrow characters are left alone', () {
      expect(render('Ünïcödé'), [part('Ünïcödé')]);
    });

    test('characters included by the shared full-width classification are centered', () {
      expect(render('\uA500'), [cell('\uA500')]);
    });

    test('the cell width follows the space width', () {
      expect(render('漢', spaceWidth: 7.5), [cell('漢', width: 15)]);
    });

    test('nothing changes when the setting is off', () {
      expect(render('ab漢cd', useTwoCells: false), [part('ab漢cd')]);
    });

    test('basic ASCII lines are untouched', () {
      expect(render('abcd'), [part('abcd')]);
    });

    test('RTL parts preserve bidi isolation without centering', () {
      expect(render('漢\u0639\u0631\u0628\u0649'), [
        '<span style="unicode-bidi:isolate" class="mtk1">漢</span>',
        '<span style="unicode-bidi:isolate" class="mtk1">\u0639\u0631\u0628\u0649</span>',
      ]);
    });

    test('a full-width character carrying a combining mark is centered by code point', () {
      expect(render('あ\u0301い'), [cell('あ'), part('\u0301'), cell('い')]);
    });

    test('a full-width character followed by a variation selector is centered by code point', () {
      expect(render('神\uFE00社'), [cell('神'), part('\uFE00'), cell('社')]);
    });

    test('characters outside the shared full-width classification are not centered', () {
      expect(render('\u{2000B}漢'), [part('\u{2000B}'), cell('漢')]);
    });

    test(
      'supplementary characters with variation selectors are left intact',
      () {
        expect(render('\u{2000B}\uFE00'), [part('\u{2000B}\uFE00')]);
      },
    );

    test('emoji modifier and ZWJ sequences are left intact', () {
      for (final emoji in ['\u{1F469}\u{1F3FD}', '\u{1F469}\u200D\u{1F4BB}']) {
        expect(render(emoji), [part(emoji)]);
      }
    });

    test('token boundaries are preserved', () {
      expect(
        render(
          'ab漢cd',
          lineTokens: TestLineTokens([createPart(3, 1), createPart(5, 2)]),
        ),
        [part('ab'), cell('漢'), part('cd', className: 'mtk2')],
      );
    });

    test('a token boundary in the middle of a run of full-width characters is preserved', () {
      expect(
        render(
          '漢字',
          lineTokens: TestLineTokens([createPart(1, 1), createPart(2, 2)]),
        ),
        [cell('漢'), cell('字', className: 'mtk2')],
      );
    });

    test('inline decorations are preserved', () {
      expect(
        render(
          'a漢b',
          lineDecorations: const [LineDecoration(1, 4, 'link', .regular)],
        ),
        [
          part('a', className: 'mtk1 link'),
          cell('漢', className: 'mtk1 link'),
          part('b', className: 'mtk1 link'),
        ],
      );
    });

    test('rendered whitespace next to a full-width character is preserved', () {
      expect(
        render('  漢', useMonospaceOptimizations: true, renderWhitespace: .all),
        [part('·\u200c·\u200c', className: 'mtkw'), cell('漢')],
      );
    });

    test('stopRenderingLineAfter truncates before centering', () {
      expect(render('漢字漢字', stopRenderingLineAfter: 2), [
        cell('漢'),
        cell('字'),
        part('Show more (2 chars)', className: 'mtkoverflow'),
      ]);
    });

    // The character mapping already treats a full-width character as two columns
    // wide; centering the glyph is what makes the rendered line agree with it.
    test('the character mapping is unaffected by the extra parts', () {
      expectMapping(
        createInput(
          lineContent: 'a漢b',
          isBasicAscii: false,
          lineTokens: TestLineTokens([createPart(3, 1)]),
          useTwoCellFullwidthCharacters: true,
        ).render().characterMapping,
        const [(0, 0, 0), (1, 0, 1), (2, 0, 3), (2, 1, 4)],
      );
    });
  });

  // Not from upstream
  group('the parts that are drawn', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    /// The parts of [text], which is one token, each with its class.
    List<(String, String)> draw(
      String text, {
      int fauxIndentLength = 0,
      double startVisibleColumn = 0,
      List<LineDecoration> lineDecorations = const [],
      int stopRenderingLineAfter = -1,
      RenderWhitespace renderWhitespace = .none,
      bool renderControlCharacters = false,
    }) => [
      for (final part in createInput(
        lineContent: text,
        isBasicAscii: isBasicAscii(text),
        containsRtl: containsRtl(text),
        lineTokens: TestLineTokens([createPart(text.length, 1)]),
        fauxIndentLength: fauxIndentLength,
        startVisibleColumn: startVisibleColumn,
        lineDecorations: lineDecorations,
        stopRenderingLineAfter: stopRenderingLineAfter,
        renderWhitespace: renderWhitespace,
        renderControlCharacters: renderControlCharacters,
      ).render().parts)
        (part.text, part.className),
    ];

    test('a tab is as many spaces as it is wide', () {
      expect(draw('a\tb'), [('a\u00a0\u00a0\u00a0b', 'mtk1')]);
      expect(draw('漢\tb'), [('漢\u00a0\u00a0b', 'mtk1')]);
      expect(draw('\tb', startVisibleColumn: 2.5), [('\u00a0b', 'mtk1')]);
    });

    test('the indentation of a wrapped line does not move its tabs', () {
      expect(draw('   \tb', fauxIndentLength: 3), [
        ('\u00a0\u00a0\u00a0', ''),
        ('\u00a0\u00a0\u00a0\u00a0b', 'mtk1'),
      ]);
    });

    test('markup is text', () {
      expect(draw('<b> & \u0000'), [('<b>\u00a0&\u00a0\u0000', 'mtk1')]);
    });

    test('control characters are signs in parts of their own', () {
      expect(draw('a\u202eb\u001b', renderControlCharacters: true), [
        ('a', 'mtk1'),
        ('[U+202E]', 'mtkcontrol'),
        ('b', 'mtk1'),
        ('\u241b', 'mtkcontrol'),
      ]);
      expect(draw('a\u007fb', renderControlCharacters: true), [
        ('a', 'mtk1'),
        ('\u2421', 'mtkcontrol'),
        ('b', 'mtk1'),
      ]);
    });

    test('white space has its width unless all characters have one width', () {
      for (final (useMonospaceOptimizations, width) in [
        (false, 40.0),
        (true, null),
      ]) {
        final part = createInput(
          useMonospaceOptimizations: useMonospaceOptimizations,
          lineContent: '\t',
          lineTokens: TestLineTokens([createPart(1, 1)]),
          renderWhitespace: .all,
        ).render().parts.single;
        expect(part.text, '→\u00a0\u00a0\u00a0');
        expect(part.width, width);
        expect(part.isCentered, isFalse);
      }
    });

    test('text from right to left is marked and never divided', () {
      final text = '\u05d0 ' * 60;
      final line = createInput(
        lineContent: '  $text',
        isBasicAscii: false,
        containsRtl: true,
        lineTokens: TestLineTokens([createPart(122, 1)]),
      ).render();
      expect(
        [for (final part in line.parts) (part.text.length, part.containsRtl)],
        [(2, false), (120, true)],
      );
    });

    test('a line that is cut off says how much is left out', () {
      final line = createInput(
        lineContent: 'hello world',
        lineTokens: TestLineTokens([createPart(3, 1), createPart(11, 2)]),
        stopRenderingLineAfter: 5,
      ).render();
      expect([for (final part in line.parts) part.text], ['hel', 'lo']);
      expect(line.overflowingCharCount, 6);
      expect(line.characterMapping.length, 6);
    });

    test('what is not said about a line has a default', () {
      RenderedLine render(String text) => RenderLineInput(
        useMonospaceOptimizations: false,
        canUseHalfwidthRightwardsArrow: true,
        lineContent: text,
        continuesWithWrappedLine: false,
        isBasicAscii: false,
        containsRtl: false,
        fauxIndentLength: 0,
        lineTokens: TestLineTokens([createPart(text.length, 1)]),
        lineDecorations: const [],
        tabSize: 4,
        startVisibleColumn: 0,
        spaceWidth: 10,
        middotWidth: 10,
        wsmiddotWidth: 10,
        stopRenderingLineAfter: -1,
        renderWhitespace: .none,
        renderControlCharacters: false,
        fontLigatures: false,
        selectionsOnLine: null,
        textDirection: null,
        verticalScrollbarSize: 14,
      ).render();
      expect(render('').isNewLine, isFalse);
      final line = render('漢');
      expect(line.isNewLine, isFalse);
      expect(line.parts.single.isCentered, isFalse);
    });

    test('a long part is divided only behind spaces that follow it', () {
      final line = createInput(
        lineContent: 'aaaaaaaaaa ${'b' * 120}',
        fontLigatures: true,
        lineTokens: TestLineTokens([createPart(131, 1)]),
      ).render();
      expect([for (final part in line.parts) part.text.length], [11, 120]);
    });

    test('tokens that end before the line leave nothing out', () {
      final line = createInput(
        lineContent: 'ab cd ',
        lineTokens: TestLineTokens([createPart(1, 1), createPart(2, 2)]),
        renderWhitespace: .all,
      ).render();
      expect(
        [for (final part in line.parts) (part.text, part.className)],
        [
          ('a', 'mtk1'),
          ('b', 'mtk2'),
          ('·\u200c', 'mtkz'),
          ('cd', 'mtk2'),
          ('·\u200c', 'mtkz'),
        ],
      );
    });

    test('only the characters that change the direction are signs', () {
      for (final (first, last) in [(0x202a, 0x202e), (0x2066, 0x2069)]) {
        for (var charCode = first - 1; charCode <= last + 1; charCode++) {
          // U+2029 separates paragraphs.
          if (charCode == 0x2029) {
            continue;
          }
          final text = String.fromCharCode(charCode);
          final isSign = charCode >= first && charCode <= last;
          expect(draw(text, renderControlCharacters: true), [
            isSign
                ? (
                    '[U+${charCode.toRadixString(16).toUpperCase()}]',
                    'mtkcontrol',
                  )
                : (text, 'mtk1'),
          ]);
        }
      }
    });

    test('nothing of a line can be drawn', () {
      // Upstream loses its only part, and then throws for white space.
      for (final (indent, renderWhitespace) in [
        for (final indent in [0, 2])
          for (final value in RenderWhitespace.values) (indent, value),
      ]) {
        final line = createInput(
          lineContent: '\u202e  \t漢',
          isBasicAscii: false,
          fauxIndentLength: indent,
          lineTokens: TestLineTokens([createPart(5, 1)]),
          lineDecorations: const [LineDecoration(1, 3, 'a', .regular)],
          stopRenderingLineAfter: 0,
          renderWhitespace: renderWhitespace,
          renderControlCharacters: true,
        ).render();
        expect(line.parts.map((part) => part.text).join(), '');
        expect(line.overflowingCharCount, 5);
        expect(line.characterMapping.inflate(), [(0, 0, 0)]);
      }
    });

    test('nothing of a line with a decoration behind the limit is drawn', () {
      expect(
        createInput(
          lineContent: 'ab',
          lineTokens: TestLineTokens([createPart(2, 1)]),
          lineDecorations: const [LineDecoration(2, 3, 'a', .regular)],
          stopRenderingLineAfter: 0,
        ).render().characterMapping.inflate(),
        [(0, 0, 0)],
      );
    });

    test('a decoration before a full-width character has no width', () {
      for (final type in [
        InlineDecorationType.before,
        InlineDecorationType.after,
        // Its width comes from its class.
        InlineDecorationType.widthOnly,
      ]) {
        final line = createInput(
          lineContent: 'a漢',
          isBasicAscii: false,
          lineTokens: TestLineTokens([createPart(2, 1)]),
          lineDecorations: [LineDecoration(2, 2, 'x', type)],
          useTwoCellFullwidthCharacters: true,
        ).render();
        expect(
          [
            for (final part in line.parts)
              (part.text, part.width, part.isCentered),
          ],
          [('a', null, false), ('', null, false), ('漢', 20.0, true)],
        );
      }
    });

    test('a long word is not divided in front of the space at its end', () {
      List<int> lengths(String text) => [
        for (final part in createInput(
          lineContent: text,
          lineTokens: TestLineTokens([createPart(text.length, 1)]),
          fontLigatures: true,
        ).render().parts)
          part.text.length,
      ];
      expect(lengths('${'a' * 50} '), [51]);
      expect(lengths('${'a' * 50} b'), [51, 1]);
    });

    test('a very long part has places behind 65535', () {
      const length = 70000;
      final mapping = createInput(
        lineContent: '\u05d0' * length,
        isBasicAscii: false,
        containsRtl: true,
        lineTokens: TestLineTokens([createPart(length, 1)]),
      ).render().characterMapping;
      expect(mapping.getPartPosition(65537), const PartPosition(0, 65536));
      expect(mapping.getHorizontalOffset(65537), 65536);
      expect(mapping.getColumn(const PartPosition(0, 65536), length), 65537);
    });

    test('an empty line has no places', () {
      final mapping = createInput().render().characterMapping;
      expect(mapping.getHorizontalOffset(1), 0);
      expect(mapping.getPartPosition(1), const PartPosition(0, 0));
      expect(mapping.getColumn(const PartPosition(0, 0), 0), 1);
    });

    test('a limit cuts the indentation of a wrapped line too', () {
      expect(
        draw('    ab', fauxIndentLength: 4, stopRenderingLineAfter: 2).first,
        ('\u00a0\u00a0', ''),
      );
    });

    test('signs outside of the BMP stay whole', () {
      expect(draw('a😀b'), [('a😀b', 'mtk1')]);
      final mapping = createInput(
        lineContent: 'a😀b',
        isBasicAscii: false,
        lineTokens: TestLineTokens([createPart(4, 1)]),
      ).render().characterMapping;
      expect(mapping.getPartPosition(4), const PartPosition(0, 3));
    });

    test('half of a pair is replaced', () {
      expect(draw('\ud83d'), [('\ufffd', 'mtk1')]);
      expect(draw('\ude00a'), [('\ufffda', 'mtk1')]);
      expect(draw('\ud83d\ud83d\ude00\ude00'), [('\ufffd😀\ufffd', 'mtk1')]);
      // Two tokens may divide a pair, a decoration takes all of it.
      final divided = createInput(
        lineContent: '😀',
        isBasicAscii: false,
        lineTokens: TestLineTokens([createPart(1, 1), createPart(2, 2)]),
      ).render();
      expect(
        [for (final part in divided.parts) part.text],
        ['\ufffd', '\ufffd'],
      );
      expect(
        draw(
          '😀',
          lineDecorations: const [LineDecoration(2, 3, 'a', .regular)],
        ),
        [('😀', 'mtk1 a')],
      );
    });

    test('Vietnamese signs stay with their letter', () {
      const text = 'tiê\u0301ng Viê\u0323t';
      expect(draw(text), [(text.replaceAll(' ', '\u00a0'), 'mtk1')]);
      const long =
          'Tính tổng số dòng có thể nhìn thấy, trừ các dòng đã gập lại, ';
      final parts = draw(long * 2);
      expect(parts.length, greaterThan(1));
      expect(
        parts.take(parts.length - 1),
        everyElement(
          predicate<(String, String)>((part) => part.$1.endsWith('\u00a0')),
        ),
      );
    });

    test('foreign elements', () {
      for (final text in ['', 'a']) {
        for (final (type, before, after) in const [
          (InlineDecorationType.regular, false, false),
          (InlineDecorationType.before, true, false),
          (InlineDecorationType.after, false, true),
          (InlineDecorationType.widthOnly, true, false),
        ]) {
          final line = createInput(
            lineContent: text,
            lineTokens: TestLineTokens([createPart(text.length, 1)]),
            lineDecorations: [LineDecoration(1, 1, 'a', type)],
          ).render();
          expect(line.hasForeignElementsBefore, before);
          expect(line.hasForeignElementsAfter, after);
        }
      }
    });

    test('an empty line can have a line break', () {
      expect(createInput().render().toHtml(), '<span><span></span></span>');
      expect(
        createInput(renderNewLineWhenEmpty: true).render().toHtml(),
        '<span><span>\n</span></span>',
      );
    });
  });

  // Not from upstream
  group('RenderLineInput', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('is equal only when nothing differs', () {
      final inputs = [
        () => createInput(),
        () => createInput(useMonospaceOptimizations: true),
        () => createInput(canUseHalfwidthRightwardsArrow: false),
        () => createInput(lineContent: 'a'),
        () => createInput(continuesWithWrappedLine: true),
        () => createInput(isBasicAscii: false),
        () => createInput(containsRtl: true),
        () => createInput(fauxIndentLength: 1),
        () => createInput(lineTokens: TestLineTokens([createPart(1, 1)])),
        () => createInput(
          lineDecorations: const [LineDecoration(1, 2, 'a', .regular)],
        ),
        () => createInput(tabSize: 2),
        () => createInput(startVisibleColumn: 1),
        () => createInput(spaceWidth: 9),
        () => createInput(middotWidth: 9, wsmiddotWidth: 9),
        // The other sign, of the same width
        () => createInput(middotWidth: 9),
        () => createInput(stopRenderingLineAfter: 1),
        () => createInput(renderWhitespace: .all),
        () => createInput(renderControlCharacters: true),
        () => createInput(fontLigatures: true),
        () => createInput(selectionsOnLine: const []),
        () => createInput(selectionsOnLine: [OffsetRange(0, 1)]),
        () => createInput(textDirection: .rtl),
        () => createInput(verticalScrollbarSize: 1),
        () => createInput(renderNewLineWhenEmpty: true),
        () => createInput(useTwoCellFullwidthCharacters: true),
      ];
      for (final (i, a) in inputs.indexed) {
        for (final (j, b) in inputs.indexed) {
          expect(a() == b(), i == j, reason: '$i and $j');
        }
        expect(a().hashCode, a().hashCode);
      }
    });

    test('puts its lists in order and leaves those of the caller', () {
      final decorations = [
        const LineDecoration(5, 7, 'a', .regular),
        const LineDecoration(1, 3, 'b', .regular),
      ];
      final selections = [OffsetRange(9, 14), OffsetRange(0, 5)];
      final input = createInput(
        lineDecorations: decorations,
        selectionsOnLine: selections,
      );
      expect(input.lineDecorations, [decorations[1], decorations[0]]);
      expect(input.selectionsOnLine, [selections[1], selections[0]]);
      expect(decorations.first.className, 'a');
      expect(selections.first.start, 9);
    });

    test('the sign for a space is the one that is nearer to its width', () {
      for (final (middot, wsmiddot, sign, width) in [
        (9.0, 10.0, 0x2E31, 10.0),
        (10.0, 9.0, 0xB7, 10.0),
        (11.0, 9.5, 0x2E31, 9.5),
        (10.5, 9.0, 0xB7, 10.5),
        // The same distance
        (9.0, 11.0, 0xB7, 9.0),
      ]) {
        final input = createInput(
          spaceWidth: 10,
          middotWidth: middot,
          wsmiddotWidth: wsmiddot,
        );
        expect(input.renderSpaceCharCode, sign, reason: '$middot, $wsmiddot');
        expect(input.renderSpaceWidth, width, reason: '$middot, $wsmiddot');
      }
    });

    test('reads from left to right', () {
      expect(createInput().isLtr, isTrue);
      expect(createInput(textDirection: .ltr).isLtr, isTrue);
      expect(createInput(textDirection: .rtl).isLtr, isFalse);
      expect(createInput(containsRtl: true).isLtr, isFalse);
    });
  });
}
