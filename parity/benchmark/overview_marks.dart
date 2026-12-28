// The marks at the scrollbar that decorations have, such as the hits of a search, in
// a text of 20000 lines. See overview_marks.ts.
import 'package:code_studio_parity/cursor_setup.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/view_parts/overview_ruler/decorations_overview_ruler.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';

import 'measure.dart';

const _lines = 20000;

void main() {
  for (final wrapping in ['off', 'on']) {
    for (final count in [100, 1000, 10000]) {
      _measure(wrapping, count);
    }
  }
}

void _measure(String wrapping, int count) {
  final configurations = Configurations(const LanguageConfiguration());
  final model = createModel(
    List.filled(_lines, 'const value = compute(first, second);').join('\n'),
    configurations,
  );
  final ViewContext(:viewModel) = createViewContext(model, {
    'wordWrap': wrapping == 'on' ? 'wordWrapColumn' : 'off',
    'wordWrapColumn': 20,
  }, configurations);
  model.deltaDecorations([], [
    for (var i = 0; i < count; i++)
      ModelDeltaDecoration(
        range: Range(1 + i * _lines ~/ count, 7, 1 + i * _lines ~/ count, 12),
        options: ModelDecorationOptions(
          description: 'measured',
          overviewRuler: ModelDecorationOverviewRulerOptions(
            color: FixedDecorationColor(.fromHex('#d18616')),
            position: .center,
          ),
        ),
      ),
  ]);
  List<OverviewMark> findMarks() => OverviewRulerLayout(
    viewModel.viewLayout,
    width: 28,
    height: 1600,
    laneCount: 3,
    lineHeight: 19,
    pixelRatio: 2,
  ).findMarks(viewModel.getAllOverviewRulerDecorations(const _Theme())..sort());

  final name = '$count marks, wrapping $wrapping';
  check(name, findMarks().length);
  measure('$name: nothing changed', 1, (_) => keep(findMarks().length));
  measure('$name: Enter and undo', 2, (_) {
    model.applyEdits([
      .new(range: const Range(10000, 1, 10000, 1), text: '\n'),
    ]);
    keep(findMarks().length);
    model.applyEdits([.new(range: const Range(10000, 1, 10001, 1), text: '')]);
    keep(findMarks().length);
  });
  viewModel.dispose();
  model.dispose();
}

class const _Theme() implements IColorTheme {
  @override
  EditorColorScheme get type => .dark;

  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) => null;

  @override
  bool defines(ThemeColor color) => false;
}
