import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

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
  final bool _filterGraceful = true,
  final bool _matchOnWordStartOnly = true,
  final SnippetSuggestions _snippetSuggestions = .inline,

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
    _search = null;
    _longestLabel = null;
  }

  /// The places in [_all] of what is looked at next, null for all.
  Uint32List? _source;
  _ShownItems? _shown;

  // What the search looks at in each item, so that it needs few of them.
  late final _characters = Uint32List(_all.length);
  late final _origins = Int32List(_all.length);

  /// One item for each column in which some begin, and for which they were asked. What is
  /// typed is the same for all of them.
  final _firstOfOrigin = <SuggestItem>[];

  this {
    final known = <(int, int), int>{};
    SuggestItem? last;
    var origin = 0;
    for (final (i, item) in _all.indexed) {
      _characters[i] = item.characters;
      if (item.isInvalid) {
        _origins[i] = _invalid;
        continue;
      }
      final column = item.position.column;
      if (item.startColumn != last?.startColumn ||
          column != last?.position.column) {
        last = item;
        origin = known.putIfAbsent((item.startColumn, column), () {
          _firstOfOrigin.add(item);
          return _firstOfOrigin.length - 1;
        });
      }
      _origins[i] = origin;
    }
  }

  /// The origin of an item that is not valid.
  static const _invalid = -1;

  /// Those that fit. Nobody can change the list, and another [line] has another one.
  List<SuggestItem> get items => _show();

  /// Works on [items] for about [time], and says whether they are there now. So a long
  /// list can come in slices, and holds nothing up.
  bool prepare(Duration time) {
    if (_shown != null) return true;
    final search = _search ??= _newSearch();
    if (!search.run(Stopwatch()..start(), time)) return false;
    _show();
    return true;
  }

  /// What is not finished.
  _Search? _search;

  _Search _newSearch() {
    final count = _source?.length ?? _all.length;
    final isGraceful = _filterGraceful && count <= 2000;
    return _Search(
      _all,
      _source,
      characters: _characters,
      origins: _origins,
      words: [
        for (final item in _firstOfOrigin)
          _wordFor(item, isGraceful: isGraceful),
      ],
    );
  }

  _ShownItems _show() {
    if (_shown case final shown?) return shown;
    final search = (_search ?? _newSearch())..run();
    _search = null;
    return _shown = _sort(search);
  }

  /// The length of the longest label of [items].
  int get longestLabel => _longestLabel ??= _findLongestLabel();
  int? _longestLabel;

  int _findLongestLabel() {
    var result = 0;
    for (final place in _show()._places) {
      result = math.max(result, _all[place].label.length);
    }
    return result;
  }

  /// What was typed for [item], null if that is nothing.
  SuggestWord? _wordFor(SuggestItem item, {required bool isGraceful}) {
    final (:leadingContent, :characterCountDelta) = _line;
    final length = _column + characterCountDelta - item.startColumn;
    if (length <= 0) return null;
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
    if (start >= length) return null;
    return SuggestWord(
      FuzzyPattern(
        text,
        start: start,
        firstMatchCanBeWeak: !_matchOnWordStartOnly,
      ),
      isGraceful: isGraceful,
    );
  }

  /// The best ones first, and those nearer to the cursor of equal ones. All else stays in
  /// its order.
  ///
  /// The numbers are small, so that it counts how often each comes instead of comparing.
  _ShownItems _sort(_Search search) {
    var order = (
      places: Uint32List.sublistView(search.places, 0, search.found),
      scores: search.scores,
    );
    if (!identical(_wordDistance, WordDistance.none)) {
      order = _sortBy(order.places, order.scores, (i) {
        final item = _all[order.places[i]];
        return _wordDistance.of(item.position, item.completion);
      });
    }
    order = _sortBy(order.places, order.scores, (i) => -order.scores[i]);
    final side = switch (_snippetSuggestions) {
      .top => -1,
      .bottom => 1,
      .inline || .none => 0,
    };
    if (side != 0) {
      order = _sortBy(
        order.places,
        order.scores,
        (i) => _all[order.places[i]].completion.kind == .snippet ? side : 0,
      );
    }
    return _ShownItems(
      _all,
      order.places,
      order.scores,
      _origins,
      search.words,
    );
  }

  static ({Uint32List places, Int32List scores}) _sortBy(
    Uint32List places,
    Int32List scores,
    int Function(int i) numberOf,
  ) {
    final count = places.length;
    if (count < 2) return (places: places, scores: scores);
    final numbers = Int32List(count);
    var least = numbers[0] = numberOf(0);
    var most = least;
    for (var i = 1; i < count; i++) {
      final number = numbers[i] = numberOf(i);
      if (number < least) least = number;
      if (number > most) most = number;
    }
    if (least == most) return (places: places, scores: scores);

    final starts = Uint32List(most - least + 2);
    for (var i = 0; i < count; i++) {
      starts[numbers[i] - least + 1]++;
    }
    for (var i = 1; i < starts.length; i++) {
      starts[i] += starts[i - 1];
    }
    final sortedPlaces = Uint32List(count);
    final sortedScores = Int32List(count);
    for (var i = 0; i < count; i++) {
      final at = starts[numbers[i] - least]++;
      sortedPlaces[at] = places[i];
      sortedScores[at] = scores[i];
    }
    return (places: sortedPlaces, scores: sortedScores);
  }

  /// Those among which [items] were looked for, by their provider and in their order.
  Map<ICompletionItemProvider, List<SuggestItem>> get itemsByProvider {
    final result = Map<ICompletionItemProvider, List<SuggestItem>>.identity();
    for (final item in _looked) {
      (result[item.provider] ??= []).add(item);
    }
    return result;
  }

  Iterable<SuggestItem> get _looked =>
      (_source?.map((place) => _all[place]) ?? _all).where(
        (item) => !item.isInvalid,
      );

  /// The providers to ask again when the user goes on typing.
  Set<ICompletionItemProvider> get incompleteProviders {
    final result = Set<ICompletionItemProvider>.identity();
    if (_hasIncomplete) {
      for (final SuggestItem(:provider, :answer) in _looked) {
        if (answer.list.isIncomplete) result.add(provider);
      }
    }
    return result;
  }

  late final bool _hasIncomplete = {for (final item in _all) item.answer}
      .any((answer) => answer.list.isIncomplete);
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
  final int _count = _from?.length ?? _all.length;
  late final places = Uint32List(_count);
  late final scores = Int32List(_count);
  int found = 0;

  int _next = 0;

  /// Looks at all that is left, or stops after [time]. It says whether that was all.
  bool run([Stopwatch? clock, Duration time = Duration.zero]) {
    for (var steps = 1; _next < _count; steps++) {
      if (steps & 0xff == 0 && clock != null && clock.elapsed >= time) {
        return false;
      }
      final place = _from == null ? _next : _from[_next];
      _next++;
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
    return true;
  }
}

/// What is shown of all items. An item gets its score when somebody reads it.
class _ShownItems(
  final List<SuggestItem> _all,
  final Uint32List _places,
  final Int32List _scores,

  /// The origin of each item, and what was typed by origin.
  final Int32List _origins,
  final List<SuggestWord?> _words,
) extends ListBase<SuggestItem> {
  @override
  int get length => _places.length;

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
  void operator []=(int index, SuggestItem value) => length = 0;
}
