import 'dart:typed_data';

import '../../../common/model/text_model_search.dart';
import 'replace_pattern.dart';

/// Runs an [ExpressionSearch] where it does not hold up the user.
abstract interface class IExpressionSearcher {
  IRunningSearch start(ExpressionSearch search);
}

/// A search that [IExpressionSearcher.start] has begun.
abstract interface class IRunningSearch {
  /// Null if it broke off. It never completes after [stop].
  Future<FoundPlaces?> get result;

  /// Ends it at once, also in the middle of a [RegExp].
  void stop();
}

/// A search for an expression in the whole of a text.
///
/// It is only data and does not need the editor, so that another isolate can [run] it.
class const ExpressionSearch(
  final SearchParams params, {
  required final String text,

  /// The parts of [text] to search in, from where to where, in its order.
  required final List<(int, int)> scopes,

  /// If it is given, [FoundPlaces.replacements] are too.
  final ReplacePattern? replacement,
  final bool preserveCase = false,

  /// Only the match that begins there is wanted.
  final int? onlyAt,
}) {
  /// Finds the same as `ITextModel.findMatches`.
  FoundPlaces run() {
    final result = FoundPlaces(
      replacements: replacement == null ? null : <String>[],
    );
    if (params.parseSearchRequest() case final data?) {
      final searcher = Searcher(data.wordSeparators, data.regex);
      for (final (start, end) in scopes) {
        data.regex.isMultiLine
            ? _findOverLines(searcher, start, end, result)
            : _findInLines(searcher, start, end, result);
      }
    }
    return result;
  }

  void _findInLines(Searcher searcher, int start, int end, FoundPlaces result) {
    for (var line = start; !_isDone(result);) {
      final lineFeed = text.indexOf('\n', line);
      final isLast = lineFeed < 0 || lineFeed >= end;
      final lineEnd = isLast
          ? end
          : lineFeed > line && text.codeUnitAt(lineFeed - 1) == _carriageReturn
          ? lineFeed - 1
          : lineFeed;
      for (final match in searcher.matchesIn(text.substring(line, lineEnd))) {
        _add(result, line + match.start, line + match.end, match);
      }
      if (isLast) return;
      line = lineFeed + 1;
    }
  }

  static const _carriageReturn = 0x0d;

  /// All lines end with `\n` then.
  void _findOverLines(
    Searcher searcher,
    int start,
    int end,
    FoundPlaces result,
  ) {
    final part = text.substring(start, end);
    final lines = part.replaceAll('\r\n', '\n');
    // The place in `part` up to which was counted, that in `lines`, and their distance.
    var next = part.length == lines.length ? -1 : lines.indexOf('\n');
    var added = 0;
    int placeInText(int place) {
      while (next >= 0 && next < place) {
        added++;
        next = lines.indexOf('\n', next + 1);
      }
      return start + place + added;
    }

    for (final match in searcher.matchesIn(lines)) {
      if (_isDone(result)) return;
      _add(result, placeInText(match.start), placeInText(match.end), match);
    }
  }

  bool _isDone(FoundPlaces result) => onlyAt != null && result.length > 0;

  void _add(FoundPlaces result, int start, int end, Match match) {
    if (onlyAt != null && onlyAt != start) return;
    result.starts.add(start);
    result.ends.add(end);
    result.replacements?.add(
      replacement!.buildReplaceString([
        for (var i = 0; i <= match.groupCount; i++) match[i],
      ], preserveCase: preserveCase),
    );
  }
}

/// Where matches begin and end in a text, in its order.
class FoundPlaces({
  /// What takes the place of each match, if that was asked for.
  final List<String>? replacements,
}) {
  final PlaceList starts = PlaceList();
  final PlaceList ends = PlaceList();

  int get length => starts.length;

  /// How many begin before [place].
  int countStartsBefore(int place) => starts._countUpTo(place - 1);

  /// How many end before [place] or there.
  int countEndsUpTo(int place) => ends._countUpTo(place);
}

/// Places in a text, one behind the other. There can be many millions, so each takes four
/// bytes, and none is copied when there are more.
class PlaceList() {
  static const _partLength = 1 << 14;

  final List<Uint32List> _parts = [];

  int get length => _length;
  int _length = 0;

  int operator [](int index) =>
      _parts[index ~/ _partLength][index % _partLength];

  void add(int place) {
    final index = _length++ % _partLength;
    if (index == 0) _parts.add(Uint32List(_partLength));
    _parts.last[index] = place;
  }

  int _countUpTo(int place) {
    var low = 0;
    var high = _length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (this[middle] <= place) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }
}
