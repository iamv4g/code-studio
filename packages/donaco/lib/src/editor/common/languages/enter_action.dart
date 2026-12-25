import '../config/editor_options.dart';
import '../core/clamped_substring.dart';
import '../core/range.dart';
import '../model.dart';
import 'language_configuration.dart';
import 'language_configuration_registry.dart';
import 'supports/indentation_line_processor.dart';

/// What pressing Enter over [range] does beside inserting a line, or null if
/// that is nothing.
CompleteEnterAction? getEnterAction(
  EditorAutoIndentStrategy autoIndent,
  ITextModel model,
  Range range,
  ILanguageConfigurationService languageConfigurationService,
) {
  final Range(startLineNumber: lineNumber, startColumn: column) = range;
  model.tokenization.forceTokenization(lineNumber);
  final context = IndentationContext(
    model,
    range,
    languageConfigurationService,
  );
  final result = languageConfigurationService
      .getLanguageConfiguration(
        model.getLanguageIdAtPosition(lineNumber, column),
      )
      .onEnter(
        autoIndent,
        previousLineText: context.previousLineText,
        beforeEnterText: context.beforeRangeText,
        afterEnterText: context.afterRangeText,
      );
  if (result == null) return null;

  final EnterAction(:indentAction, :appendText, :removeText) = result;
  final indentation = getIndentationAtPosition(model, lineNumber, column);
  return CompleteEnterAction(
    indentAction: indentAction,
    // Here we add `\t` first because the enter action uses the text to append
    // and the one to remove to change the indentation.
    appendText: switch (indentAction) {
      .indent => '\t$appendText',
      .indentOutdent when appendText.isEmpty => '\t',
      .indentOutdent || .none || .outdent => appendText,
    },
    removeText: removeText,
    indentation: indentation.clampedSubstring(
      0,
      indentation.length - removeText,
    ),
  );
}
