import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../../../base/common/letter_case.dart';
import '../../../../base/common/search.dart';

/// What a match is replaced with.
@immutable
class ReplacePattern {
  /// Replaces with [pieces], one after the other.
  factory(List<ReplacePiece> pieces) => switch (pieces) {
    [] => const ReplacePattern.fromStaticValue(''),
    [StaticPiece(:final value)] => .fromStaticValue(value),
    _ => ._(null, .unmodifiable(pieces)),
  };

  /// Replaces with [value] as it is.
  const new fromStaticValue(String value) : this._(value, const []);

  const new _(this._staticValue, this._pieces);

  /// The text for every match, or null if it depends on the match.
  final String? _staticValue;
  final List<ReplacePiece> _pieces;

  /// Whether the replacement has something of the match.
  bool get hasReplacementPatterns => _staticValue == null;

  /// The text for a match with the groups [matches], of which the first is the whole
  /// match.
  ///
  /// With [preserveCase] a replacement that has nothing of the match itself takes its
  /// case.
  String buildReplaceString(
    List<String?>? matches, {
    bool preserveCase = false,
  }) {
    if (_staticValue case final value?) {
      return preserveCase
          ? buildReplaceStringWithCasePreserved(matches?.first, value)
          : value;
    }
    final result = StringBuffer();
    for (final piece in _pieces) {
      result.write(switch (piece) {
        StaticPiece(:final value) => value,
        MatchPiece() => piece._textOf(matches),
      });
    }
    return result.toString();
  }

  static const _equality = ListEquality<ReplacePiece>();

  @override
  bool operator ==(Object other) =>
      other is ReplacePattern &&
      other._staticValue == _staticValue &&
      _equality.equals(other._pieces, _pieces);

  @override
  int get hashCode => Object.hash(_staticValue, _equality.hash(_pieces));
}

/// A part of a [ReplacePattern].
@immutable
sealed class const ReplacePiece();

/// The same text for every match.
class const StaticPiece(final String value) extends ReplacePiece {
  @override
  bool operator ==(Object other) =>
      other is StaticPiece && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

/// What a change of case does to the characters of a match, one after the other.
enum CaseOperation {
  /// `\u`, for one character.
  upper,

  /// `\U`, for this one and all after it.
  upperAll,

  /// `\l`, for one character.
  lower,

  /// `\L`, for this one and all after it.
  lowerAll,
}

/// The group [matchIndex] of a match, or all of the match if that is 0, after
/// [caseOperations].
class const MatchPiece(
  final int matchIndex, [
  final List<CaseOperation> caseOperations = const [],
]) extends ReplacePiece {
  String _textOf(List<String?>? matches) {
    final text = _groupOf(matches);
    return caseOperations.isEmpty ? text : _changeCase(text);
  }

  /// A group that did not match is empty. If the expression has no group with this
  /// number, but one with its first digit, that one counts and the rest is text.
  String _groupOf(List<String?>? matches) {
    if (matches == null) return '';
    if (matchIndex < matches.length) return matches[matchIndex] ?? '';
    if (matchIndex >= 10 && matchIndex ~/ 10 < matches.length) {
      return '${matches[matchIndex ~/ 10] ?? ''}${matchIndex % 10}';
    }
    return '\$$matchIndex';
  }

  String _changeCase(String text) {
    final result = StringBuffer();
    var offset = 0;
    for (final operation in caseOperations) {
      if (offset == text.length) break;
      final end = switch (operation) {
        .upper || .lower =>
          offset +
              String.fromCharCode(text.substring(offset).runes.first).length,
        .upperAll || .lowerAll => text.length,
      };
      final change = switch (operation) {
        .upper || .upperAll => toUpperCase,
        .lower || .lowerAll => toLowerCase,
      };
      // Not of the part alone: at the end of a word there is another sigma.
      result.write(
        change(text).substring(
          change(text.substring(0, offset)).length,
          change(text.substring(0, end)).length,
        ),
      );
      offset = end;
    }
    result.write(text.substring(offset));
    return result.toString();
  }

  static const _equality = ListEquality<CaseOperation>();

  @override
  bool operator ==(Object other) =>
      other is MatchPiece &&
      other.matchIndex == matchIndex &&
      _equality.equals(other.caseOperations, caseOperations);

  @override
  int get hashCode => Object.hash(matchIndex, _equality.hash(caseOperations));
}

/// A `\` with what follows it, or a `$` that means something.
final _special = RegExp(r'\\[^]|\$(?:[$&0]|[1-9][0-9]?)');

/// Reads the replacement of a regular expression:
///
/// - `\n`, `\t`, `\\` are a line break, a tab and `\`.
/// - `\u`, `\U`, `\l`, `\L` change the case of the next group, see [CaseOperation].
/// - `$$` is `$`.
/// - `$&` and `$0` are the match, and `$1` to `$99` are its groups.
///
/// Everything else stays as it is.
ReplacePattern parseReplaceString(String replaceString) {
  final pieces = <ReplacePiece>[];
  final text = StringBuffer();
  var caseOperations = <CaseOperation>[];

  void endText() {
    if (text.isEmpty) return;
    pieces.add(StaticPiece(text.toString()));
    text.clear();
  }

  void addGroup(int matchIndex) {
    endText();
    pieces.add(MatchPiece(matchIndex, caseOperations));
    caseOperations = [];
  }

  var start = 0;
  for (final match in _special.allMatches(replaceString)) {
    text.write(replaceString.substring(start, match.start));
    start = match.end;
    switch (match[0]!) {
      case r'\\':
        text.write(r'\');
      case r'\n':
        text.write('\n');
      case r'\t':
        text.write('\t');
      case r'\u':
        caseOperations.add(.upper);
      case r'\U':
        caseOperations.add(.upperAll);
      case r'\l':
        caseOperations.add(.lower);
      case r'\L':
        caseOperations.add(.lowerAll);
      case r'$$':
        text.write(r'$');
      case r'$&':
        addGroup(0);
      case final sign when sign.startsWith(r'$'):
        addGroup(int.parse(sign.substring(1)));
      case final sign:
        text.write(sign);
    }
  }
  text.write(replaceString.substring(start));
  endText();
  return ReplacePattern(pieces);
}
