import '../../../../base/common/path.dart';
import '../../../../base/common/strings.dart';
import '../../../../base/common/uri.dart';
import '../../../../nls.dart';
import '../../../common/core/position.dart';
import '../../../common/core/selection.dart';
import '../../../common/languages/language_configuration_registry.dart';
import '../../../common/model.dart';
import 'snippet_environment.dart';
import 'snippet_parser.dart';

const _kNls = Nls('vs/editor/contrib/snippet/browser/snippetVariables');

/// The names of all variables that have a meaning. Each has the same as in VS Code.
const kKnownSnippetVariableNames = {
  'CURRENT_YEAR',
  'CURRENT_YEAR_SHORT',
  'CURRENT_MONTH',
  'CURRENT_DATE',
  'CURRENT_HOUR',
  'CURRENT_MINUTE',
  'CURRENT_SECOND',
  'CURRENT_MILLISECOND',
  'CURRENT_DAY_NAME',
  'CURRENT_DAY_NAME_SHORT',
  'CURRENT_MONTH_NAME',
  'CURRENT_MONTH_NAME_SHORT',
  'CURRENT_SECONDS_UNIX',
  'CURRENT_MILLISECONDS_UNIX',
  'CURRENT_TIMEZONE_OFFSET',
  'CURRENT_TIMEZONE_NAME',
  'SELECTION',
  'CLIPBOARD',
  'TM_SELECTED_TEXT',
  'TM_CURRENT_LINE',
  'TM_CURRENT_WORD',
  'TM_LINE_INDEX',
  'TM_LINE_NUMBER',
  'TM_FILENAME',
  'TM_FILENAME_BASE',
  'TM_DIRECTORY',
  'TM_DIRECTORY_BASE',
  'TM_FILEPATH',
  // From 0 on, and from 1 on.
  'CURSOR_INDEX',
  'CURSOR_NUMBER',
  'RELATIVE_FILEPATH',
  'BLOCK_COMMENT_START',
  'BLOCK_COMMENT_END',
  'LINE_COMMENT',
  'WORKSPACE_NAME',
  'WORKSPACE_FOLDER',
  'RANDOM',
  'RANDOM_HEX',
  'UUID',
};

/// Asks one after the other until one knows a variable.
class CompositeSnippetVariableResolver(final List<IVariableResolver> _delegates)
    implements IVariableResolver {
  @override
  String? resolve(Variable variable) {
    for (final delegate in _delegates) {
      if (delegate.resolve(variable) case final value?) return value;
    }
    return null;
  }
}

/// A text over which the user has typed, and whether it had several lines.
typedef OvertypedText = ({String text, bool isMultiline});

/// What is at a cursor.
class SelectionBasedVariableResolver(
  final ITextModel _model,
  final Selection _selection,
  final int _selectionIndex, {

  /// What was selected at the cursor with an index before the user typed over it.
  final OvertypedText? Function(int selectionIndex)? _overtyped,
}) implements IVariableResolver {
  @override
  String? resolve(Variable variable) => switch (variable.name) {
    'SELECTION' || 'TM_SELECTED_TEXT' => _selectedTextFor(variable),
    'TM_CURRENT_LINE' => _model.getLineContent(_selection.positionLineNumber),
    'TM_CURRENT_WORD' => switch (_model
        .getWordAtPosition(
          Position(_selection.positionLineNumber, _selection.positionColumn),
        )
        ?.word) {
      '' => null,
      final word => word,
    },
    'TM_LINE_INDEX' => '${_selection.positionLineNumber - 1}',
    'TM_LINE_NUMBER' => '${_selection.positionLineNumber}',
    'CURSOR_INDEX' => '$_selectionIndex',
    'CURSOR_NUMBER' => '${_selectionIndex + 1}',
    _ => null,
  };

  String? _selectedTextFor(Variable variable) {
    var text = _model.getValueInRange(_selection);
    var isMultiline = _selection.startLineNumber != _selection.endLineNumber;
    if (text.isEmpty) {
      final overtyped = _overtyped?.call(_selectionIndex);
      if (overtyped == null || overtyped.text.isEmpty) return null;
      (:text, :isMultiline) = overtyped;
    }
    if (!isMultiline) return text;
    final indentation = _indentationFor(variable);
    return indentation.isEmpty
        ? text
        : text.replaceAllMapped(
            _lineEnding,
            (match) => '${match[0]}$indentation',
          );
  }

  static final _lineEnding = RegExp(r'\r\n|\r|\n');

  /// What the lines after the first need to stand as deep as the line of [variable].
  String _indentationFor(Variable variable) {
    final indentation = variable.indentation;
    if (variable.isOnFirstLine) return indentation;
    final there = getLeadingWhitespace(
      _model.getLineContent(_selection.startLineNumber),
      0,
      _selection.startColumn - 1,
    );
    return indentation.substring(commonPrefixLength(indentation, there));
  }
}

/// The file that a text is of.
class ModelBasedVariableResolver(
  final SnippetEnvironment _environment,
  final ITextModel _model,
) implements IVariableResolver {
  @override
  String? resolve(Variable variable) => switch (variable.name) {
    'TM_FILENAME' => _nameOf(_model.uri),
    'TM_FILENAME_BASE' => switch (_nameOf(_model.uri)) {
      final name when name.lastIndexOf('.') > 0 => name.substring(
        0,
        name.lastIndexOf('.'),
      ),
      final name => name,
    },
    'TM_DIRECTORY' => switch (_directory) {
      null => '',
      final directory => _environment.labelOf(directory, isRelative: false),
    },
    'TM_DIRECTORY_BASE' => switch (_directory) {
      null => '',
      final directory => _nameOf(directory),
    },
    'TM_FILEPATH' => _environment.labelOf(_model.uri, isRelative: false),
    'RELATIVE_FILEPATH' => _environment.labelOf(_model.uri, isRelative: true),
    _ => null,
  };

  static String _nameOf(ResourceUri uri) =>
      PathStyle.platform.basename(uri.fsPath);

  /// Null if the name of the file is all that there is.
  late final ResourceUri? _directory = () {
    final path = _model.uri.path;
    final end = path.lastIndexOf('/');
    if (end < 0) return null;
    final directory = path.substring(0, end);
    // That of a drive, `/c:`, is the one in which a program is without its slash.
    final isRoot = directory.isEmpty || directory.endsWith(':');
    return _model.uri.copyWith(path: isRoot ? '$directory/' : directory);
  }();
}

/// What an insertion knows of the clipboard, for all cursors.
class SnippetClipboard(
  final String? _text, {
  required final int _selectionCount,

  /// Whether each cursor gets a line of its own if there are as many lines as cursors.
  required final bool _isSpread,
}) {
  late final List<String>? _lines = () {
    if (!_isSpread || _text == null) return null;
    final lines = [
      for (final line in splitLines(_text))
        if (!isFalsyOrWhitespace(line)) line,
    ];
    return lines.length == _selectionCount ? lines : null;
  }();

  String? textFor(int selectionIndex) =>
      _text == null || _text.isEmpty ? null : _lines?[selectionIndex] ?? _text;
}

class ClipboardBasedVariableResolver(
  final SnippetClipboard _clipboard,
  final int _selectionIndex,
) implements IVariableResolver {
  @override
  String? resolve(Variable variable) =>
      variable.name == 'CLIPBOARD' ? _clipboard.textFor(_selectionIndex) : null;
}

/// The comments of the language at a cursor.
class CommentBasedVariableResolver(
  final ITextModel _model,
  final Selection _selection,
  final ILanguageConfigurationService _languageConfigurations,
) implements IVariableResolver {
  @override
  String? resolve(Variable variable) => switch (switch (variable.name) {
    'LINE_COMMENT' => _comments?.lineCommentToken,
    'BLOCK_COMMENT_START' => _comments?.blockCommentStartToken,
    'BLOCK_COMMENT_END' => _comments?.blockCommentEndToken,
    _ => null,
  }) {
    '' => null,
    final comment => comment,
  };

  late final CommentsConfiguration? _comments = _languageConfigurations
      .getLanguageConfiguration(
        _model.getLanguageIdAtPosition(
          _selection.selectionStartLineNumber,
          _selection.selectionStartColumn,
        ),
      )
      .comments;
}

/// The time at which it is made.
class TimeBasedVariableResolver(final SnippetEnvironment _environment)
    implements IVariableResolver {
  static const _days = [
    ...['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'],
    'Sunday',
  ];

  static const _months = [
    ...['January', 'February', 'March', 'April', 'May', 'June', 'July'],
    ...['August', 'September', 'October', 'November', 'December'],
  ];

  static String _long(String name) => _kNls.localize(name, name);

  static String _short(String name) =>
      _kNls.localize('${name}Short', name.substring(0, 3));

  final DateTime _date = _environment.now();

  @override
  String? resolve(Variable variable) => switch (variable.name) {
    'CURRENT_YEAR' => '${_date.year}',
    'CURRENT_YEAR_SHORT' => _pad(_date.year % 100, 2),
    'CURRENT_MONTH' => _pad(_date.month, 2),
    'CURRENT_DATE' => _pad(_date.day, 2),
    'CURRENT_HOUR' => _pad(_date.hour, 2),
    'CURRENT_MINUTE' => _pad(_date.minute, 2),
    'CURRENT_SECOND' => _pad(_date.second, 2),
    'CURRENT_MILLISECOND' => _pad(_date.millisecond, 3),
    'CURRENT_DAY_NAME' => _long(_days[_date.weekday - 1]),
    'CURRENT_DAY_NAME_SHORT' => _short(_days[_date.weekday - 1]),
    'CURRENT_MONTH_NAME' => _long(_months[_date.month - 1]),
    'CURRENT_MONTH_NAME_SHORT' => _short(_months[_date.month - 1]),
    'CURRENT_SECONDS_UNIX' =>
      '${(_date.millisecondsSinceEpoch / 1000).floor()}',
    'CURRENT_MILLISECONDS_UNIX' => '${_date.millisecondsSinceEpoch}',
    'CURRENT_TIMEZONE_OFFSET' => _offset,
    'CURRENT_TIMEZONE_NAME' => _environment.timeZoneName,
    _ => null,
  };

  static String _pad(int value, int length) => '$value'.padLeft(length, '0');

  String get _offset {
    final minutes = _date.timeZoneOffset.inMinutes;
    final sign = minutes < 0 ? '-' : '+';
    return '$sign${_pad(minutes.abs() ~/ 60, 2)}:${_pad(minutes.abs() % 60, 2)}';
  }
}

/// The folder that is open.
class WorkspaceBasedVariableResolver(final SnippetEnvironment _environment)
    implements IVariableResolver {
  @override
  String? resolve(Variable variable) => switch (variable.name) {
    'WORKSPACE_NAME' => _environment.workspace?.name,
    'WORKSPACE_FOLDER' => _environment.workspace?.folder,
    _ => null,
  };
}

/// Another text for each place.
class RandomBasedVariableResolver(final SnippetEnvironment _environment)
    implements IVariableResolver {
  @override
  String? resolve(Variable variable) => switch (variable.name) {
    'RANDOM' => _environment.randomBelow(1000000).toString().padLeft(6, '0'),
    'RANDOM_HEX' =>
      _environment.randomBelow(1 << 24).toRadixString(16).padLeft(6, '0'),
    'UUID' => _environment.uuid(),
    _ => null,
  };
}
