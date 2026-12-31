import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../../base/common/strings.dart' as strings;
import '../../../common/core/cursor_columns.dart' as cursor_columns;
import '../../../common/core/edit_operation.dart';
import '../../../common/core/misc/indentation.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/encoded_token_attributes.dart';
import '../../../common/languages/auto_indent.dart';
import '../../../common/languages/language_configuration_registry.dart';
import '../../../common/languages/supports/indentation_line_processor.dart';
import '../../../common/model.dart';
import 'indent_utils.dart';

/// The edits that indent all lines of [model] by the rules of its language. The first
/// line stays, and the others follow from it.
///
/// Lines without text stay as they are, and so do those that begin inside of a string.
/// A comment of several lines keeps its form and moves with the line where it begins.
/// Without a tokenizer for the language nobody knows where these are.
List<SingleEditOperation> reindentLines(
  ITextModel model,
  ILanguageConfigurationService configurations,
) =>
    (_Reindenter.of(
      model,
      configurations,
    )?..reindent(1, model.lineCount))?.edits ??
    const [];

/// The edits that indent the lines of [selections] as [reindentLines] does if the
/// lines above them are right.
List<SingleEditOperation> reindentSelectedLines(
  ITextModel model,
  ILanguageConfigurationService configurations,
  List<Selection> selections,
) {
  final reindenter = _Reindenter.of(model, configurations);
  if (reindenter == null) return const [];
  for (final (:first, :last) in _blocksOf(selections)) {
    reindenter.reindent(first, last);
  }
  return reindenter.edits;
}

/// The lines of [selections] in the order of the text. Those that touch are one
/// block, because each line follows from the one above.
List<({int first, int last})> _blocksOf(List<Selection> selections) {
  final blocks = <({int first, int last})>[];
  for (final selection in selections.sorted(Range.compareRangesUsingStarts)) {
    final first = selection.startLineNumber;
    final last = first < selection.endLineNumber && selection.endColumn == 1
        ? selection.endLineNumber - 1
        : selection.endLineNumber;
    if (blocks.lastOrNull case final block? when first <= block.last + 1) {
      blocks.last = (first: block.first, last: math.max(block.last, last));
    } else {
      blocks.add((first: first, last: last));
    }
  }
  return blocks;
}

/// Finds new indentations from the first line to the last. The text must not change
/// in the meantime.
class _Reindenter._(
  final ITextModel _model,
  final ProcessedIndentRulesSupport _rules,
) {
  /// Null if the language of [model] has no rules.
  static _Reindenter? of(
    ITextModel model,
    ILanguageConfigurationService configurations,
  ) => switch (configurations
      .getLanguageConfiguration(model.languageId)
      .indentRulesSupport) {
    null => null,
    final rules => _Reindenter._(
      model,
      ProcessedIndentRulesSupport(
        TextVirtualModel(model),
        rules,
        configurations,
      ),
    ),
  };

  final _options = _model.options;
  final int _lineCount = _model.lineCount;
  late final _converter = IndentConverter(
    tabSize: _options.tabSize,
    indentSize: _options.indentSize,
    insertSpaces: _options.insertSpaces,
  );

  /// In the order of the text, with one for each line at most.
  final List<SingleEditOperation> edits = [];

  /// The last line that was looked at.
  int _line = 0;

  /// The indentation that was meant for [_line], if what follows from it for the next
  /// line is not known yet. The last selected line needs no answer.
  String? _proposed;

  /// The indentation that goes on in the lines below [_line].
  String _indentation = '';

  /// That of the next line. It is another one below a line such as `if (x)`, which
  /// indents only that one.
  String _next = '';

  /// The line whose statement is still to come, such as `if (x)`, with its indentation.
  /// A block that begins with `{` in the next line has the same one.
  ///
  /// If the line also ends a block, it can be the `} while (x)` of a `do` without a
  /// semicolon, which has no statement below it.
  ({String indentation, bool endsBlock})? _open;

  /// How many columns a comment moves that began in a line before and goes on.
  int _shift = 0;

  /// Indents the lines from [first] to [last], which are below those of all calls
  /// before.
  void reindent(int first, int last) {
    _model.tokenization.forceTokenization(last);
    final base = _lineAbove(first) ?? _firstLine;
    if (base >= last) return;
    // Otherwise what is known already goes on. So many cursors below the same line,
    // such as in a long comment, take no more time than one.
    if (base > _line) _startAt(base);
    while (_line < last) {
      _goOn();
      final line = ++_line;
      if (_startsInString(line)) {
        _shift = 0;
        continue;
      }

      if (_open case (:final indentation, endsBlock: _)
          when _beginsBlock(line)) {
        _next = indentation;
      }
      _proposed = _next;
      if (_rules.shouldDecrease(line, _next)) {
        _next = _converter.unshiftIndent(_next);
        _indentation = _converter.unshiftIndent(_indentation);
      }
      if (_isBlank(line)) continue;
      if (!_startsInComment(line)) {
        _shift = line < first ? 0 : _limitShift(_indent(line), line);
      } else if (line >= first && _shift != 0) {
        _replaceIndentation(
          line,
          generateIndent(
            _widthOf(line) + _shift,
            _options.tabSize,
            insertSpaces: _options.insertSpaces,
          ),
        );
      }
    }
  }

  /// Limits the [shift] of the comment that begins in the line [start], so that its
  /// lines keep their form when there is less room for one of them, selected or not.
  int _limitShift(int shift, int start) {
    var result = shift;
    for (var line = start + 1; line <= _lineCount && result < 0; line++) {
      _model.tokenization.forceTokenization(line);
      if (_isBlank(line)) continue;
      if (!_startsInComment(line)) break;
      result = math.max(result, -_widthOf(line));
    }
    return result;
  }

  /// Finds what follows from [_line] for the next one.
  void _goOn() {
    final proposed = _proposed;
    if (proposed == null) return;
    _proposed = null;
    if (_isBlank(_line)) {
      if (_open case (indentation: _, endsBlock: true)) {
        _open = null;
        _next = _indentation;
      }
      return;
    }
    if (_rules.shouldIgnore(_line)) return;
    if (_rules.shouldIncrease(_line, proposed)) {
      _open = null;
      _next = _indentation = _converter.shiftIndent(_indentation);
    } else if (!_hasCode(_line) && !_rules.shouldDecrease(_line, proposed)) {
      // The statement of a line such as `if (x)` is still to come after a comment. One
      // that ends something, as `-->` does by the rules of HTML, counts as code.
    } else if (_rules.shouldIndentNextLine(_line, proposed)) {
      _open = (
        indentation: _baseIndentationOf(_line),
        endsBlock: _rules.shouldDecrease(_line, proposed),
      );
      _next = _converter.shiftIndent(_next);
    } else {
      _open = null;
      _next = _indentation;
    }
  }

  /// Goes on from [base] as if the lines above the next one were right.
  void _startAt(int base) {
    _line = base;
    _proposed = null;
    _shift = 0;
    _open = null;
    final own = _baseIndentationOf(base);
    if (_rules.shouldIncrease(base)) {
      _next = _indentation = _converter.shiftIndent(own);
      return;
    }
    // The indentation of a single statement below a line such as `if (x)` ends with
    // it, and that of the line which has the statement goes on.
    _indentation = _baseIndentationOf(_outerLine(base));
    _next = _indentation;
    if (_rules.shouldIndentNextLine(base)) {
      _next = _converter.shiftIndent(own);
      if (_hasCode(base)) {
        _open = (indentation: own, endsBlock: _rules.shouldDecrease(base));
      }
    }
  }

  /// The indentation of a line above the next one, with what an edit makes of it.
  String _baseIndentationOf(int line) {
    // White space alone, which nobody sees, moves no other line.
    if (_isBlank(line)) return '';
    var start = 0;
    var end = edits.length;
    while (start < end) {
      final middle = (start + end) ~/ 2;
      final edit = edits[middle];
      switch (edit.range.startLineNumber - line) {
        case 0:
          return edit.text!;
        case < 0:
          start = middle + 1;
        case _:
          end = middle;
      }
    }
    return _leadingWhitespaceOf(line);
  }

  /// Whether [line] begins with a brace that belongs to the line above it, as `{` below
  /// `if (x)`.
  bool _beginsBlock(int line) =>
      !_startsInComment(line) &&
      _model
          .getLineContent(line)
          .startsWith('{', _leadingWhitespaceOf(line).length);

  /// Gives [line] the indentation that it should have, and returns how many columns it
  /// moves.
  int _indent(int line) {
    if (_leadingWhitespaceOf(line) == _next) return 0;
    final indentation = normalizeIndentation(
      _next,
      _options.indentSize,
      insertSpaces: _options.insertSpaces,
    );
    _replaceIndentation(line, indentation);
    return _columnsOf(indentation) - _widthOf(line);
  }

  void _replaceIndentation(int line, String indentation) {
    final old = _leadingWhitespaceOf(line);
    if (old == indentation) return;
    edits.add(.replaceMove(Range(line, 1, line, old.length + 1), indentation));
  }

  String _leadingWhitespaceOf(int line) =>
      strings.getLeadingWhitespace(_model.getLineContent(line));

  int _widthOf(int line) => _columnsOf(_leadingWhitespaceOf(line));

  int _columnsOf(String indentation) => cursor_columns.visibleColumnFromColumn(
    indentation,
    indentation.length + 1,
    _options.tabSize,
  );

  bool _isBlank(int line) => _model.getLineFirstNonWhitespaceColumn(line) == 0;

  /// Whether [line] has more than white space and comments.
  bool _hasCode(int line) {
    if (_isBlank(line)) return false;
    final tokens = _model.tokenization.getLineTokens(line);
    for (var i = 0; i < tokens.count; i++) {
      if (tokens.getStandardTokenType(i) != .comment &&
          tokens.getTokenText(i).trim().isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  /// The first line that the rules do not ignore. Without one above that counts it is
  /// the base, and stays as it is.
  late final int _firstLine = () {
    var line = 1;
    while (line < _lineCount && _rules.shouldIgnore(line)) {
      line++;
    }
    return line;
  }();

  /// The first of the lines that each indent only the next one, down to [line], or
  /// [line] if the one above it is another one or [line] ends a block.
  int _outerLine(int line) {
    final passed = <int>[];
    var result = line;
    while (true) {
      if (_outerLines[result] case final known?) {
        result = known;
        break;
      }
      passed.add(result);
      // Its indentation is that of the line where it began, not of the one above.
      if (_rules.shouldDecrease(result)) break;
      final above = _lineAbove(result);
      if (above == null ||
          !_rules.shouldIndentNextLine(above) ||
          _rules.shouldIncrease(above)) {
        break;
      }
      result = above;
    }
    for (final i in passed) {
      _outerLines[i] = result;
    }
    return result;
  }

  /// What [_outerLine] has found.
  final Map<int, int> _outerLines = {};

  /// What [_lineAbove] has found. With many cursors each line is looked at once.
  final Map<int, int?> _linesAbove = {};

  /// The next line above [line] that has code, that the rules do not ignore and that
  /// does not begin inside of a string or a comment.
  int? _lineAbove(int line) {
    final passed = <int>[];
    int? result;
    for (var i = line; ; i--) {
      if (_linesAbove.containsKey(i)) {
        result = _linesAbove[i];
        break;
      }
      passed.add(i);
      if (i == 1) break;
      if (_hasCode(i - 1) &&
          !_rules.shouldIgnore(i - 1) &&
          !_startsInString(i - 1) &&
          !_startsInComment(i - 1)) {
        result = i - 1;
        break;
      }
    }
    for (final i in passed) {
      _linesAbove[i] = result;
    }
    return result;
  }

  /// Whether a change of the indentation of [line] would change a string.
  bool _startsInString(int line) {
    final text = _model.getLineContent(line);
    final isString = _firstTokenOf(line) == .string;
    if (text.isNotEmpty && !isString) return false;
    if (isString && strings.getLeadingWhitespace(text).isNotEmpty) return true;
    // A string can also begin here, and an empty line has no token that says it.
    return _firstTokenOfText(' $text', line) == .string;
  }

  /// Whether a comment of a line above goes on in [line].
  bool _startsInComment(int line) =>
      _firstTokenOf(line) == .comment &&
      // Not if another text in its place is no comment.
      _firstTokenOfText('x', line) == .comment;

  StandardTokenType _firstTokenOf(int line) =>
      _model.tokenization.getLineTokens(line).getStandardTokenType(0);

  /// The type of [text] in the place of the line [line]. Null without a tokenizer.
  StandardTokenType? _firstTokenOfText(String text, int line) => _model
      .tokenization
      .tokenizeLinesAt(line, [text])
      ?.first
      .getStandardTokenType(0);
}
