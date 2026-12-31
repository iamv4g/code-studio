import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/config/font_info.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_model/monospace_line_breaks_computer.dart';

import 'measure.dart';

/// The same work as in `line_breaks.ts`: to wrap all lines of a file, as when
/// it is opened, when the window gets another width, and for each edited line.
///
/// Upstream has a second algorithm that begins from the old breaks. The view
/// model of upstream never gets there, because it asks for injected text and
/// gets an empty list, never null. The rows "from the old breaks" have it all
/// the same, with null. The port does the same work in both.
void main() {
  final code = [
    for (var i = 0; i < 100000; i++) '${'  ' * (i % 5)}${_code[i % 4]}',
  ];
  _measureLines('100000 lines of code', code);
  _measureLines('100 lines of code', code.sublist(0, 100));
  _measureLines('10000 lines in Vietnamese', List.filled(10000, _vietnamese));
  _measureLines('10000 lines in Chinese', List.filled(10000, _chinese));
  _measureLines('10000 lines with tabs inside', List.filled(10000, _tabs));
  _measureLines('1 line of 1000000 characters', [
    code.join().substring(0, 1000000),
  ]);
  _measureLines(
    '10000 lines with injected text',
    List.filled(10000, _code[1]),
    [
      for (final column in [5, 20, 60])
        LineInjectedText(
          ownerId: 0,
          lineNumber: 1,
          column: column,
          options: const InjectedTextOptions(content: ': number'),
          order: 0,
        ),
    ],
  );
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

const _fontInfo = FontInfo(
  pixelRatio: 1,
  fontFamily: 'font',
  fontWeight: 'normal',
  fontSize: 14,
  fontFeatureSettings: '',
  fontVariationSettings: '',
  lineHeight: 19,
  letterSpacing: 0,
  isMonospace: true,
  typicalHalfwidthCharacterWidth: 7,
  typicalFullwidthCharacterWidth: 14,
  canUseHalfwidthRightwardsArrow: true,
  spaceWidth: 7,
  middotWidth: 7,
  wsmiddotWidth: 7,
  maxDigitWidth: 7,
  isTrusted: true,
);

void _measureLines(
  String name,
  List<String> lines, [
  List<LineInjectedText> injected = const [],
]) {
  final factory = MonospaceLineBreaksComputerFactory(
    breakBeforeCharacters:
        EditorOption.wordWrapBreakBeforeCharacters.defaultValue,
    breakAfterCharacters:
        EditorOption.wordWrapBreakAfterCharacters.defaultValue,
  );
  List<ModelLineProjectionData?> run(
    int width,
    List<ModelLineProjectionData?>? previous,
  ) {
    final computer = factory.createLineBreaksComputer(
      _Lines(lines, injected),
      fontInfo: _fontInfo,
      tabSize: 4,
      wrappingColumn: width,
      wrappingIndent: .same,
      wordBreak: .normal,
      wrapOnEscapedLineFeeds: false,
      useTwoCellFullwidthCharacters: false,
    );
    for (var i = 0; i < lines.length; i++) {
      computer.addRequest(i + 1, previous?[i]);
    }
    return computer.finalize();
  }

  int count(List<ModelLineProjectionData?> breaks) =>
      breaks.fold(0, (sum, line) => sum + (line?.outputLineCount ?? 1));

  final results = [run(80, null), run(70, null)];
  check(name, results.map(count).join(' '));
  var sum = 0;
  measure('$name: wrap anew', lines.length, (i) {
    sum += run(i.isEven ? 80 : 70, null).length;
  });
  if (injected.isEmpty) {
    measure('$name: wrap from the old breaks', lines.length, (i) {
      sum += run(i.isEven ? 80 : 70, results[i.isEven ? 1 : 0]).length;
    });
  }
  keep(sum);
}

class const _Lines(
  final List<String> _lines,
  final List<LineInjectedText> _injected,
) implements ILineBreaksComputerContext {
  @override
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];

  @override
  Map<int, List<LineInjectedText>> getInjectedTexts(List<int> lineNumbers) => {
    if (_injected.isNotEmpty)
      for (final lineNumber in lineNumbers) lineNumber: _injected,
  };
}
