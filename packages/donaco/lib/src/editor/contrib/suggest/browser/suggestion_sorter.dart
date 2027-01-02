import 'dart:math' as math;
import 'dart:typed_data';

import '../../../../base/common/async.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/languages.dart';
import 'suggest_item.dart';

/// Puts suggestions in the order of `compareSuggestions`, in slices, and equal ones in
/// the order in which they came.
///
/// It is a quicksort that looks at three characters of each text at a time, and never
/// again at those that a part has in common. A comparison of two items reads both texts
/// from their start, in memory that is far apart.
class SuggestionSorter(
  final List<SuggestItem> _items,
  final SnippetSuggestions _snippets,
) {
  final int _count = _items.length;

  /// The places in [_items], which get into order.
  late final _places = Uint32List(_count);

  /// What the items at [_places] are compared by now.
  late final _keys = Float64List(_count);

  /// The parts that are not in order yet.
  final _parts = <_Part>[];
  int _random = 1;

  /// So many items are looked at before the next look at the clock.
  static const _itemsBetweenLooks = 2048;

  /// Goes on until all is in order, or the slice is over. It says whether that was all.
  bool run(TimeSlices slices) {
    while (_work.moveNext()) {
      if (slices.isOver) return false;
    }
    return true;
  }

  /// All of them in order, when [run] has said that it is done.
  final sorted = <SuggestItem>[];

  late final _work = _sort().iterator;

  Iterable<void> _sort() sync* {
    // Many providers sort their lists.
    var inOrder = 0;
    yield* _inParts(_count, (from, to) {
      for (var i = from; i < to; i++) {
        _places[i] = i;
        if (inOrder == i && (i == 0 || _compare(i - 1, i) < 0)) inOrder++;
      }
    });
    if (inOrder < _count) _add(0, _count, .kind, 0);

    var untilLook = _itemsBetweenLooks;
    while (_parts.isNotEmpty) {
      final part = _parts.removeLast();
      final length = part.end - part.start;
      if (length >= _itemsBetweenLooks) {
        yield* _divideInParts(part);
        continue;
      }
      _divide(part);
      untilLook -= length;
      if (untilLook <= 0) {
        untilLook = _itemsBetweenLooks;
        yield null;
      }
    }
    yield* _inParts(_count, (from, to) {
      for (var i = from; i < to; i++) {
        sorted.add(_items[_places[i]]);
      }
    });
  }

  static Iterable<void> _inParts(
    int count,
    void Function(int from, int to) work,
  ) => inParts(count, work, length: _itemsBetweenLooks);

  void _add(int start, int end, _By by, int depth, {bool hasKeys = false}) {
    if (end - start < 2) return;
    if (end - start > 8) {
      _parts.add((
        start: start, end: end, by: by, depth: depth, hasKeys: hasKeys, //
      ));
      return;
    }
    for (var i = start + 1; i < end; i++) {
      final place = _places[i];
      var at = i;
      while (at > start && _compare(place, _places[at - 1]) < 0) {
        _places[at] = _places[at - 1];
        at--;
      }
      _places[at] = place;
    }
  }

  int _compare(int a, int b) {
    final order = compareSuggestions(_items[a], _items[b], _snippets);
    return order != 0 ? order : a - b;
  }

  void _divide(_Part part) {
    if (!part.hasKeys) _readKeys(part, part.start, part.end);
    final pivot = _pivotOf(part);
    _addDivided(
      part,
      pivot,
      _move(pivot, (at: part.start, less: part.start, greater: part.end)),
    );
  }

  /// As [_divide], with a stop now and then.
  Iterable<void> _divideInParts(_Part part) sync* {
    final start = part.start;
    if (!part.hasKeys) {
      yield* _inParts(
        part.end - start,
        (from, to) => _readKeys(part, start + from, start + to),
      );
    }
    final pivot = _pivotOf(part);
    var borders = (at: start, less: start, greater: part.end);
    while (borders.at < borders.greater) {
      borders = _move(pivot, borders, steps: _itemsBetweenLooks);
      yield null;
    }
    _addDivided(part, pivot, borders);
  }

  void _readKeys(_Part part, int from, int to) {
    final (start: _, end: _, :by, :depth, hasKeys: _) = part;
    for (var i = from; i < to; i++) {
      _keys[i] = _keyOf(_places[i], by, depth);
    }
  }

  double _pivotOf(_Part part) {
    final (:start, :end, by: _, depth: _, hasKeys: _) = part;
    return _median(
      _keys[_any(start, end)],
      _keys[_any(start, end)],
      _keys[_any(start, end)],
    );
  }

  /// Puts what is less than [pivot] in front, what is equal in the middle, and what is
  /// greater behind. It looks at [steps] items at most, and says how far it came.
  _Borders _move(double pivot, _Borders borders, {int? steps}) {
    var (at: i, :less, :greater) = borders;
    final places = _places;
    final keys = _keys;
    for (var left = steps ?? greater - i; left > 0 && i < greater; left--) {
      final key = keys[i];
      if (key == pivot) {
        i++;
        continue;
      }
      final to = key < pivot ? less++ : --greater;
      final place = places[i];
      places[i] = places[to];
      keys[i] = keys[to];
      places[to] = place;
      keys[to] = key;
      if (key < pivot) i++;
    }
    return (at: i, less: less, greater: greater);
  }

  void _addDivided(_Part part, double pivot, _Borders borders) {
    final (:start, :end, :by, :depth, hasKeys: _) = part;
    final (at: _, :less, :greater) = borders;
    _add(start, less, by, depth, hasKeys: true);
    _add(greater, end, by, depth, hasKeys: true);
    // The last character of a key is 0 if the text ends there.
    if (by.isText && pivot % _base != 0) {
      _add(less, greater, by, depth + 3);
    } else if (by != .place) {
      _add(less, greater, _By.values[by.index + 1], 0);
    }
  }

  double _keyOf(int place, _By by, int depth) {
    final item = _items[place];
    return switch (by) {
      .kind =>
        item.completion.kind != .snippet
            ? 0
            : switch (_snippets) {
                .top => -1,
                .bottom => 1,
                .inline || .none => 0,
              },
      .sortText => _charactersAt(item.sortLow, depth),
      .label => _charactersAt(item.completion.label, depth),
      .place => item.completion.kind.index * _count.toDouble() + place,
    };
  }

  static double _charactersAt(String text, int at) {
    final left = text.length - at;
    return (left > 0 ? text.codeUnitAt(at) + 1.0 : 0) * _base * _base +
        (left > 1 ? text.codeUnitAt(at + 1) + 1.0 : 0) * _base +
        (left > 2 ? text.codeUnitAt(at + 2) + 1.0 : 0);
  }

  /// One more than there are code units. Three of them fit in a double exactly.
  static const _base = 65537.0;

  static double _median(double a, double b, double c) =>
      math.max(math.min(a, b), math.min(math.max(a, b), c));

  /// A place from [start] on, in no order, so that no list is a bad one.
  int _any(int start, int end) {
    _random = _random * 48271 % 0x7fffffff;
    return start + _random % (end - start);
  }
}

/// Items that belong together, and what they are compared by next. With [hasKeys] that is
/// known for them already.
typedef _Part = ({int start, int end, _By by, int depth, bool hasKeys});

/// How far a part is divided: those before [less] are less than the pivot, those from
/// [greater] on are greater, and [at] is the next one to look at.
typedef _Borders = ({int at, int less, int greater});

/// What items are compared by, one after the other.
enum _By({final bool isText = false}) {
  kind,
  sortText(isText: true),
  label(isText: true),

  /// The number of the kind, and then the place.
  place,
}

/// The order of suggestions while nothing is typed, and of those that fit equally well.
int compareSuggestions(
  SuggestItem a,
  SuggestItem b, [
  SnippetSuggestions snippets = .inline,
]) {
  final CompletionItem(label: labelA, kind: kindA) = a.completion;
  final CompletionItem(label: labelB, kind: kindB) = b.completion;
  if (kindA != kindB && (snippets == .top || snippets == .bottom)) {
    final side = snippets == .top ? -1 : 1;
    if (kindA == .snippet) return side;
    if (kindB == .snippet) return -side;
  }
  final order = a.sortLow.compareTo(b.sortLow);
  if (order != 0) return order;
  final ofLabel = labelA.compareTo(labelB);
  return ofLabel != 0 ? ofLabel : kindA.index - kindB.index;
}
