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
/// Wherever it begins, it finds those that a search from the top of the text finds.
class const PlaceSearch(
  final ITextModel _text,
  final String _searchString, {
  required final bool _matchCase,
  required final String? _wordSeparators,
}) {
  /// So many lines are searched first above and below, and then more each time.
  static const _firstLineCount = 64;

  /// With less than [_maxRarePlaces] in so many lines, there are most likely not too many
  /// in the whole text.
  static const _minLinesToCompare = 1000;
  static const _maxRarePlaces = 8;

  bool get _spansLines => _searchString.contains('\n');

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
    final lineCount = _text.lineCount;
    final start = view.first.startPosition;
    final end = view.last.endPosition;
    // Where a match over several lines begins depends on the one before it.
    var (from, to) = _spansLines
        ? (1, lineCount)
        : (start.lineNumber, end.lineNumber);
    // Most of the text can be hidden.
    if (view.length > 1 &&
        _find(from, to, limit: kMaxPlaces + 1).length > kMaxPlaces) {
      return _findInside(view, cursor);
    }

    var places = _find(from, to);
    var canBeFew = !hasMore;
    while (places.length <= kMaxPlaces && (from > 1 || to < lineCount)) {
      final lines = to - from + 1;
      if (canBeFew && lines > _minLinesToCompare) {
        canBeFew = false;
        if (places.length < _maxRarePlaces) {
          // To search the whole text at once takes less time than part after part.
          final all = _find(1, lineCount, limit: kMaxPlaces + 1);
          if (all.length <= kMaxPlaces) return NearPlaces(all);
        }
      }
      // So many as are needed if the places go on as they are here.
      final missing = places.isEmpty
          ? lines
          : lines * kMaxPlaces ~/ places.length - lines;
      final count = max(_firstLineCount, missing.clamp(lines ~/ 4, lines));
      final top = max(1, from - count);
      final bottom = min(lineCount, to + count);
      places = [
        if (top < from) ..._find(top, from - 1),
        ...places,
        if (to < bottom) ..._find(to + 1, bottom),
      ];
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
          first == 0 ? Position(from, 1) : places[first - 1].endPosition,
          behind == places.length
              ? Position(to, _text.getLineMaxColumn(to))
              : places[behind].startPosition,
        ),
      ],
    );
  }

  /// Only what is in the parts of [view].
  NearPlaces _findInside(List<Range> view, Position cursor) => _nearest(
    _spansLines
        ? [
            for (final place in _find(1, _text.lineCount))
              if (view.any(place.isIntersecting)) place,
          ]
        : [
            for (final part in view)
              ..._find(part.startLineNumber, part.endLineNumber),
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
      final first =
          (places.takeWhile((it) => it.startPosition.isBefore(cursor)).length -
                  kMaxPlaces ~/ 2)
              .clamp(0, places.length - kMaxPlaces);
      places = places.sublist(first, first + kMaxPlaces);
    }
    return NearPlaces(places, known: view);
  }

  /// The next place behind [position], from the last one on the first. Only for a text
  /// within one line.
  Range? findNext(Position position) {
    final lineCount = _text.lineCount;
    var count = _firstLineCount;
    for (
      var from = position.lineNumber;
      from <= lineCount;
      from += count ~/ 2
    ) {
      final next = _find(
        from,
        min(lineCount, from + count - 1),
      ).firstWhereOrNull((it) => position.isBefore(it.startPosition));
      if (next != null) return next;
      count *= 2;
    }
    return _find(1, lineCount, limit: 1).firstOrNull;
  }

  /// The place before [position] or before that in which it is, from the first one on the
  /// last. Only for a text within one line.
  Range? findPrevious(Position position) =>
      _findBackwards(position.lineNumber, (places) {
        final own = places.lastWhereOrNull(
          (place) => place.containsPosition(position),
        );
        final start = own?.startPosition ?? position;
        return places.lastWhereOrNull(
          (place) => place.startPosition.isBefore(start),
        );
      }) ??
      _findBackwards(_text.lineCount, (places) => places.lastOrNull);

  Range? _findBackwards(int line, Range? Function(List<Range> places) pick) {
    var count = _firstLineCount;
    for (var to = line; to > 0; to -= count ~/ 2) {
      final place = pick(_find(max(1, to - count + 1), to));
      if (place != null) return place;
      count *= 2;
    }
    return null;
  }

  /// The places in whole lines.
  List<Range> _find(int from, int to, {int limit = _noLimit}) => [
    for (final FindMatch(:range) in _text.findMatches(
      _searchString,
      searchScope: [Range(from, 1, to, _text.getLineMaxColumn(to))],
      isRegex: false,
      matchCase: _matchCase,
      wordSeparators: _wordSeparators,
      captureMatches: false,
      limitResultCount: limit,
    ))
      range,
  ];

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
