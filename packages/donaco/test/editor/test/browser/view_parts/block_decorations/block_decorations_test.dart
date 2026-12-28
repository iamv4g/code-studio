import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../view_model/test_view_model.dart';

/// The height of a line.
const _kLine = 19;

// These are our own tests. Upstream has none of this file, and the scenario
// `blockDecorations` compares it.
void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  /// The blocks of [decorations] in five lines, with a space of 10 pixels in front of
  /// the second line and one of 7 behind it.
  List<DecorationBlock> find(
    List<(Range, ModelDecorationOptions)> decorations,
  ) {
    late List<DecorationBlock> result;
    testViewModel(List.filled(5, 'text'), EditorOptions(), (
      viewModel,
      model,
      _,
    ) {
      viewModel.changeWhitespace((accessor) {
        accessor
          ..insertWhitespace(1, ordinal: 0, height: 10, minWidth: 0)
          ..insertWhitespace(2, ordinal: 0, height: 7, minWidth: 0);
      });
      model.deltaDecorations(const [], [
        for (final (range, options) in decorations)
          ModelDeltaDecoration(range: range, options: options),
      ]);
      result = viewModel.viewLayout.findBlocks(
        viewModel.getDecorationsInViewport(const Range(1, 1, 5, 5)),
      );
    });
    return result;
  }

  ModelDecorationOptions block({
    bool isAfterEnd = false,
    bool doesNotCollapse = false,
    ({double top, double right, double bottom, double left})? padding,
  }) => ModelDecorationOptions(
    description: 'test',
    blockClassName: 'block',
    blockIsAfterEnd: isAfterEnd,
    blockDoesNotCollapse: doesNotCollapse,
    blockPadding: padding,
  );

  DecorationBlock at(num top, num bottom) => (
    className: 'block',
    left: 0,
    beyondRight: 0,
    top: top.toDouble(),
    height: (bottom - top).toDouble(),
  );

  test('goes around its lines and the spaces beside them', () {
    expect(find([(const Range(2, 2, 2, 3), block())]), [
      at(_kLine, 2 * _kLine + 17),
    ]);
    expect(find([(const Range(1, 1, 3, 1), block())]), [
      at(0, 3 * _kLine + 17),
    ]);
  });

  test('of an empty range has the space in front of the line', () {
    expect(find([(const Range(2, 1, 2, 1), block())]), [
      at(_kLine, _kLine + 10),
    ]);
    expect(find([(const Range(4, 1, 4, 1), block())]), [
      at(3 * _kLine + 17, 3 * _kLine + 17),
    ]);
  });

  test('of an empty range that does not collapse has the line', () {
    expect(find([(const Range(2, 1, 2, 1), block(doesNotCollapse: true))]), [
      at(_kLine, 2 * _kLine + 17),
    ]);
  });

  test('after the end has the space behind the last line', () {
    expect(find([(const Range(1, 1, 2, 5), block(isAfterEnd: true))]), [
      at(2 * _kLine + 10, 2 * _kLine + 17),
    ]);
  });

  test('is larger by its padding', () {
    expect(
      find([
        (
          const Range(1, 1, 1, 2),
          block(padding: (top: 1, right: 2, bottom: 4, left: 8)),
        ),
      ]),
      [
        (
          className: 'block',
          left: -8.0,
          beyondRight: 2.0,
          top: -1.0,
          height: _kLine + 10 + 5.0,
        ),
      ],
    );
  });

  test('is only there for a decoration that asks for it', () {
    expect(
      find([
        (
          const Range(1, 1, 1, 2),
          ModelDecorationOptions(description: 'test', className: 'other'),
        ),
        (const Range(4, 1, 4, 2), block()),
      ]),
      hasLength(1),
    );
  });
}
