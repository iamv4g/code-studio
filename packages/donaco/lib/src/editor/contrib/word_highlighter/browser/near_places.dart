import 'dart:math';

import 'package:collection/collection.dart';

import '../../../../base/common/lifecycle.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/word_character_classifier.dart';
import '../../../common/model.dart';

/// So many places with a text are marked at once, as in upstream.
const kMaxPlaces = 999;

/// Places with a text, in their order. None overlaps another one.
class const NearPlaces(
  final List<Range> ranges, {

  /// The parts of the text in which [ranges] has all places, or null if that is the whole
  /// text.
  final List<Range>? _known,

  /// What an editor showed for which [ranges] are those nearest to the cursor, because it
  /// has too many places, and the part around them.
  final ({List<Range> view, Range center})? _dense,
}) {
  /// Whether there are no others.
  bool get isComplete => _known == null;

  /// Whether they would be others with the cursor at another place.
  bool get dependsOnCursor => _dense != null;

  /// Whether another search for [view] and [cursor] would find nothing new there.
  bool isEnoughFor(List<Range> view, Position cursor) =>
      _known == null ||
      view.every((part) => _known.any((it) => it.containsRange(part))) ||
      switch (_dense) {
        (view: final last, :final center) =>
          const ListEquality<Range>().equals(view, last) &&
              (center.containsPosition(cursor) ||
                  !view.any((part) => part.containsPosition(cursor))),
        null => false,
      };
}

/// Looks for the places with [_searchString] in [_text], from any of them outwards.
///
/// Wherever it begins, it finds those that a search from the top of the text finds. It is
/// for the text as it is now, and not for a later version.
class PlaceSearch(
  final ITextModel _text,
  final String _searchString, {
  required final bool _matchCase,
  required final String? _wordSeparators,
}) {
  /// So many characters are searched first above and below, and then more each time.
  ///
  /// A search also begins and ends with a line if that is not farther away.
  static const _firstLength = 1 << 12;

  /// With less than [_maxRarePlaces] in so many characters, there are most likely not too
  /// many in the whole text.
  static const _minLengthToCompare = 1 << 15;
  static const _maxRarePlaces = 8;

  bool get _spansLines => _searchString.contains('\n');

  /// Whether a search has to begin at the top of the text, because where a place begins
  /// depends on the one in the line before.
  late final bool _needsWholeText = _spansLines && !_canStartAnywhere;

  /// All places, if the whole text had to be searched.
  late final List<Range> _all = _find(
    _textStart,
    _text.fullModelRange.endPosition,
  );

  /// Finds all places, or if there are more than [kMaxPlaces], those that are nearest to
  /// [view], with about as many above it as below.
  ///
  /// [view] has the parts of the text that an editor shows, with nothing between them but
  /// what it does not show. If there are too many places in these parts alone, those
  /// nearest to [cursor] count.
  ///
  /// With [hasMore] there are most likely more than [kMaxPlaces], so that they are not
  /// counted first.
  NearPlaces findNear(
    List<Range> view,
    Position cursor, {
    bool hasMore = false,
  }) {
    final start = view.first.startPosition;
    final end = view.last.endPosition;
    final textEnd = _text.fullModelRange.endPosition;
    var from = _needsWholeText ? _textStart : _startAbove(start);
    var to = _needsWholeText ? textEnd : _endAt(end);
    // Most of the text can be hidden.
    if (view.length > 1 &&
        _find(from, to, limit: kMaxPlaces + 1).length > kMaxPlaces) {
      return _findInside(view, cursor);
    }

    var places = _needsWholeText ? _all : _find(from, to);
    var canBeFew = !hasMore;
    while (places.length <= kMaxPlaces &&
        (from != _textStart || to != textEnd)) {
      final length = _lengthOf(from, to);
      if (canBeFew && length > _minLengthToCompare) {
        canBeFew = false;
        if (places.length < _maxRarePlaces) {
          // To search the whole text at once takes less time than part after part.
          final all = _find(_textStart, textEnd, limit: kMaxPlaces + 1);
          if (all.length <= kMaxPlaces) return NearPlaces(all);
        }
      }
      // So much as is needed if the places go on as they are here.
      final missing = places.isEmpty
          ? length
          : length * kMaxPlaces ~/ places.length - length;
      final more = max(_firstLength, missing.clamp(length ~/ 4, length));
      final top = _startAt(_text.modifyPosition(from, -more));
      final bottom = _endAt(_text.modifyPosition(to, more));
      places = [..._find(top, from), ...places, ..._find(to, bottom)];
      (from, to) = (top, bottom);
    }
    if (places.length <= kMaxPlaces) return NearPlaces(places);

    final above = places
        .takeWhile((place) => place.endPosition.isBeforeOrEqual(start))
        .length;
    final inside = places
        .skip(above)
        .takeWhile((place) => place.startPosition.isBefore(end))
        .length;
    if (inside > kMaxPlaces) {
      return _nearest(places.sublist(above, above + inside), view, cursor);
    }
    final first = (above - (kMaxPlaces - inside) ~/ 2).clamp(
      0,
      places.length - kMaxPlaces,
    );
    final behind = first + kMaxPlaces;
    final known = Range.fromPositions(
      first == 0 ? from : places[first - 1].endPosition,
      behind == places.length ? to : places[behind].startPosition,
    );
    return NearPlaces(
      places.sublist(first, behind),
      // The last one can go on behind the part that was searched.
      known: [known.plusRange(places[behind - 1])],
    );
  }

  /// Only what is in the parts of [view].
  NearPlaces _findInside(List<Range> view, Position cursor) {
    final result = <Range>[];
    for (final part in view) {
      final places = _needsWholeText
          ? _all
          : _find(_startAbove(part.startPosition), _endAt(part.endPosition));
      for (final place in places) {
        // One over several lines can be in two parts.
        if (place.isIntersecting(part) && place != result.lastOrNull) {
          result.add(place);
        }
      }
    }
    return _nearest(result, view, cursor);
  }

  /// Of [places], which are all in [view], those nearest to [cursor].
  static NearPlaces _nearest(
    List<Range> places,
    List<Range> view,
    Position cursor,
  ) {
    if (places.length <= kMaxPlaces) return NearPlaces(places, known: view);
    final before = places
        .takeWhile((place) => place.startPosition.isBefore(cursor))
        .length;
    final first = (before - kMaxPlaces ~/ 2).clamp(
      0,
      places.length - kMaxPlaces,
    );
    final behind = first + kMaxPlaces;
    final center = Range.fromPositions(
      first == 0 ? _textStart : places[first].startPosition,
      behind == places.length
          ? view.last.endPosition
          : places[behind - 1].endPosition,
    );
    return NearPlaces(
      places.sublist(first, behind),
      known: [for (final part in view) ?part.intersectRanges(center)],
      dense: (view: view, center: center),
    );
  }

  /// The next place behind [position], from the last one on the first. Only for a text
  /// within one line.
  Range? findNext(Position position) {
    final textEnd = _text.fullModelRange.endPosition;
    var from = _startAt(position);
    for (var length = _firstLength; from != textEnd; length *= 2) {
      final to = _endAt(_text.modifyPosition(from, length));
      final next = _find(
        from,
        to,
      ).firstWhereOrNull((place) => position.isBefore(place.startPosition));
      if (next != null) return next;
      from = to;
    }
    return _find(_textStart, textEnd, limit: 1).firstOrNull;
  }

  /// The place before [position] or before that in which it is, from the first one on the
  /// last. Only for a text within one line.
  Range? findPrevious(Position position) {
    Range? own;
    return _findBackwards(position, (places) {
          own ??= places.lastWhereOrNull(
            (place) => place.containsPosition(position),
          );
          final start = own?.startPosition ?? position;
          return places.lastWhereOrNull(
            (place) => place.startPosition.isBefore(start),
          );
        }) ??
        _findBackwards(
          _text.fullModelRange.endPosition,
          (places) => places.lastOrNull,
        );
  }

  Range? _findBackwards(
    Position position,
    Range? Function(List<Range> places) pick,
  ) {
    // With a place that begins at the position
    var to = _endAt(_text.modifyPosition(position, 1));
    for (var length = _firstLength; to != _textStart; length *= 2) {
      final from = _startAt(_text.modifyPosition(to, -length));
      final place = pick(_find(from, to));
      if (place != null) return place;
      to = from;
    }
    return null;
  }

  static const _textStart = Position(1, 1);

  int _lengthOf(Position from, Position to) =>
      _text.getOffsetAt(to) - _text.getOffsetAt(from);

  /// Whether a search finds the same wherever it begins. It does not if two places could
  /// overlap: `aa` is there once in `aaa`, and where depends on the start.
  late final bool _canStartAnywhere = () {
    if (_wordSeparators case final separators?
        when separators.isNotEmpty && !_spansLines) {
      // The character before a whole word is none that can be in such a text.
      final classifier = WordCharacterClassifier.forSeparators(
        separators,
        const [],
      );
      if (_searchString.codeUnits.every(
        (char) => classifier.get(char) == .regular,
      )) {
        return true;
      }
    }
    // Two letters can be the same in more ways than [String.toLowerCase] knows.
    if (!_matchCase && _searchString.codeUnits.any((char) => char > 0x7f)) {
      return _searchString.length == 1;
    }
    final text = _matchCase ? _searchString : _searchString.toLowerCase();
    for (var i = 1; i < text.length; i++) {
      if (text.startsWith(text.substring(i))) return false;
    }
    return true;
  }();

  /// Where a place can begin that goes on behind [position]. The end of a line can have
  /// two characters.
  Position _startAbove(Position position) =>
      _startAt(_text.modifyPosition(position, -2 * _searchString.length));

  Position _startAt(Position position) {
    final Position(:lineNumber, :column) = position;
    return _canStartAnywhere && column > _firstLength
        ? position
        : Position(lineNumber, 1);
  }

  Position _endAt(Position position) {
    final Position(:lineNumber, :column) = position;
    final end = _text.getLineMaxColumn(lineNumber);
    return _canStartAnywhere && end - column > _firstLength
        ? position
        : Position(lineNumber, end);
  }

  /// The places that begin from [from] on and before [to].
  List<Range> _find(Position from, Position to, {int limit = _noLimit}) {
    if (!from.isBefore(to)) return const [];
    return [
      for (final FindMatch(:range) in _text.findMatches(
        _searchString,
        searchScope: [
          // With the characters beside them, to see what is a whole word. The end of a
          // line can have two.
          .fromPositions(
            _text.modifyPosition(from, -1),
            _text.modifyPosition(to, 2 * _searchString.length),
          ),
        ],
        isRegex: false,
        matchCase: _matchCase,
        wordSeparators: _wordSeparators,
        captureMatches: false,
        // One more can begin at the character before.
        limitResultCount: limit + 1,
      ))
        if (from.isBeforeOrEqual(range.startPosition) &&
            range.startPosition.isBefore(to))
          range,
    ];
  }

  static const _noLimit = 1 << 30;
}

/// The parts of the text in which an editor shows something.
///
/// Of a line that goes on far outside it is the part around the cursor, or its beginning,
/// as nobody knows here how far it is scrolled to the side.
List<Range> getPartsInView(CodeEditor editor) {
  final CodeEditor(:text, position: cursor) = editor;
  final parts = editor.viewModel.partlyVisibleRanges;
  int lengthOf(Range part) =>
      text.getOffsetAt(part.endPosition) - text.getOffsetAt(part.startPosition);
  if (parts.every((part) => lengthOf(part) <= kMaxColumnsInView)) return parts;

  final result = <Range>[];
  for (final Range(
        :startPosition,
        :endPosition,
        :startLineNumber,
        :startColumn,
        :endLineNumber,
        :endColumn,
      )
      in parts) {
    var start = startPosition;
    for (var line = startLineNumber; line <= endLineNumber; line++) {
      final from = line == startLineNumber ? startColumn : 1;
      final to = line == endLineNumber
          ? endColumn
          : text.getLineMaxColumn(line);
      if (to - from <= kMaxColumnsInView) continue;
      // It stays the same for most moves of the cursor.
      final center = cursor.lineNumber == line
          ? max(from, cursor.column - cursor.column % _kColumnsAround)
          : from;
      final shownFrom = max(from, center - _kColumnsAround);
      final shownTo = Position(line, min(to, center + 2 * _kColumnsAround));
      if (shownFrom == from) {
        result.add(.fromPositions(start, shownTo));
      } else {
        if (start.lineNumber < line) {
          result.add(
            .fromPositions(
              start,
              Position(line - 1, text.getLineMaxColumn(line - 1)),
            ),
          );
        }
        result.add(.fromPositions(Position(line, shownFrom), shownTo));
      }
      start = Position(line + 1, 1);
    }
    if (start.lineNumber <= endLineNumber) {
      result.add(.fromPositions(start, endPosition));
    }
  }
  return result;
}

/// An editor shows about as many columns of a line that is not wrapped.
const kMaxColumnsInView = 4 * _kColumnsAround;
const _kColumnsAround = 1 << 12;

/// Looks whether an editor shows lines in which not all places are marked.
///
/// As long as all of the text is marked, it listens to nothing.
class NearPlacesWatcher(
  final CodeEditor _editor,

  /// Called in the middle of a change of what the editor shows.
  final void Function() _onNotEnough,
) extends Disposable {
  NearPlaces? _places;
  ITextModel? _text;
  late final _listeners = registerDisposable(DisposableStore());

  /// Whether the cursor was in a line of which only the part around it counts as in view.
  bool _wasInLongLine = false;

  /// The editor marks [places] now, or nothing.
  void watch(NearPlaces? places) {
    final isWatching = _places != null;
    _places = places == null || places.isComplete ? null : places;
    if (_places == null) {
      _text = null;
      if (isWatching) _listeners.clear();
      return;
    }
    _text = _editor.text;
    _wasInLongLine = _isInLongLine;
    if (isWatching) return;
    _listeners
      ..add(_editor.onDidScroll.listen((_) => _look()))
      ..add(
        _editor.onDidChangeCursor.listen((_) {
          if (!_editor.hasOpenText || _editor.text != _text) return;
          final wasInLongLine = _wasInLongLine;
          _wasInLongLine = _isInLongLine;
          if (wasInLongLine ||
              _wasInLongLine ||
              (_places?.dependsOnCursor ?? false)) {
            _look();
          }
        }),
      )
      ..add(_editor.onDidChangeHiddenAreas.listen((_) => _look()))
      ..add(
        _editor.onDidChangeOptions.listen((event) {
          if (event.hasChanged(.layoutInfo)) _look();
        }),
      );
  }

  bool get _isInLongLine =>
      _editor.text.getLineLength(_editor.position.lineNumber) >=
      kMaxColumnsInView;

  void _look() {
    if (!_editor.hasOpenText || _editor.text != _text) return;
    if (_places?.isEnoughFor(getPartsInView(_editor), _editor.position) ??
        true) {
      return;
    }
    _onNotEnough();
  }
}
