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

  /// How many columns the last line has moved that begins outside of a comment. What
  /// goes on of a comment that begins there moves with it.
  int _shift = 0;

  /// Indents the lines from [first] to [last], which are below those of all calls
  /// before.
  void reindent(int first, int last) {
    _model.tokenization.forceTokenization(last);
    final base = _findBase(first) ?? _firstLine;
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

      _proposed = _next;
      if (_rules.shouldDecrease(line, _next)) {
        _next = _converter.unshiftIndent(_next);
        _indentation = _converter.unshiftIndent(_indentation);
      }
      final isBlank = _isBlank(line);
      if (!isBlank && !_startsInComment(line)) {
        _shift = line < first || _leadingWhitespaceOf(line) == _next
            ? 0
            : _indent(
                line,
                normalizeIndentation(
                  _next,
                  _options.indentSize,
                  insertSpaces: _options.insertSpaces,
                ),
              );
      } else if (!isBlank && line >= first && _shift != 0) {
        _indent(
          line,
          generateIndent(
            _widthOf(_leadingWhitespaceOf(line)) + _shift,
            _options.tabSize,
            insertSpaces: _options.insertSpaces,
          ),
        );
      }
    }
  }

  /// Finds what follows from [_line] for the next one.
  void _goOn() {
    final proposed = _proposed;
    if (proposed == null) return;
    _proposed = null;
    if (_rules.shouldIgnore(_line)) return;
    if (_rules.shouldIncrease(_line, proposed)) {
      _next = _indentation = _converter.shiftIndent(_indentation);
    } else if (_rules.shouldIndentNextLine(_line, proposed)) {
      _next = _converter.shiftIndent(_next);
    } else {
      _next = _indentation;
    }
  }

  void _startAt(int base) {
    _line = base;
    _proposed = null;
    _shift = 0;
    _next = _indentation = _leadingWhitespaceOf(base);
    if (_increasesAfter(base)) {
      _next = _indentation = _converter.shiftIndent(_indentation);
    } else if (_rules.shouldIndentNextLine(base)) {
      _next = _converter.shiftIndent(_indentation);
    }
  }

  /// Gives [line] this [indentation], and returns how many columns it moves.
  int _indent(int line, String indentation) {
    final old = _leadingWhitespaceOf(line);
    if (old == indentation) return 0;
    edits.add(.replaceMove(Range(line, 1, line, old.length + 1), indentation));
    return _widthOf(indentation) - _widthOf(old);
  }

  String _leadingWhitespaceOf(int line) =>
      strings.getLeadingWhitespace(_model.getLineContent(line));

  int _widthOf(String indentation) => cursor_columns.visibleColumnFromColumn(
    indentation,
    indentation.length + 1,
    _options.tabSize,
  );

  bool _isBlank(int line) => _model.getLineFirstNonWhitespaceColumn(line) == 0;

  /// The first line that the rules do not ignore. Without one above that counts it is
  /// the base, and stays as it is.
  late final int _firstLine = () {
    final lineCount = _model.lineCount;
    var line = 1;
    while (line < lineCount && _rules.shouldIgnore(line)) {
      line++;
    }
    return line;
  }();

  /// The line above [first] from which its indentation follows. Null if there is none.
  ///
  /// It is the next one above that counts. If that is the single statement below a
  /// line such as `if (x)`, its indentation ends with it, and the base is the line
  /// that has the statement.
  int? _findBase(int first) {
    var base = _lineAbove(first);
    if (base == null || _increasesAfter(base) || _rules.shouldDecrease(base)) {
      return base;
    }
    for (
      var above = _lineAbove(base);
      above != null &&
          _rules.shouldIndentNextLine(above) &&
          !_increasesAfter(above);
      above = _lineAbove(above)
    ) {
      base = above;
    }
    return base;
  }

  bool _increasesAfter(int line) =>
      _increases[line] ??= _rules.shouldIncrease(line);

  /// The answers for the lines that may be a base, which are asked for twice.
  final Map<int, bool> _increases = {};

  /// What [_lineAbove] has found. With many cursors each line is looked at once.
  final Map<int, int?> _linesAbove = {};

  /// The next line above [line] that has text, that the rules do not ignore and that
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
      if (!_isBlank(i - 1) &&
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
