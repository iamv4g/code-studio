import 'dart:typed_data';

import 'package:donaco/src/base/common/strings.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:donaco/src/editor/common/view_layout/line_decorations.dart';
import 'package:donaco/src/editor/common/view_layout/view_line_html.dart';
import 'package:donaco/src/editor/common/view_layout/view_line_renderer.dart';

import 'measure.dart';

/// The same work as in `render_lines.ts`: to draw a view of 50 lines, as when
/// it is scrolled by a page.
///
/// Upstream only makes HTML. The rows "parts" are what a view needs that draws
/// without HTML, beside the same work of upstream.
void main() {
  final code = [
    for (var i = 0; i < 50; i++) '${'  ' * (i % 5)}${_code[i % 4]}',
  ];
  _measureView('code', code);
  _measureView('code with white space', code, renderWhitespace: .all);
  _measureView('code with decorations', code, hasDecorations: true);
  _measureView('Vietnamese', List.filled(50, _vietnamese));
  _measureView('Chinese', List.filled(50, _chinese));
  _measureView('tabs inside', List.filled(50, _tabs));
  _measureView('lines of 10000 characters', List.filled(50, 'word ' * 2000));
}

const _code = [
  'const value = compute(first, second);',
  'if (isVisible && !element.hidden) { return element.getBoundingClientRect().width + padding; }',
  '}',
  '// Computes the width of all parts that can be seen, without the ones that are folded away, and rounds it.',
];
const _vietnamese =
    '  // Tính tổng số lượng dòng có thể nhìn thấy, trừ các dòng đã được gập lại, rồi làm tròn kết quả.';
const _chinese = '  // 计算所有可见部分的宽度，不包括已折叠的部分，然后将结果四舍五入到最接近的整数，最后返回给调用者。';
const _tabs =
    '\tcolumn\tof a table\twith tabs\tbetween the cells\tand more\tthan one line\tof the view';

void _measureView(
  String name,
  List<String> lines, {
  RenderWhitespace renderWhitespace = .none,
  bool hasDecorations = false,
}) {
  final tokens = [
    for (final line in lines)
      LineTokens(
        Uint32List.fromList([
          // A token for each 6 characters
          for (var end = 6; end < line.length; end += 6) ...[
            end,
            (end % 7) << kForegroundOffset,
          ],
          line.length,
          1 << kForegroundOffset,
        ]),
        line,
        const _Codec(),
      ),
  ];
  RenderedLine draw(int i) => RenderLineInput(
    useMonospaceOptimizations: true,
    canUseHalfwidthRightwardsArrow: true,
    lineContent: lines[i],
    continuesWithWrappedLine: false,
    isBasicAscii: isBasicAscii(lines[i]),
    containsRtl: false,
    fauxIndentLength: 0,
    lineTokens: tokens[i],
    lineDecorations: [
      if (hasDecorations && lines[i].length > 20)
        for (var start = 3; start < 20; start += 5)
          LineDecoration(start, start + 4, 'decoration', .regular),
    ],
    tabSize: 4,
    startVisibleColumn: 0,
    spaceWidth: 7,
    middotWidth: 7,
    wsmiddotWidth: 7,
    stopRenderingLineAfter: 10000,
    renderWhitespace: renderWhitespace,
    renderControlCharacters: true,
    fontLigatures: false,
    selectionsOnLine: null,
    textDirection: null,
    verticalScrollbarSize: 14,
  ).render();

  var length = 0;
  for (var i = 0; i < lines.length; i++) {
    length += draw(i).toHtml().length;
  }
  check(name, length);
  var sum = 0;
  measure('$name: HTML', 1, (_) {
    final html = StringBuffer();
    for (var i = 0; i < lines.length; i++) {
      draw(i).writeHtml(html);
    }
    sum += html.toString().length;
  });
  measure('$name: parts', 1, (_) {
    for (var i = 0; i < lines.length; i++) {
      sum += draw(i).parts.length;
    }
  });
  keep(sum);
}

class const _Codec() implements ILanguageIdCodec {
  @override
  LanguageId encodeLanguageId(String languageId) => const LanguageId(1);

  @override
  String decodeLanguageId(LanguageId languageId) => 'plaintext';
}
