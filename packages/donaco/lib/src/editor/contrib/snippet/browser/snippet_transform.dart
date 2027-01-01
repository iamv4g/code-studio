import 'dart:math';

import '../../../../base/common/letter_case.dart';
import '../../../../base/common/strings.dart';
import 'bounded_expression.dart';

/// What a snippet makes of the text of a placeholder or a variable: it looks for an
/// expression in it and puts [parts] in the place of what it finds.
class Transform._(
  final RegExp expression,
  final List<TransformPart> parts, {

  /// The flag `g`: every match, and not only the first.
  required final bool isGlobal,

  /// The flag `y`: only what begins where the last match ended.
  required final bool isSticky,
}) {
  /// Null if [pattern] is not valid, or not with [flags], which are those of JavaScript.
  static Transform? of(
    String pattern,
    List<TransformPart> parts, {
    String flags = '',
  }) {
    final isValid =
        flags.split('').every('dgimsuvy'.contains) &&
        flags.split('').toSet().length == flags.length &&
        !(flags.contains('u') && flags.contains('v'));
    if (!isValid || !_isHarmless(pattern)) return null;
    try {
      return ._(
        RegExp(
          pattern,
          multiLine: flags.contains('m'),
          caseSensitive: !flags.contains('i'),
          // Dart does not know `v`, which most of all is a newer `u`.
          unicode: flags.contains('u') || flags.contains('v'),
          dotAll: flags.contains('s'),
        ),
        .unmodifiable(parts),
        isGlobal: flags.contains('g'),
        isSticky: flags.contains('y'),
      );
    } on FormatException {
      return null;
    }
  }

  /// This one with [change] made to the texts that it brings itself.
  Transform withTexts(String Function(String text) change) => ._(
    expression,
    [
      for (final part in parts)
        switch (part) {
          TransformText(:final value) => TransformText(change(value)),
          FormatString(:final ifValue, :final elseValue) => FormatString(
            part.index,
            shorthandName: part.shorthandName,
            ifValue: ifValue == null ? null : change(ifValue),
            elseValue: elseValue == null ? null : change(elseValue),
          ),
        },
    ],
    isGlobal: isGlobal,
    isSticky: isSticky,
  );

  static const _maxPatternLength = 10000;
  static const _maxNesting = 100;

  /// Reading an expression can go as deep as its groups do.
  static bool _isHarmless(String pattern) {
    if (pattern.length > _maxPatternLength) return false;
    var depth = 0;
    var isInClass = false;
    for (var i = 0; i < pattern.length; i++) {
      switch (pattern[i]) {
        case r'\':
          i++;
        case '[':
          isInClass = true;
        case ']':
          isInClass = false;
        case '(' when !isInClass:
          if (++depth > _maxNesting) return false;
        case ')' when !isInClass:
          depth--;
      }
    }
    return true;
  }

  late final BoundedExpression? _expression = .of(expression);

  /// Whether something has to be done also without a match.
  late final bool _hasElse = parts.any(
    (part) => part is FormatString && (part.elseValue ?? '').isNotEmpty,
  );

  /// The text from which a snippet reads this.
  String toTextmateString() {
    // Written like that, the slash does not end the expression.
    final pattern = expression.pattern.replaceAllMapped(
      _escapeOrSlash,
      (match) => match[0] == '/' ? r'\/' : match[0]!,
    );
    final flags = [
      if (!expression.isCaseSensitive) 'i',
      if (isGlobal) 'g',
      if (expression.isMultiLine) 'm',
      if (expression.isDotAll) 's',
      if (expression.isUnicode) 'u',
      if (isSticky) 'y',
    ].join();
    final format = parts.map((part) => part.toTextmateString()).join();
    return '/$pattern/$format/$flags';
  }

  static final _escapeOrSlash = RegExp(r'\\[^]|/');
}

/// Makes the [Transform]s of one action, in the time that a user does not notice.
///
/// A snippet comes from outside, and its expressions can take for ever. What is not done in
/// time leaves its text as it is, and so does what would be too long.
class TransformRunner({
  var int _stepsLeft = 2000000,

  /// A long text takes more, 8 for each character, but not again for each transform.
  var int _moreSteps = 16000000,
  var int _charactersLeft = 1 << 24,
}) {
  /// At many cursors it is often the same.
  final Map<(Transform, String), String?> _results = {};

  String run(Transform transform, String value) {
    final key = (transform, value);
    final result = _results.containsKey(key)
        ? _results[key]
        : _results[key] = _run(transform, value);
    if (result == null || result.length > _charactersLeft) return value;
    _charactersLeft -= result.length;
    return result;
  }

  /// Null if it takes too long or gets too long.
  String? _run(Transform transform, String value) {
    final Transform(:isGlobal, :isSticky, :_expression) = transform;
    if (_expression == null) return null;
    final more = min(8 * value.length, _moreSteps);
    _moreSteps -= more;
    _stepsLeft += more;
    final result = StringBuffer();
    var done = 0;
    var start = 0;
    var didMatch = false;
    while (start <= value.length) {
      final found = _expression.find(
        value,
        start,
        limit: _stepsLeft,
        isSticky: isSticky,
      );
      if (found == null) {
        _stepsLeft = 0;
        return null;
      }
      _stepsLeft -= found.steps;
      final match = found.match;
      if (match == null) break;
      final [matchStart, matchEnd, ...] = match;
      didMatch = true;
      result.write(value.substring(done, matchStart));
      if (!_replace(transform, value, match, result)) return null;
      start = done = matchEnd;
      if (matchStart == matchEnd) {
        start += transform.expression.isUnicode && isPairAt(value, start)
            ? 2
            : 1;
      }
      if (!isGlobal) break;
    }
    if (!didMatch && transform._hasElse) {
      return _replace(transform, value, null, result)
          ? result.toString()
          : null;
    }
    result.write(value.substring(done));
    return result.toString();
  }

  /// Writes what takes the place of [match] in [text]. False if it takes too long or gets
  /// too long.
  bool _replace(
    Transform transform,
    String text,
    ExpressionMatch? match,
    StringBuffer result,
  ) {
    for (final part in transform.parts) {
      _stepsLeft--;
      switch (part) {
        case TransformText(:final value):
          result.write(value);
        case FormatString(:final index):
          String? group;
          if (match != null &&
              2 * index < match.length &&
              match[2 * index] >= 0) {
            group = text.substring(match[2 * index], match[2 * index + 1]);
            _stepsLeft -= part.changesCase
                ? 4 * group.length
                : group.length ~/ 8;
          }
          if (_stepsLeft >= 0) result.write(part.resolve(group));
      }
      if (_stepsLeft < 0) {
        _stepsLeft = 0;
        return false;
      }
      if (result.length > _charactersLeft) return false;
    }
    return true;
  }
}

/// A part of what takes the place of a match.
sealed class const TransformPart() {
  String toTextmateString();
}

/// The same text for every match.
class const TransformText(final String value) extends TransformPart {
  @override
  String toTextmateString() =>
      value.replaceAllMapped(_special, (match) => '\\${match[0]}');

  static final _special = RegExp(r'[\\/]');
}

/// The group [index] of a match, with its case changed or another text in its place.
class const FormatString(
  final int index, {

  /// The name of a change, such as `upcase`. One that is not known changes nothing.
  final String? shorthandName,

  /// What counts if the group has a text.
  final String? ifValue,

  /// What counts if it has none.
  final String? elseValue,
}) extends TransformPart {
  /// Nothing in here takes longer than the text is long.
  String Function(String value)? get _change => switch (shorthandName) {
    'upcase' => toUpperCase,
    'downcase' => toLowerCase,
    'capitalize' => _capitalize,
    'pascalcase' => _toPascalCase,
    'camelcase' => _toCamelCase,
    'kebabcase' => _toKebabCase,
    'snakecase' => _toSnakeCase,
    _ => null,
  };

  bool get changesCase => _change != null;

  String resolve(String? value) {
    value ??= '';
    if (_change case final change?) return change(value);
    return value.isEmpty ? elseValue ?? '' : ifValue ?? value;
  }

  // For scripts without case, those that go by words change nothing.

  static String _capitalize(String word) =>
      word.isEmpty ? '' : toUpperCase(word.substring(0, 1)) + word.substring(1);

  static String _toPascalCase(String value) {
    final words = _words.allMatches(value);
    return words.isEmpty
        ? value
        : words.map((word) => _capitalize(word[0]!)).join();
  }

  static String _toCamelCase(String value) {
    final first = _words.firstMatch(value);
    if (first == null) return value;
    final rest = value.substring(first.end);
    return toLowerCase(value.substring(first.start, first.start + 1)) +
        value.substring(first.start + 1, first.end) +
        (_words.hasMatch(rest) ? _toPascalCase(rest) : '');
  }

  static final _words = RegExp(r'[\p{L}0-9]+', unicode: true);

  static String _toKebabCase(String value) {
    if (!_words.hasMatch(value)) return value;
    // VS Code leaves signs in a text only if it finds no word there, as in `C++`.
    final text = _withoutOuterLines(value.trim());
    if (!_hasKebabWord.hasMatch(text)) {
      return [
        for (final word in text.split(_kebabGaps))
          if (word.isNotEmpty) toLowerCase(word),
      ].join('-');
    }
    final words = [
      for (final match in _wordsByCase.allMatches(value))
        if ((match[1], match[2]) case (final capitals?, _?)) ...[
          // The last one belongs to the word behind it: `HTMLPage`.
          ?_withoutLast(capitals),
          match[0]!.substring(capitals.length - _lastLength(capitals)),
        ] else
          match[0]!,
    ];
    return words.map(toLowerCase).join('-');
  }

  /// For a [text] with a letter or a digit.
  static String _withoutOuterLines(String text) {
    var start = 0;
    var end = text.length;
    while (text[start] == '_') {
      start++;
    }
    while (text[end - 1] == '_') {
      end--;
    }
    return text.substring(start, end);
  }

  static final _kebabGaps = RegExp(r'[\s_-]+');
  static final _hasKebabWord = RegExp(
    r'\p{Ll}|[0-9]|\p{Lu}(?=[\s_-]|$)',
    unicode: true,
  );

  static final _wordsByCase = RegExp(
    r'(\p{Lu}+)(\p{Ll}+)?[0-9]*|\p{Ll}+[0-9]*|[^\p{Lu}\p{Ll}\P{L}]+[0-9]*|[0-9]+',
    unicode: true,
  );

  static int _lastLength(String text) =>
      isLowSurrogate(text.codeUnitAt(text.length - 1)) ? 2 : 1;

  static String? _withoutLast(String text) {
    final length = text.length - _lastLength(text);
    return length == 0 ? null : text.substring(0, length);
  }

  static String _toSnakeCase(String value) => toLowerCase(
    value
        .replaceAllMapped(_caseChange, (match) => '${match[1]}_${match[2]}')
        .replaceAll(_gaps, '_'),
  );

  static final _caseChange = RegExp(r'(\p{Ll})(\p{Lu})', unicode: true);
  static final _gaps = RegExp(r'[\s\-]+');

  @override
  String toTextmateString() {
    String escape(String value) =>
        value.replaceAllMapped(_special, (match) => '\\${match[0]}');

    final ifText = escape(ifValue ?? '');
    final elseText = escape(elseValue ?? '');
    final change = switch (shorthandName) {
      final name? when name.isNotEmpty => ':/$name',
      _ when ifText.isNotEmpty && elseText.isNotEmpty => ':?$ifText:$elseText',
      _ when ifText.isNotEmpty => ':+$ifText',
      _ when elseText.isNotEmpty => ':-$elseText',
      _ => '',
    };
    return '\${$index$change}';
  }

  static final _special = RegExp(r'[$}\\]');
}
