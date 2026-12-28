import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/clipboard_utils.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// Covers what `clipboardUtils.ts` gives to the clipboard for a copy: the text,
/// what belongs to it, and whether it is there in its colors.
///
/// The colors themselves are in the scenario `textToHtml`.
class TextToCopyScenario extends Scenario {
  const TextToCopyScenario();

  static const _texts = ['a', 'bc', ' ', '\t', '漢', '😀', '\n', '\n', '\n\n'];

  /// The number of characters from which on upstream copies no colors.
  static const _limit = 65536;

  @override
  String get name => 'textToCopy';

  @override
  Object? generate(Rng rng) {
    final text = [
      for (var i = rng.below(16); i > 0; i--) _texts[rng.below(_texts.length)],
    ].join().replaceAll('\n', rng.below(4) == 0 ? '\r\n' : '\n');
    final isLong = rng.below(20) == 0;
    return {
      'text': text,
      // How many characters follow
      'more': isLong ? _limit - text.length + rng.below(3) - 1 : 0,
      'language': rng.below(5) == 0 ? 'plaintext' : 'a',
      // Offsets, of which -1 is the end of the text
      'selections': [
        if (isLong && rng.below(4) > 0)
          [0, -1]
        else
          for (var i = rng.below(3) == 0 ? 2 + rng.below(3) : 1; i > 0; i--)
            rng.below(3) == 0
                ? [for (var i = 0, n = rng.below(20); i < 2; i++) n]
                : [rng.below(20), rng.below(20)],
      ],
      'isBlock': rng.below(4) == 0,
      'options': {
        'emptySelectionClipboard': rng.below(3) > 0,
        'copyWithSyntaxHighlighting': rng.below(3) > 0,
      },
      'alwaysInColors': rng.below(4) == 0,
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = Configurations(const LanguageConfiguration());
    final text = '${input['text']}${'x' * (input['more']! as int)}';
    final model = createModel(
      text,
      configurations,
      languages: [input['language']! as String],
    );
    final viewModel = createViewContext(
      model,
      input['options']! as Map<String, Object?>,
      configurations,
    ).viewModel;
    try {
      final end = model.getValueLength();
      Position positionAt(Object? offset) =>
          model.getPositionAt(offset == -1 ? end : offset! as int);
      viewModel
        ..setSelections('test', [
          for (final selection in input['selections']! as List<Object?>)
            if (selection! as List<Object?> case [final from, final to])
              Selection.fromPositions(positionAt(from), positionAt(to)),
        ])
        ..cursorColumnSelectData = ColumnSelectData(
          isReal: input['isBlock']! as bool,
          fromViewLineNumber: 1,
          fromViewVisualColumn: 0,
          toViewLineNumber: 1,
          toViewVisualColumn: 0,
        );
      final copied = textToCopy(
        viewModel,
        takesHtml: true,
        alwaysInColors: input['alwaysInColors']! as bool,
      );
      if (copied == null) {
        return null;
      }
      final (:text, :metadata, :html) = copied;
      return [
        text.length,
        if (text.length < 100) text,
        html != null,
        metadata.isFromEmptySelection,
        metadata.isBlock,
        metadata.multicursorText,
        metadata.mode,
      ];
    } finally {
      viewModel.dispose();
      model.dispose();
    }
  }
}
