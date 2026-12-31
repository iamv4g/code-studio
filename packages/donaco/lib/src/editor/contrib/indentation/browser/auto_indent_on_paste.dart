import '../../../../base/common/lifecycle.dart';
import '../../../../base/common/strings.dart' as strings;
import '../../../browser/editor_extensions.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/editor_common.dart';
import '../../../common/languages/auto_indent.dart';
import '../../../common/languages/supports/indent_rules.dart';
import '../../../common/model.dart';
import '../../../common/view_model.dart';
import '../common/indent_utils.dart';

/// Gives a text that was pasted the indentation of its new place, while the option
/// `autoIndentOnPaste` is on.
class AutoIndentOnPaste(final CodeEditor _editor) implements IDisposable {
  static const contribution = EditorContribution(AutoIndentOnPaste.new);

  late final IDisposable _optionsListener;

  /// Null while the option is off, so that a paste costs nothing then.
  IDisposable? _pasteListener;

  this {
    _optionsListener = _editor.onDidChangeOptions.listen((event) {
      if (event.hasChanged(.autoIndentOnPaste) ||
          event.hasChanged(.autoIndent)) {
        _update();
      }
    });
    _update();
  }

  void _update() {
    final isOn =
        _editor.getOption(.autoIndentOnPaste) &&
        _editor.getOption(.autoIndent) >= .full;
    if (isOn == (_pasteListener != null)) return;
    _pasteListener?.dispose();
    _pasteListener = isOn
        ? _editor.onDidPaste.listen(
            (event) => indentPastedText(
              _editor,
              event.range,
              withinString: _editor.getOption(.autoIndentOnPasteWithinString),
            ),
          )
        : null;
  }

  @override
  void dispose() {
    _optionsListener.dispose();
    _pasteListener?.dispose();
  }
}

/// Indents the text in [range], which was pasted, as a step of its own to undo. The
/// first line goes where the rules of the language want it, and the others move as
/// far as the next one with text has to. If the first line is right already and says
/// nothing about those below it, all stay.
///
/// Does nothing with several cursors, and in a string if [withinString] is not set.
void indentPastedText(
  ICommandEditor editor,
  Range range, {
  required bool withinString,
}) {
  final ICursorViewModel(:model, :selections, :cursorConfig) = editor.viewModel;
  final start = range.startPosition;
  if (selections.length > 1 ||
      // One of several cursors can take the text of another away, and its own place too.
      model.validateRange(range) != range ||
      _isBlank(model, range) ||
      !model.tokenization.isCheapToTokenize(start.lineNumber) ||
      !withinString &&
          (_isInString(model, start) ||
              _isInString(model, range.endPosition))) {
    return;
  }
  final edits = _findEdits(
    model,
    range,
    AutoIndent(
      cursorConfig.autoIndent,
      cursorConfig.languageConfigurationService,
    ),
  );
  if (edits.isEmpty) return;
  editor
    ..pushUndoStop()
    ..executeCommands('autoIndentOnPaste', [
      AutoIndentOnPasteCommand(edits, selections.single),
    ])
    ..pushUndoStop();
}

bool _isBlank(ITextModel model, Range range) {
  for (var line = range.startLineNumber; line <= range.endLineNumber; line++) {
    final text = model.getLineContent(line);
    final part = text.substring(
      line == range.startLineNumber ? range.startColumn - 1 : 0,
      line == range.endLineNumber ? range.endColumn - 1 : null,
    );
    if (!strings.isFalsyOrWhitespace(part)) return false;
  }
  return true;
}

bool _isInString(ITextModel model, Position position) {
  final tokens = (model.tokenization..forceTokenization(position.lineNumber))
      .getLineTokens(position.lineNumber);
  return tokens.getStandardTokenType(
        tokens.findTokenIndexAtOffset(position.column - 1),
      ) ==
      .string;
}

/// The new indentation of a line.
typedef IndentationEdit = ({Range range, String text});

List<IndentationEdit> _findEdits(
  ITextModel model,
  Range range,
  AutoIndent autoIndent,
) {
  final options = model.options;
  final TextModelResolvedOptions(:tabSize, :insertSpaces) = options;
  final converter = IndentConverter(
    tabSize: tabSize,
    indentSize: options.indentSize,
    insertSpaces: insertSpaces,
  );
  int widthOf(String indentation) => getSpaceCount(indentation, tabSize);
  String indentationOf(int spaceCount) =>
      generateIndent(spaceCount, tabSize, insertSpaces: insertSpaces);
  String? findIndentation(IVirtualModel lines, int line) {
    // The rules need to know what is a string and what a comment.
    model.tokenization.forceTokenization(line);
    return autoIndent.getGoodIndentForLine(
      lines,
      model.languageId,
      line,
      converter,
    );
  }

  // White space that nobody sees is no use.
  bool hasText(int line) =>
      !strings.isFalsyOrWhitespace(model.getLineContent(line));

  final edits = <IndentationEdit>[];
  final first = range.startLineNumber;
  var firstText = model.getLineContent(first);
  if (strings.isFalsyOrWhitespace(
    firstText.substring(0, range.startColumn - 1),
  )) {
    if (findIndentation(TextVirtualModel(model), first)
        case final indentation?) {
      final old = strings.getLeadingWhitespace(firstText);
      final width = widthOf(indentation);
      if (width != widthOf(old)) {
        final text = indentationOf(width);
        if (hasText(first)) {
          edits.add((
            range: Range(first, 1, first, old.length + 1),
            text: text,
          ));
        }
        firstText = text + firstText.substring(old.length);
      } else if (autoIndent.getIndentMetadata(model, first)
          case IndentMetadata.none || IndentMetadata.unindent) {
        // It is right already, and says nothing about the lines below it.
        return const [];
      }
    }
  }

  // A line that whole lines were pasted above is not a part of them. But the rest of a
  // line that was split has lost its indentation, and gets that of the text.
  final last =
      range.startColumn == 1 &&
          range.endColumn == 1 &&
          range.endLineNumber > first
      ? range.endLineNumber - 1
      : range.endLineNumber;
  var second = first + 1;
  while (second <= last && !hasText(second)) {
    second++;
  }
  if (second > last) return edits;
  final indentation = findIndentation(
    _ChangedLineModel(model, first, firstText),
    second,
  );
  if (indentation == null) return edits;
  int widthAt(int line) =>
      widthOf(strings.getLeadingWhitespace(model.getLineContent(line)));
  final shift = widthOf(indentation) - widthAt(second);
  if (shift == 0) return edits;
  // Most lines have one of a few indentations.
  final shifted = <String, String>{};
  for (var line = second; line <= last; line++) {
    final content = model.getLineContent(line);
    final old = strings.getLeadingWhitespace(content);
    if (old.length == content.length) continue;
    final text = shifted[old] ??= indentationOf(widthOf(old) + shift);
    if (text != old && hasText(line)) {
      edits.add((range: Range(line, 1, line, old.length + 1), text: text));
    }
  }
  return edits;
}

/// Shows [_text] instead of the line [_lineNumber].
class const _ChangedLineModel(
  super.model,
  final int _lineNumber,
  final String _text,
) extends TextVirtualModel {
  @override
  String getLineContent(int lineNumber) =>
      lineNumber == _lineNumber ? _text : super.getLineContent(lineNumber);
}

/// Changes the indentation of a text that was pasted. The cursor stays beside what it
/// is at.
class AutoIndentOnPasteCommand(
  final List<IndentationEdit> _edits,
  final Selection _selection,
) implements ICommand {
  late final String _selectionId;

  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    for (final (:range, :text) in _edits) {
      builder.addEditOperation(range, text);
    }
    _selectionId = builder.trackSelection(
      _selection,
      trackPreviousOnEmpty: switch (_edits) {
        [(:final range, text: _)] when _selection.isEmpty =>
          range.startPosition == _selection.endPosition
              ? true
              : range.endPosition == _selection.startPosition
              ? false
              : null,
        _ => null,
      },
    );
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => helper.getTrackedSelection(_selectionId);
}
