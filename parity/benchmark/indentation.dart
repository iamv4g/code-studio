import 'package:code_studio_parity/cursor_setup.dart';
import 'package:code_studio_parity/scenarios/indentation.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/commands/shift_command.dart';
import 'package:donaco/src/editor/common/commands/trim_trailing_whitespace_command.dart';
import 'package:donaco/src/editor/common/editor_common.dart';
import 'package:donaco/src/editor/common/languages/auto_indent.dart';
import 'package:donaco/src/editor/common/languages/enter_action.dart';

import 'measure.dart';

/// The same work as in `indentation.ts`: what Enter, a closing bracket, Tab and
/// saving look at, with rules like those of TypeScript.
void main() {
  const count = 1000;
  const lines = 60000;
  final configurations = Configurations(indentationLanguages.first);
  final model = createModel(
    [
      for (var i = 0; i < lines; i += 6) ...[
        'function f$i(a, b) {',
        '  if (a > $i) {',
        '    const value$i = compute(${i * 7919 % 10007}, "text");  ',
        '    ',
        '  }',
        '}',
      ],
    ].join('\n'),
    configurations,
  );
  const converter = IndentConverter(
    tabSize: 4,
    indentSize: 2,
    insertSpaces: true,
  );
  final autoIndent = AutoIndent(.full, configurations);
  final pairs = configurations
      .getLanguageConfiguration('plaintext')
      .autoClosingPairs;

  Range endOf(int line) {
    final column = model.getLineMaxColumn(line);
    return Range(line, column, line, column);
  }

  /// The line [offset] of the block [i].
  int lineOf(int i, int offset) => i % (lines ~/ 6) * 6 + offset;

  var sum = 0;
  measure('Enter behind a bracket and behind a statement', 2 * count, (_) {
    for (var i = 0; i < count; i++) {
      for (final offset in [2, 3]) {
        final range = endOf(lineOf(i * 7, offset));
        final action = getEnterAction(.full, model, range, configurations);
        sum += action?.appendText.length ?? 0;
        sum +=
            autoIndent
                .getIndentForEnter(model, range, converter)
                ?.afterEnter
                .length ??
            0;
      }
    }
  });
  measure('type a closing bracket and a letter', 2 * count, (_) {
    for (var i = 0; i < count; i++) {
      for (final character in ['}', 'a']) {
        final indentation = autoIndent.getIndentActionForType(
          model,
          endOf(lineOf(i * 7, 4)),
          character,
          converter,
          pairs,
        );
        sum += indentation?.length ?? 0;
      }
    }
  });
  measure('the good indentation of a line', count, (_) {
    for (var i = 0; i < count; i++) {
      sum += autoIndent
          .getGoodIndentForLine(
            TextVirtualModel(model),
            'plaintext',
            lineOf(i * 7, 5),
            converter,
          )!
          .length;
    }
  });
  final builder = _Builder();
  measure('indent and outdent a line of a selection', 2 * count, (_) {
    for (final isUnshift in [false, true]) {
      ShiftCommand(
        const Selection(1, 1, count, 1),
        configurations,
        isUnshift: isUnshift,
        indentConverter: converter,
        useTabStops: true,
        autoIndent: .full,
      ).getEditOperations(model, builder);
    }
  });
  measure('look for white space at the end of a line', lines, (_) {
    sum += trimTrailingWhitespace(
      model,
      const [],
      trimInRegexesAndStrings: true,
    ).length;
  });
  keep(sum + builder.length);

  final range = endOf(2);
  final enter = autoIndent.getIndentForEnter(model, range, converter)!;
  check('Enter', enter.beforeEnter.length * 10 + enter.afterEnter.length);
  check(
    'trimmed lines',
    trimTrailingWhitespace(
      model,
      const [],
      trimInRegexesAndStrings: true,
    ).length,
  );
  model.dispose();
}

class _Builder implements IEditOperationBuilder {
  int length = 0;

  @override
  void addEditOperation(
    Range range,
    String? text, {
    bool forceMoveMarkers = false,
  }) => length += text?.length ?? 0;

  @override
  void addTrackedEditOperation(
    Range range,
    String? text, {
    bool forceMoveMarkers = false,
  }) => length += text?.length ?? 0;

  @override
  String trackSelection(Selection selection, {bool? trackPreviousOnEmpty}) =>
      '';
}
