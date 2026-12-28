import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/screen_reader_page.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'cursors.dart' show describeSelection;

/// Covers what `screenReaderUtils.ts` and `screenReaderContentSimple.ts` give to a
/// screen reader: the page of the text with the selection in it, and what a
/// selection in that page is in the text.
class ScreenReaderPageScenario extends Scenario {
  const ScreenReaderPageScenario();

  static const _texts = ['a', 'bc', ' ', '\t', '漢', '😀', '\n', '\n', '\n\n'];

  /// The number of characters that upstream has around a selection when it limits
  /// them.
  static const _limit = 500;

  @override
  String get name => 'screenReaderPage';

  @override
  Object? generate(Rng rng) {
    final isLimited = rng.below(4) == 0;
    // Of a long selection the port cuts a text with other line ends elsewhere,
    // never within a character, and also where lines are folded.
    final parts = isLimited
        ? ['x' * 100, 'y' * 330, 'ab ', '\n', 'c' * 251]
        : _texts;
    var text = [
      for (var i = rng.below(isLimited ? 20 : 40); i > 0; i--)
        parts[rng.below(parts.length)],
    ].join();
    if (!isLimited && rng.below(4) == 0) {
      text = text.replaceAll('\n', '\r\n');
    }
    int offset() => rng.below(text.length + 1);
    return {
      'text': text,
      'wordWrapColumn': !isLimited && rng.below(3) == 0
          ? 2 + rng.below(5)
          : null,
      // The first line and the number of lines that are folded
      'hidden': !isLimited && rng.below(3) == 0
          ? [1 + rng.below(7), rng.below(4)]
          : null,
      'isLimited': isLimited,
      // Over more pages the port limits each end, and upstream both together.
      'linesPerPage': isLimited ? 100 : 1 + rng.below(8),
      'selection': isLimited && rng.below(3) == 0
          ? [0, text.length]
          : [offset(), if (rng.below(3) == 0) null else offset()],
      // Between 0 and 1 of the page
      'back': [rng.below(101) / 100, rng.below(101) / 100],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = Configurations(const LanguageConfiguration());
    final model = createModel(input['text']! as String, configurations);
    final column = input['wordWrapColumn'];
    final viewModel = createViewContext(model, {
      if (column != null) ...{
        'wordWrap': 'wordWrapColumn',
        'wordWrapColumn': column,
      },
    }, configurations).viewModel;
    try {
      if (input['hidden'] case [final int first, final int count]
          when first + count <= model.lineCount) {
        viewModel.setHiddenAreas([Range(first, 1, first + count, 1)]);
      }
      final converter = viewModel.coordinatesConverter;
      final [anchor as int, cursor as int?] = input['selection']! as List;
      Position positionAt(int offset) => converter
          .convertModelPositionToViewPosition(model.getPositionAt(offset));
      final page = ScreenReaderPage.of(
        viewModel,
        .fromPositions(positionAt(anchor), positionAt(cursor ?? anchor)),
        linesPerPage: input['linesPerPage']! as int,
        maximumLength: input['isLimited']! as bool ? _limit : null,
      );
      final ScreenReaderPage(:text, :anchorOffset, :cursorOffset) = page;
      final [from as num, to as num] = input['back']! as List;
      return [
        text,
        anchorOffset,
        cursorOffset,
        // Behind the sign for what is left out upstream goes to another place.
        if (!text.contains('…'))
          describeSelection(
            page.selectionBetween(
              (from * text.length).floor(),
              (to * text.length).floor(),
            ),
          ),
      ];
    } finally {
      viewModel.dispose();
      model.dispose();
    }
  }
}
