import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../../../base/common/async.dart';
import '../../../../base/common/filters.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/languages.dart';
import 'suggest_item.dart';
import 'word_distance.dart';

/// The line up to the cursor, and how many characters were typed since the items were
/// asked for.
typedef TypedLine = ({String leadingContent, int characterCountDelta});

/// The items that fit what was typed, the best one first.
///
/// It is worked out when somebody asks for the [items]. After one more letter only those
/// are looked at that fitted before.
class CompletionModel(
  /// In the order of those that fit equally well.
  final List<SuggestItem> _all, {

  /// That of the cursor when the items were asked for.
  required final int _column,
  required TypedLine line,
  final WordDistance _wordDistance = .none,
  required final bool _filterGraceful,
  required final bool _matchOnWordStartOnly,
  required final SnippetSuggestions _snippetSuggestions,

  /// What the clipboard had when the items were asked for, if one of them needs it.
  final String? clipboardText,
}) {
  TypedLine get line => _line;
  TypedLine _line = line;
  set line(TypedLine value) {
    if (_line == value) return;
    if (_line.characterCountDelta >= value.characterCountDelta) {
      _source = null;
    } else if (_shown case final shown?) {
      _source = shown._places;
    }
    _line = value;
    _shown = null;
    _work = null;
    _longestLabel = null;
  }

  /// The places in [_all] of what is looked at next, null for all.
  Uint32List? _source;
  RankedItems? _shown;

  // What the search looks at in each item, so that it needs few of them.
  late final _characters = Uint32List(_all.length);
  late final _origins = Int32List(_all.length);

  /// One item for each column in which some begin, and for which they were asked. What is
  /// typed is the same for all of them.
  final _firstOfOrigin = <SuggestItem>[];
  final _originOf = <(int, int), int>{};
  var _hasPreselect = false;

  /// So many items are in the three lists above.
  var _indexed = 0;

  void _index(int from, int to) {
    SuggestItem? last;
    var origin = _invalid;
    for (var i = from; i < to; i++) {
      final item = _all[i];
      _characters[i] = item.characters;
      if (item.isInvalid) {
        _origins[i] = _invalid;
        continue;
      }
      _hasPreselect |= item.completion.preselect;
      final column = item.position.column;
      if (item.startColumn != last?.startColumn ||
          column != last?.position.column) {
        last = item;
        origin = _originOf.putIfAbsent((item.startColumn, column), () {
          _firstOfOrigin.add(item);
          return _firstOfOrigin.length - 1;
        });
      }
      _origins[i] = origin;
    }
    _indexed = to;
  }

  /// The origin of an item that is not valid.
  static const _invalid = -1;

  /// Those that fit. Nobody can change the list, and another [line] has another one.
  RankedItems get items {
    if (_shown case final shown?) return shown;
    final work = _work ??= _rank().iterator;
    while (work.moveNext()) {}
    return _shown!;
  }

  /// Works on [items] for about [time], and says whether they are there now. So a long
  /// list can come in slices, and holds nothing up.
  bool prepare(Duration time) {
    if (_shown != null) return true;
    final clock = Stopwatch()..start();
    final work = _work ??= _rank().iterator;
    while (work.moveNext()) {
      if (clock.elapsed >= time) return false;
    }
    return true;
  }

  /// What is left to do for [items].
  Iterator<void>? _work;

  /// Finds and sorts [items], and can stop after each part of that.
  Iterable<void> _rank() sync* {
    final indexed = _indexed;
    yield* inParts(
      _all.length - indexed,
      (from, to) => _index(indexed + from, indexed + to),
    );
    final count = _source?.length ?? _all.length;
    final isGraceful = _filterGraceful && count <= 2000;
    final search = _Search(
      _all,
      _source,
      characters: _characters,
      origins: _origins,
      words: [
        for (final item in _firstOfOrigin)
          _wordFor(item, isGraceful: isGraceful),
      ],
    );
    yield* inParts(count, search.look);

    // The best ones first, and those nearer to the cursor of equal ones. All else stays
    // in its order.
    final order = _Order(
      Uint32List.sublistView(search.places, 0, search.found),
      Int32List.sublistView(search.scores, 0, search.found),
    );
    if (!identical(_wordDistance, WordDistance.none)) {
      yield* order.sortBy((place, _) {
        final item = _all[place];
        return _wordDistance.of(item.position, item.completion);
      });
    }
    yield* order.sortBy((_, score) => -score);
    if (_snippetSuggestions case .top || .bottom) {
      final isTop = _snippetSuggestions == .top;
      yield* order.sortBy(
        (place, _) =>
            (_all[place].completion.kind == .snippet) == isTop ? 0 : 1,
      );
    }
    _shown = RankedItems._(
      _all,
      order.places,
      order.scores,
      _origins,
      search.words,
      hasPreselect: _hasPreselect,
    );
    _work = null;
  }

  /// The length of the longest label of [items].
  int get longestLabel => _longestLabel ??= _findLongestLabel();
  int? _longestLabel;

  int _findLongestLabel() {
    var result = 0;
    for (final place in items._places) {
      result = math.max(result, _all[place].label.length);
    }
    return result;
  }

  /// What was typed for [item], null if that is nothing.
  SuggestWord? _wordFor(SuggestItem item, {required bool isGraceful}) {
    final (:leadingContent, :characterCountDelta) = _line;
    final length = math.max(
      0,
      _column + characterCountDelta - item.startColumn,
    );
    final text = leadingContent.substring(
      math.max(0, leadingContent.length - length),
    );
    // The white space that it replaces is not typed for it.
    final overwritten = item.position.column - item.startColumn;
    var start = 0;
    while (start < overwritten &&
        start < text.length &&
        (text[start] == ' ' || text[start] == '\t')) {
      start++;
    }
    if (start == length) return null;
    return SuggestWord(
      FuzzyPattern(
        text,
        start: start,
        firstMatchCanBeWeak: !_matchOnWordStartOnly,
      ),
      isGraceful: isGraceful,
    );
  }

  /// Those among which [items] were looked for, by their provider and in their order.
  Map<ICompletionItemProvider, List<SuggestItem>> get itemsByProvider {
    final result = Map<ICompletionItemProvider, List<SuggestItem>>.identity();
    ICompletionItemProvider? last;
    var items = const <SuggestItem>[];
    for (var i = 0; i < _lookedCount; i++) {
      final item = _looked(i);
      if (item.isInvalid) continue;
      if (!identical(item.provider, last)) {
        items = result[last = item.provider] ??= [];
      }
      items.add(item);
    }
    return result;
  }

  int get _lookedCount => _source?.length ?? _all.length;
  SuggestItem _looked(int i) => _all[_source?[i] ?? i];

  /// The providers to ask again when the user goes on typing.
  Set<ICompletionItemProvider> get incompleteProviders {
    final result = Set<ICompletionItemProvider>.identity();
    if (!_hasIncomplete) return result;
    ICompletionItemProvider? last;
    for (var i = 0; i < _lookedCount; i++) {
      final item = _looked(i);
      if (item.answer.list.isIncomplete &&
          !identical(item.provider, last) &&
          !item.isInvalid) {
        result.add(last = item.provider);
      }
    }
    return result;
  }

  late final bool _hasIncomplete = _findIncomplete();
  bool _findIncomplete() {
    for (var i = 0; i < _all.length; i++) {
      if (_all[i].answer.list.isIncomplete) return true;
    }
    return false;
  }
}

/// Looks for the items that fit, in the order of the list.
class _Search(
  final List<SuggestItem> _all,

  /// The places in [_all] of what it looks at, null for all.
  final Uint32List? _from, {
  required final Uint32List _characters,
  required final Int32List _origins,

  /// What was typed, by the origin of an item.
  required final List<SuggestWord?> words,
}) {
  late final places = Uint32List(_from?.length ?? _all.length);
  late final scores = Int32List(places.length);
  int found = 0;

  void look(int from, int to) {
    for (var i = from; i < to; i++) {
      final place = _from == null ? i : _from[i];
      final origin = _origins[place];
      if (origin == CompletionModel._invalid) continue;
      final word = words[origin];
      var score = kNothingTyped;
      if (word != null) {
        if (word.characters & ~_characters[place] != 0) continue;
        final item = _all[place];
        final fit = word.scoreOf(item.filterText, item.filterLow);
        if (fit == null) continue;
        score = fit;
      }
      places[found] = place;
      scores[found++] = score;
    }
  }
}

/// The items that were found, by their places in the list, with their scores.
class _Order(var Uint32List places, var Int32List scores) {
  /// Puts those with a small number first, and lets equal ones stay as they are.
  ///
  /// The numbers are near to each other, so that it counts how often each comes instead
  /// of comparing.
  Iterable<void> sortBy(int Function(int place, int score) numberOf) sync* {
    final count = places.length;
    if (count < 2) return;
    final numbers = Int32List(count);
    var least = numberOf(places[0], scores[0]);
    var most = least;
    yield* inParts(count, (from, to) {
      for (var i = from; i < to; i++) {
        final number = numbers[i] = numberOf(places[i], scores[i]);
        if (number < least) least = number;
        if (number > most) most = number;
      }
    });
    if (least == most) return;

    final starts = Uint32List(most - least + 2);
    yield* inParts(count, (from, to) {
      for (var i = from; i < to; i++) {
        starts[numbers[i] - least + 1]++;
      }
    });
    for (var i = 2; i < starts.length; i++) {
      starts[i] += starts[i - 1];
    }
    final sortedPlaces = Uint32List(count);
    final sortedScores = Int32List(count);
    yield* inParts(count, (from, to) {
      for (var i = from; i < to; i++) {
        final at = starts[numbers[i] - least]++;
        sortedPlaces[at] = places[i];
        sortedScores[at] = scores[i];
      }
    });
    places = sortedPlaces;
    scores = sortedScores;
  }
}

/// The items that fit, the best one first. An item gets its score when somebody reads it.
class RankedItems._(
  final List<SuggestItem> _all,
  final Uint32List _places,
  final Int32List _scores,

  /// The origin of each item, and what was typed by origin.
  final Int32List _origins,
  final List<SuggestWord?> _words, {

  /// Whether a provider asks for one of them to be selected, or for one that does not fit.
  required final bool hasPreselect,
}) extends ListBase<SuggestItem> {
  @override
  int get length => _places.length;

  /// How many at the beginning fit equally well.
  late final int bestCount = _countBest();
  int _countBest() {
    var count = 0;
    while (count < _scores.length && _scores[count] == _scores[0]) {
      count++;
    }
    return count;
  }

  @override
  SuggestItem operator [](int index) {
    final place = _places[index];
    final item = _all[place];
    return item
      ..score = _scores[index]
      ..word = _words[_origins[place]];
  }

  @override
  set length(int value) => throw UnsupportedError('Nobody can change it');

  @override
  void operator []=(int index, SuggestItem value) => length = index;
}
