import 'dart:math';

import 'package:collection/collection.dart';

import '../../../../base/common/lifecycle.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/model.dart';

/// So many places with a text are marked at once, as in upstream.
const kMaxPlaces = 999;

/// Places with a text, in their order. None overlaps another one.
class const NearPlaces(
  final List<Range> ranges, {

  /// The parts of the text in which [ranges] has all places, or null if that is the whole
  /// text.
  final List<Range>? _known,
}) {
  /// Whether there are no others.
  bool get isComplete => _known == null;

  /// Whether another search for what is in [view] would find nothing new there.
  bool isEnoughFor(List<Range> view) =>
      _known == null ||
      view.every((part) => _known.any((known) => known.containsRange(part)));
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

  /// Nobody sees so many characters at once. It is a line that goes on far outside.
  static const _maxLengthInView = 1 << 16;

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
  /// [view] has the parts of the text that an editor shows, with nothing but hidden lines
  /// between them. If there are too many places in these parts alone, those nearest to
  /// [cursor] count.
  ///
  /// With [hasMore] it is known that there are more than [kMaxPlaces].
  NearPlaces findNear(
    List<Range> view,
    Position cursor, {
    bool hasMore = false,
  }) {
    final start = view.first.startPosition;
    final end = view.last.endPosition;
    if (view.length == 1 && _lengthOf(start, end) > _maxLengthInView) {
      final center = view.single.containsPosition(cursor) ? cursor : start;
      final NearPlaces(:ranges, _known: known) = findNear(
        [.fromPositions(center)],
        cursor,
        hasMore: hasMore,
      );
      // For this view there is nothing better.
      return NearPlaces(
        ranges,
        known: known == null ? null : [...known, ...view],
      );
    }

    final textEnd = _text.fullModelRange.endPosition;
    var from = _needsWholeText ? _textStart : _startAt(start);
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
    return NearPlaces(
      places.sublist(first, behind),
      known: [
        .fromPositions(
          first == 0 ? from : places[first - 1].endPosition,
          behind == places.length ? to : places[behind].startPosition,
        ),
      ],
    );
  }

  /// Only what is in the parts of [view].
  NearPlaces _findInside(List<Range> view, Position cursor) => _nearest(
    [
      for (final place
          in _needsWholeText
              ? _all
              : [
                  for (final part in view)
                    ..._find(
                      _startAt(part.startPosition),
                      _endAt(part.endPosition),
                    ),
                ])
        if (view.any(place.isIntersecting)) place,
    ],
    view,
    cursor,
  );

  /// Of [places], which are all in [view], those nearest to [cursor].
  static NearPlaces _nearest(
    List<Range> places,
    List<Range> view,
    Position cursor,
  ) {
    if (places.length > kMaxPlaces) {
      final before = places
          .takeWhile((place) => place.startPosition.isBefore(cursor))
          .length;
      final first = (before - kMaxPlaces ~/ 2).clamp(
        0,
        places.length - kMaxPlaces,
      );
      places = places.sublist(first, first + kMaxPlaces);
    }
    return NearPlaces(places, known: view);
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
  Range? findPrevious(Position position) =>
      _findBackwards(position, (places) {
        final own = places.lastWhereOrNull(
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
        when !_spansLines &&
            !separators.split('').any(_searchString.contains)) {
      return true;
    }
    final text = _matchCase ? _searchString : _searchString.toLowerCase();
    for (var i = 1; i < text.length; i++) {
      if (text.startsWith(text.substring(i))) return false;
    }
    return true;
  }();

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
        limitResultCount: limit,
      ))
        if (from.isBeforeOrEqual(range.startPosition) &&
            range.startPosition.isBefore(to))
          range,
    ];
  }

  static const _noLimit = 0x7fffffff;
}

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
    if (isWatching) return;
    _listeners
      ..add(_editor.onDidScroll.listen((_) => _look()))
      ..add(_editor.onDidChangeHiddenAreas.listen((_) => _look()))
      ..add(
        _editor.onDidChangeOptions.listen((event) {
          if (event.hasChanged(.layoutInfo)) _look();
        }),
      );
  }

  void _look() {
    if (!_editor.hasOpenText || _editor.text != _text) return;
    if (_places?.isEnoughFor(_editor.viewModel.partlyVisibleRanges) ?? true) {
      return;
    }
    _onNotEnough();
  }
}
