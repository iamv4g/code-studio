import 'dart:math';

import 'package:collection/collection.dart';

import '../../../../base/common/strings.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/edit_operation.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/model.dart';
import '../../../common/model/text_model.dart';
import '../../../common/text_model_edit_source.dart';
import 'snippet_parser.dart';
import 'snippet_transform.dart';
import 'snippet_variables.dart';

/// How a snippet comes into the text.
class const SnippetInsertOptions({
  /// How many characters before and after the cursor it takes the place of.
  final int overwriteBefore = 0,
  final int overwriteAfter = 0,

  /// Whether its lines are to stand as deep as the line of the cursor, and with the
  /// white space that the text uses.
  final bool adjustWhitespace = true,

  /// For the variable `CLIPBOARD`. Who inserts a snippet reads it before, if
  /// [SnippetParser.guessNeedsClipboard] says so.
  final String? clipboardText,

  /// What was selected at the cursor with an index before the user typed over it.
  final OvertypedText? Function(int selectionIndex)? overtyped,
});

/// A snippet for a place that is not a cursor.
class const SnippetEdit(
  final Range range,
  final String template, {

  /// Whether the lines stay as they are. Null goes by
  /// [SnippetInsertOptions.adjustWhitespace].
  final bool? keepWhitespace,
});

/// What one edit brings into the text: where it begins in the text of the snippet, how many
/// placeholders come before it, and how deep the line stands where it goes.
typedef SnippetPart = ({int start, int firstPlaceholder, String indentation});

/// The snippet of an insertion at one cursor, or that of several [SnippetEdit]s.
class OneSnippet(
  var TextmateSnippet _snippet,

  /// The edits that bring it into the text.
  final List<SnippetPart> _parts,
) {
  TextmateSnippet get snippet => _snippet;

  /// As it was before another one went into it, if one has.
  TextmateSnippet? _withoutNested;

  /// Where the edits have put their texts, as offsets, and where these end.
  List<int> _offsets = const [];
  List<Position> _ends = const [];

  /// Those with the same number, in the order in which the user comes to them.
  late List<List<Placeholder>> _groups = _groupsOf(snippet);
  int _groupIndex = -1;

  final Map<Placeholder, _Place> _places = {};

  static List<List<Placeholder>> _groupsOf(TextmateSnippet snippet) {
    final byIndex = <int, List<Placeholder>>{};
    for (final placeholder in snippet.placeholders) {
      (byIndex[placeholder.index] ??= []).add(placeholder);
    }
    return byIndex.values.toList()
      ..sort((a, b) => Placeholder.compareByIndex(a.first, b.first));
  }

  /// Tells where the text is now, from the [undoEdits] of the edits, one for each.
  void initialize(List<ValidEditOperation> undoEdits) {
    _offsets = [for (final edit in undoEdits) edit.textChange.newPosition];
    _ends = [for (final edit in undoEdits) edit.range.endPosition];
  }

  /// As it was after [initialize], when the text is again as it was then.
  void _restore() {
    _snippet = _withoutNested ?? _snippet;
    _withoutNested = null;
    _groups = _groupsOf(_snippet);
    _groupIndex = -1;
    _places.clear();
  }

  List<Placeholder> get _active =>
      _groupIndex < 0 ? const [] : _groups[_groupIndex];

  bool get hasPlaceholder => _groups.isNotEmpty;
  bool get isAtFirstPlaceholder => _groupIndex <= 0;
  bool get isAtLastPlaceholder => _placesLeft == 0;
  int get _placesLeft => _groups.length - 1 - _groupIndex;

  /// Whether it is only a text, with the cursor at its end.
  bool get isTrivialSnippet => switch (snippet.placeholders) {
    [] => true,
    [final only] =>
      only.isFinalTabstop && identical(snippet.rightMostDescendant, only),
    _ => false,
  };

  bool get hasChoice =>
      snippet.placeholders.any((placeholder) => placeholder.choice != null);

  // region Places

  /// Where the placeholders are that have no decoration yet.
  List<_NewPlace> _placesToAdd(ITextModel text) {
    final result = <_NewPlace>[];
    var part = 0;
    for (final (index, (:placeholder, :start, :end))
        in snippet.placeholderPlaces.indexed) {
      // Not by the offset: one can end where the next begins.
      while (part + 1 < _parts.length &&
          _parts[part + 1].firstPlaceholder <= index) {
        part++;
      }
      if (_places.containsKey(placeholder)) continue;
      final (start: partStart, firstPlaceholder: _, :indentation) =
          _parts[part];
      final offset = _offsets[part] - partStart;
      result.add((
        snippet: this,
        placeholder: placeholder,
        range: .fromPositions(
          text.getPositionAt(offset + start),
          text.getPositionAt(offset + end),
        ),
        indentation: indentation,
      ));
    }
    return result;
  }

  Range? _rangeOf(ITextModel text, Placeholder placeholder) =>
      switch (_places[placeholder]) {
        null => null,
        final place => text.getDecorationRange(place.id),
      };

  /// Goes one on, one back, or with null nowhere, and returns what is to be selected.
  List<Selection> _move(
    ITextModel text,
    IModelDecorationsChangeAccessor accessor, {
    required bool? isForward,
  }) {
    if (_groups.isEmpty) return const [];
    // One that the user has removed is left out.
    do {
      final next = switch (isForward) {
        null => _groupIndex,
        true => _groupIndex + 1,
        false => _groupIndex - 1,
      };
      if (next == _groupIndex || next < 0 || next >= _groups.length) break;
      _groupIndex = next;
    } while (_active.every((placeholder) => _isRemoved(text, placeholder)));

    // A place grows when the user types at its edge, but only the one where they are,
    // with those around it.
    final active = {
      for (final placeholder in _active) ...[
        placeholder,
        ...placeholder.enclosingPlaceholders,
      ],
    };
    _places.forEach((placeholder, place) {
      final isActive = active.contains(placeholder);
      if (isActive == place.isActive) return;
      place.isActive = isActive;
      if (!placeholder.isFinalTabstop) {
        accessor.changeDecorationOptions(
          place.id,
          isActive ? SnippetSession._active : SnippetSession._inactive,
        );
      }
    });
    return [
      for (final placeholder in _active)
        if (_rangeOf(text, placeholder) case final range?)
          .fromRange(range, .ltr),
    ];
  }

  /// Whether [placeholder], or one around it, had a text and has none now.
  bool _isRemoved(ITextModel text, Placeholder placeholder) =>
      [placeholder, ...placeholder.enclosingPlaceholders].any(
        (placeholder) =>
            (_rangeOf(text, placeholder)?.isEmpty ?? true) &&
            _hasText(placeholder),
      );

  static bool _hasText(Marker marker) =>
      marker.length > 0 || marker.children.any(_hasText);

  List<Placeholder>? _groupWith(int index, {required int near}) {
    bool isIt(List<Placeholder> group) => group.first.index == index;
    return near < _groups.length && isIt(_groups[near])
        ? _groups[near]
        : _groups.where(isIt).firstOrNull;
  }

  // endregion

  /// Puts each of [nested] in the place of the active placeholder beside it. Their
  /// placeholders come after those before it, and before those that follow.
  void _merge(
    ITextModel text,
    IModelDecorationsChangeAccessor accessor,
    Map<Placeholder, OneSnippet> nested,
  ) {
    final keys = <Placeholder, (int, int)>{
      for (final (index, group) in _groups.indexed)
        for (final placeholder in group) placeholder: (index, 0),
    };
    final wasFinal = _active.any((placeholder) => placeholder.isFinalTabstop);
    _withoutNested ??= _snippet.clone();
    final newPlaces = <_NewPlace>[];
    nested.forEach((placeholder, other) {
      newPlaces.addAll(other._placesToAdd(text));
      for (final inner in other.snippet.placeholders) {
        keys[inner] = (_groupIndex, inner.isFinalTabstop ? _last : inner.index);
      }
      placeholder.replaceWith([...other.snippet.children]);
    });

    // What was inside of the active one is gone.
    final left = snippet.placeholders.toSet();
    _places.removeWhere((placeholder, place) {
      if (left.contains(placeholder)) return false;
      accessor.removeDecoration(place.id);
      return true;
    });

    final order = {for (final placeholder in left) keys[placeholder]!}.toList()
      ..sort((a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1 - b.$1);
    final newIndexes = {
      for (final (index, key) in order.indexed) key: index + 1,
      if (wasFinal) (_groupIndex, _last): 0,
    };
    for (final placeholder in left) {
      if (!placeholder.isFinalTabstop || keys[placeholder]!.$1 == _groupIndex) {
        placeholder.index = newIndexes[keys[placeholder]]!;
      }
    }
    _groupIndex = order.indexWhere((key) => key.$1 == _groupIndex);
    _groups = _groupsOf(snippet);
    _addPlaces(accessor, [
      for (final place in newPlaces)
        (
          snippet: this,
          placeholder: place.placeholder,
          range: place.range,
          indentation: place.indentation,
        ),
    ]);
  }

  /// After every number that a placeholder can have.
  static const _last = 0x1fffffffffffff;

  static void _addPlaces(
    IModelDecorationsChangeAccessor accessor,
    List<_NewPlace> places,
  ) {
    final ids = accessor.deltaDecorations(const [], [
      for (final (:placeholder, :range, snippet: _, indentation: _) in places)
        .new(
          range: range,
          options: placeholder.isFinalTabstop
              ? SnippetSession._final
              : SnippetSession._inactive,
        ),
    ]);
    for (final (index, place) in places.indexed) {
      place.snippet._places[place.placeholder] = _Place(
        ids[index],
        place.indentation,
      );
    }
  }
}

typedef _NewPlace = ({
  OneSnippet snippet,
  Placeholder placeholder,
  Range range,
  String indentation,
});

/// Where a placeholder is: the decoration [id] follows it.
class _Place(
  final String id,

  /// How deep the line stands into which the snippet went.
  final String indentation,
) {
  bool isActive = false;
}

/// A snippet in the text of an editor, at all cursors, until the user has gone through its
/// placeholders.
class SnippetSession._(
  final CodeEditor _editor,
  final List<SnippetEdit>? _snippetEdits,
  final String _template,
  final SnippetInsertOptions _options,
) {
  /// The snippet [template] at all cursors of [editor].
  new(
    CodeEditor editor,
    String template, [
    SnippetInsertOptions options = const SnippetInsertOptions(),
  ]) : this._(editor, null, template, options);

  /// A snippet at other places, whose placeholders belong together.
  new ofEdits(
    CodeEditor editor,
    List<SnippetEdit> edits, [
    SnippetInsertOptions options = const SnippetInsertOptions(),
  ]) : this._(editor, edits, '', options);

  static final _active = ModelDecorationOptions(
    description: 'snippet-placeholder-1',
    stickiness: .alwaysGrowsWhenTypingAtEdges,
    className: 'snippet-placeholder',
  );
  static final _inactive = ModelDecorationOptions(
    description: 'snippet-placeholder-2',
    stickiness: .neverGrowsWhenTypingAtEdges,
    className: 'snippet-placeholder',
  );
  static final _final = ModelDecorationOptions(
    description: 'snippet-placeholder-3',
    stickiness: .neverGrowsWhenTypingAtEdges,
    className: 'finish-snippet-placeholder',
  );

  List<OneSnippet> _snippets = const [];

  /// The ids of the decorations are those of this text.
  late final ITextModel _text = _editor.text;
  bool _isDisposed = false;

  /// Whether the editor still shows the text with the snippet.
  bool get isHere =>
      !_isDisposed && _editor.hasOpenText && identical(_editor.text, _text);

  /// The version of the text with the snippet, before anybody else has changed it.
  int? _versionInserted;

  /// Whether the text is again as it was after [insert].
  bool get isInsertedAgain => _text.alternativeVersionId == _versionInserted;

  /// Goes back to the first placeholder after [dispose], when [isInsertedAgain]. The
  /// cursors stay where they are.
  void restore() {
    _isDisposed = false;
    for (final snippet in _snippets) {
      snippet._restore();
    }
    _select(isForward: true);
  }

  /// Removes what it has in the text.
  void dispose() {
    final ids = [
      for (final snippet in _snippets)
        for (final place in snippet._places.values) place.id,
    ];
    if (isHere) {
      _editor.changeDecorations(
        (accessor) => accessor.deltaDecorations(ids, const []),
      );
    }
    _isDisposed = true;
  }

  // region From a template to edits

  /// Gives the lines of [snippet] the line ending of [model] and, with
  /// [adjustIndentation], the white space that it uses, and those after the first also
  /// [indentation]. Choices stay as they are, without what ends their lines.
  static void adjustWhitespace(
    ITextModel model,
    String indentation,
    TextmateSnippet snippet, {
    required bool adjustIndentation,
  }) {
    var isAtStart = true;
    var isAfterLineEnding = false;
    void goOn(String text) {
      if (text.isEmpty) return;
      isAtStart = false;
      isAfterLineEnding = text.endsWith('\n') || text.endsWith('\r');
    }

    snippet.walk((marker) {
      switch (marker) {
        case Text():
          final lines = splitLines(marker.value);
          if (adjustIndentation) {
            for (var i = 0; i < lines.length; i++) {
              if (i > 0 || isAfterLineEnding) {
                lines[i] = model.normalizeIndentation(indentation + lines[i]);
              } else if (isAtStart) {
                lines[i] = model.normalizeIndentation(lines[i]);
              }
            }
          }
          marker.value = lines.join(model.eol);
          goOn(marker.value);
        case Choice(:final options):
          final choice = Choice([
            for (final option in options) splitLines(option).join(model.eol),
          ]);
          goOn(choice.text);
          marker.replaceWith([choice]);
        default:
      }
      return true;
    });
  }

  /// The characters [overwriteBefore] and [overwriteAfter] the cursor of [selection], or
  /// [selection] if there are to be none.
  static Selection adjustSelection(
    ITextModel model,
    Selection selection,
    int overwriteBefore,
    int overwriteAfter,
  ) {
    if (overwriteBefore == 0 && overwriteAfter == 0) return selection;
    final Selection(:positionLineNumber, :positionColumn) = selection;
    return .fromRange(
      model.validateRange(
        Range(
          positionLineNumber,
          positionColumn - overwriteBefore,
          positionLineNumber,
          positionColumn + overwriteAfter,
        ),
      ),
      selection.direction,
    );
  }

  static ({List<SingleEditOperation> edits, List<OneSnippet> snippets})
  createEditsAndSnippetsFromSelections(
    CodeEditor editor,
    String template,
    SnippetInsertOptions options, {
    required bool enforceFinalTabstop,
  }) {
    final SnippetInsertOptions(:overwriteBefore, :overwriteAfter) = options;
    final model = editor.text;
    final selections = editor.selections;
    final primary = selections.first;
    final resolvers = _Resolvers(editor, options, selections.length);

    // What the snippet takes the place of at the first cursor. Other cursors only give
    // the same away.
    Selection before(Selection selection) =>
        adjustSelection(model, selection, overwriteBefore, 0);
    Selection after(Selection selection) =>
        adjustSelection(model, selection, 0, overwriteAfter);
    final textBefore = overwriteBefore == 0
        ? null
        : model.getValueInRange(before(primary));
    final textAfter = overwriteAfter == 0
        ? null
        : model.getValueInRange(after(primary));
    Selection withExtensions(Selection selection) {
      var (start, end) = (selection, selection);
      if (textBefore != null) {
        final extension = before(selection);
        if (model.getValueInRange(extension) == textBefore) start = extension;
      }
      if (textAfter != null) {
        final extension = after(selection);
        if (model.getValueInRange(extension) == textAfter) end = extension;
      }
      return selection
          .setStartPosition(start.startLineNumber, start.startColumn)
          .setEndPosition(end.endLineNumber, end.endColumn);
    }

    final parsed = SnippetParser().parse(
      template,
      insertFinalTabstop: true,
      enforceFinalTabstop: enforceFinalTabstop,
    );
    final hasVariables = _hasVariable(parsed);

    // Lines that stand equally deep get the same.
    final adjusted =
        <(String, bool), ({TextmateSnippet snippet, String text})>{};
    final lines = _Lines(model);
    final depth = lines.depthOf(primary.positionLineNumber);

    final wanted = [for (final each in selections) withExtensions(each)];
    final ranges = _separate(wanted);
    final edits = <SingleEditOperation>[];
    final snippets = <OneSnippet>[];
    for (final (index, selection) in selections.indexed) {
      final range = ranges[index];
      final indentation = lines.indentationBefore(wanted[index].startPosition);
      final adjustIndentation =
          options.adjustWhitespace ||
          depth != lines.depthOf(selection.positionLineNumber);
      var (:snippet, :text) = adjusted.putIfAbsent(
        (indentation, adjustIndentation),
        () {
          final snippet = parsed.clone();
          adjustWhitespace(
            model,
            indentation,
            snippet,
            adjustIndentation: adjustIndentation,
          );
          return (snippet: snippet, text: snippet.text);
        },
      );
      snippet = snippet.clone();
      if (hasVariables) {
        resolvers.resolve(snippet, selection, index);
        text = snippet.text;
      }
      edits.add(_toEdit(range, text, index));
      snippets.add(
        OneSnippet(snippet, [
          (start: 0, firstPlaceholder: 0, indentation: indentation),
        ]),
      );
    }
    return (edits: edits, snippets: snippets);
  }

  /// Two that share some characters cannot both be replaced: the later one begins where the
  /// earlier one ends.
  static List<Range> _separate(List<Range> ranges) {
    final result = [...ranges];
    Range? last;
    for (final (index, range) in _sort(ranges)) {
      if (last != null && range.startPosition.isBefore(last.endPosition)) {
        final start = last.endPosition;
        final end = range.endPosition;
        result[index] = .fromPositions(
          start,
          start.isBefore(end) ? end : start,
        );
      }
      last = result[index];
    }
    return result;
  }

  /// With the index of each. Equal ones stay in their order.
  static List<(int, Range)> _sort(List<Range> ranges) =>
      ranges.indexed.toList()..sort((a, b) {
        final result = Range.compareRangesUsingStarts(a.$2, b.$2);
        return result == 0 ? a.$1 - b.$1 : result;
      });

  static int _countPlaceholders(List<Marker> markers) => markers.fold(
    0,
    (count, marker) =>
        count +
        (marker is Placeholder ? 1 : 0) +
        _countPlaceholders(marker.children),
  );

  static bool _hasVariable(Marker marker) =>
      marker is Variable || marker.children.any(_hasVariable);

  /// The mark says later which edit it is that the text wants to undo: a text can add
  /// others, and gives those that touch in the order of their places.
  static SingleEditOperation _toEdit(Range range, String text, int index) =>
      SingleEditOperation(
        range: range,
        text: text,
        identifier: .new(index, 0),
        isTracked: true,
      );

  static ({List<SingleEditOperation> edits, List<OneSnippet> snippets})
  createEditsAndSnippetsFromEdits(
    CodeEditor editor,
    List<SnippetEdit> snippetEdits,
    SnippetInsertOptions options, {
    required bool enforceFinalTabstop,
  }) {
    if (snippetEdits.isEmpty) return (edits: const [], snippets: const []);
    final model = editor.text;
    final resolvers = _Resolvers(editor, options, snippetEdits.length);
    final lines = _Lines(model);
    final parser = SnippetParser();

    // The variables count the edits in the order in which they came.
    final sorted = [
      for (final (index, _) in _sort([
        for (final edit in snippetEdits) edit.range,
      ]))
        (index, snippetEdits[index]),
    ];
    for (var i = 1; i < sorted.length; i++) {
      if (sorted[i].$2.range.startPosition.isBefore(
        sorted[i - 1].$2.range.endPosition,
      )) {
        return (edits: const [], snippets: const []);
      }
    }

    final snippet = TextmateSnippet();
    final partEnds = <int>[];
    final indentations = <String>[];
    for (final (index, edit) in sorted) {
      final part = parser.parse(edit.template);
      final adjustIndentation = switch (edit.keepWhitespace) {
        null => options.adjustWhitespace,
        final keepsWhitespace => !keepsWhitespace,
      };
      final indentation = lines.indentationBefore(edit.range.startPosition);
      adjustWhitespace(
        model,
        indentation,
        part,
        adjustIndentation: adjustIndentation,
      );
      resolvers.resolve(part, .fromRange(edit.range, .ltr), index);
      snippet.addPartsOf(part);
      partEnds.add(snippet.children.length);
      indentations.add(adjustIndentation ? indentation : '');
    }
    // Only now: a placeholder can get its text from a later edit.
    parser.fillIn(snippet);

    final edits = <SingleEditOperation>[];
    final parts = <SnippetPart>[];
    var start = 0;
    var firstPlaceholder = 0;
    for (final (i, (_, edit)) in sorted.indexed) {
      final markers = snippet.children.sublist(
        i == 0 ? 0 : partEnds[i - 1],
        partEnds[i],
      );
      final text = [for (final marker in markers) marker.text].join();
      edits.add(_toEdit(edit.range, text, i));
      parts.add((
        start: start,
        firstPlaceholder: firstPlaceholder,
        indentation: indentations[i],
      ));
      start += text.length;
      firstPlaceholder += _countPlaceholders(markers);
    }
    parser.ensureFinalTabstop(
      snippet,
      enforce: enforceFinalTabstop,
      insert: true,
    );
    return (edits: edits, snippets: [OneSnippet(snippet, parts)]);
  }

  // endregion

  /// Makes the edits and goes to the first placeholder. Returns whether it could: not in
  /// an editor that is read-only, and not if two of the [SnippetEdit]s overlap.
  bool insert([TextModelEditSource reason = .snippet]) {
    final edits = _snippetEdits;
    final (edits: operations, :snippets) = edits == null
        ? createEditsAndSnippetsFromSelections(
            _editor,
            _template,
            _options,
            enforceFinalTabstop: false,
          )
        : createEditsAndSnippetsFromEdits(
            _editor,
            edits,
            _options,
            enforceFinalTabstop: false,
          );
    if (operations.isEmpty || !isHere) return false;
    final isDone = _editor.edit(
      operations,
      source: reason.source,
      reason: reason,
      selections: (undoEdits) {
        _initialize(snippets, undoEdits);
        _snippets = snippets;
        _versionInserted = _text.alternativeVersionId;
        return _select(isForward: true);
      },
    );
    if (isDone && isHere) _editor.reveal(_editor.selection);
    return isDone;
  }

  static List<ValidEditOperation> _initialize(
    List<OneSnippet> snippets,
    List<ValidEditOperation> undoEdits,
  ) {
    final ours = [
      for (final edit in undoEdits)
        if (edit.identifier != null) edit,
    ]..sort((a, b) => a.identifier!.major - b.identifier!.major);
    var start = 0;
    for (final snippet in snippets) {
      final end = start + snippet._parts.length;
      snippet.initialize(ours.sublist(start, end));
      start = end;
    }
    return ours;
  }

  /// Puts the snippet [template] at the cursors, which are at the active placeholders. Its
  /// placeholders become part of this session, unless it is only a text.
  void merge(
    String template, [
    SnippetInsertOptions options = const SnippetInsertOptions(),
  ]) {
    if (!isHere) return;
    final (:edits, :snippets) = createEditsAndSnippetsFromSelections(
      _editor,
      template,
      options,
      enforceFinalTabstop: true,
    );
    _editor.edit(
      edits,
      source: TextModelEditSource.snippet.source,
      reason: .snippet,
      selections: (undoEdits) {
        final ours = _initialize(snippets, undoEdits);
        if (!snippets.first.isTrivialSnippet && _mergeAll(snippets)) {
          return _select(isForward: null);
        }
        return [
          for (final edit in ours) .fromPositions(edit.range.endPosition),
        ];
      },
    );
  }

  /// Whether there was one of [nested] for each active placeholder. Cursors can have
  /// become one, and the user can have added others.
  bool _mergeAll(List<OneSnippet> nested) {
    final active = [
      for (final snippet in _snippets)
        for (final placeholder in snippet._active)
          if (snippet._rangeOf(_text, placeholder) case final range?)
            (snippet: snippet, placeholder: placeholder, range: range),
    ];
    final count = _snippets.fold(
      0,
      (count, snippet) => count + snippet._active.length,
    );
    if (active.length != count || count != nested.length) return false;
    // By their places: the cursors can be in another order. After an undo several can
    // have the same one. Then that of their snippets in the text decides, and within a
    // snippet they are in order already.
    mergeSort(
      active,
      compare: (a, b) =>
          switch (Range.compareRangesUsingStarts(a.range, b.range)) {
            0 => a.snippet._offsets.first - b.snippet._offsets.first,
            final result => result,
          },
    );
    final sorted = [...nested];
    mergeSort(sorted, compare: (a, b) => a._offsets.first - b._offsets.first);
    final pairs = <OneSnippet, Map<Placeholder, OneSnippet>>{};
    for (final (index, (:snippet, :placeholder, range: _)) in active.indexed) {
      (pairs[snippet] ??= {})[placeholder] = sorted[index];
    }
    _editor.changeDecorations((accessor) {
      pairs.forEach((snippet, nested) {
        snippet._merge(_text, accessor, nested);
      });
    });
    return true;
  }

  // region Going from one to the next

  void next() => _go(isForward: true);
  void previous() => _go(isForward: false);

  void _go({required bool isForward}) {
    if (!isHere) return;
    _transform();
    if (!isHere) return;
    final selections = _select(isForward: isForward);
    if (selections.isEmpty || !isHere) return;
    _editor
      ..selections = selections
      ..reveal(
        .fromPositions(selections.first.position),
        place: .centerIfOutsideViewport,
      );
  }

  /// Makes of the text of the placeholder that the user leaves what the snippet wants.
  void _transform() {
    final runner = TransformRunner();
    // Lines that stand equally deep get the same.
    final transforms = <(Transform, String), Transform>{};
    final changes = <Placeholder, SingleEditOperation>{};
    for (final snippet in _snippets) {
      for (final placeholder in snippet._active) {
        final place = snippet._rangeOf(_text, placeholder);
        final transform = placeholder.transform;
        if (transform == null || place == null) continue;
        // After an undo it can end in the middle of a character, where no edit can.
        final range = _text.validateRange(place);
        final indentation = snippet._places[placeholder]!.indentation;
        final value = _text.getValueInRange(range);
        final result = runner.run(
          transforms[(transform, indentation)] ??= transform.withTexts(
            (text) => _indent(text, indentation),
          ),
          value,
        );
        if (result != value) changes[placeholder] = .replace(range, result);
      }
    }
    if (changes.isEmpty) return;
    final operations = [
      for (final MapEntry(key: placeholder, value: operation)
          in changes.entries)
        if (!placeholder.enclosingPlaceholders.any(changes.containsKey))
          operation,
    ];
    // Many can be empty at the same place, and stay in their order.
    mergeSort(
      operations,
      compare: (a, b) => Range.compareRangesUsingStarts(a.range, b.range),
    );
    // After an undo two can share a character.
    Range? last;
    operations.removeWhere((operation) {
      final isFree = switch (last) {
        null => true,
        final last => last.endPosition.isBeforeOrEqual(
          operation.range.startPosition,
        ),
      };
      if (isFree) last = operation.range;
      return !isFree;
    });
    _editor.edit(operations, source: 'snippet.placeholderTransform');
  }

  /// The lines of [text] after the first as deep as [indentation].
  String _indent(String text, String indentation) {
    final lines = splitLines(text);
    for (var i = 1; i < lines.length; i++) {
      lines[i] = _text.normalizeIndentation(indentation + lines[i]);
    }
    return lines.join(_text.eol);
  }

  /// Goes to the next or the previous placeholder, or with null to none, and returns what
  /// is to be selected.
  List<Selection> _select({required bool? isForward}) =>
      _editor.changeDecorations((accessor) {
        OneSnippet._addPlaces(accessor, [
          for (final snippet in _snippets)
            if (snippet._places.isEmpty) ...snippet._placesToAdd(_text),
        ]);
        return [
          for (final snippet in _snippets)
            if (!snippet.hasPlaceholder)
              for (final end in snippet._ends) Selection.fromPositions(end)
            else
              ...snippet._move(_text, accessor, isForward: isForward),
        ];
      }) ??
      const [];

  // endregion

  // All of them have the same placeholders.
  OneSnippet? get _first => _snippets.firstOrNull;

  bool get hasPlaceholder => _first?.hasPlaceholder ?? false;
  bool get isAtFirstPlaceholder => _first?.isAtFirstPlaceholder ?? true;
  bool get isAtLastPlaceholder => _first?.isAtLastPlaceholder ?? true;

  /// How many places the user can still go on.
  int get placesLeft => _first?._placesLeft ?? 0;
  bool get hasChoice => _first?.hasChoice ?? false;

  /// What the user can choose from at the first active placeholder, and where it is.
  ({Choice choice, Range range})? get activeChoice {
    final snippet = isHere ? _first : null;
    final placeholder = snippet?._active.firstOrNull;
    return switch ((placeholder?.choice, placeholder)) {
      (final choice?, final placeholder?) => switch (snippet!._rangeOf(
        _text,
        placeholder,
      )) {
        null => null,
        final range => (choice: choice, range: range),
      },
      _ => null,
    };
  }

  /// Whether each cursor is in a placeholder, all in those with the same number, and none
  /// of those is without a cursor.
  bool get isSelectionWithinPlaceholders {
    final first = _first;
    if (!isHere || first == null || !first.hasPlaceholder) return false;
    final selections = _editor.selections;
    if (selections.length < _snippets.length) return false;
    List<Selection>? sorted;
    bool isWithin(int groupIndex) {
      final placeholder = first._groups[groupIndex].first;
      if (placeholder.isFinalTabstop) return false;
      final ranges = <Range>[];
      final groups = [
        for (final snippet in _snippets)
          ?snippet._groupWith(placeholder.index, near: groupIndex),
      ];
      final count = groups.fold(0, (count, group) => count + group.length);
      if (groups.length != _snippets.length || count != selections.length) {
        return false;
      }
      for (final (index, group) in groups.indexed) {
        for (final placeholder in group) {
          final range = _snippets[index]._rangeOf(_text, placeholder);
          if (range == null) return false;
          ranges.add(range);
        }
      }
      ranges.sort(Range.compareRangesUsingStarts);
      final cursors = sorted ??= [...selections]
        ..sort(Range.compareRangesUsingStarts);
      for (final (index, range) in ranges.indexed) {
        if (!range.containsRange(cursors[index])) return false;
      }
      return true;
    }

    // Most often they are in the active one.
    final active = max(first._groupIndex, 0);
    if (isWithin(active)) return true;
    for (var index = 0; index < first._groups.length; index++) {
      if (index != active && isWithin(index)) return true;
    }
    return false;
  }

  /// From the first to the last placeholder, or null if there is none.
  Range? get enclosingRange {
    if (!isHere) return null;
    Range? result;
    for (final snippet in _snippets) {
      for (final placeholder in snippet._places.keys) {
        if (snippet._rangeOf(_text, placeholder) case final range?) {
          result = result?.plusRange(range) ?? range;
        }
      }
    }
    return result;
  }
}

/// How deep lines stand. Many cursors can be in the same long line.
class _Lines(final ITextModel _model) {
  final Map<int, ({String indentation, int depth})> _known = {};

  ({String indentation, int depth}) _read(int lineNumber) =>
      _known[lineNumber] ??= (
        indentation: getLeadingWhitespace(_model.getLineContent(lineNumber)),
        depth: _model.getLineFirstNonWhitespaceColumn(lineNumber),
      );

  int depthOf(int lineNumber) => _read(lineNumber).depth;

  /// The white space at the start of the line, as far as it is before [position].
  String indentationBefore(Position position) {
    final indentation = _read(position.lineNumber).indentation;
    return indentation.substring(
      0,
      min(indentation.length, position.column - 1),
    );
  }
}

/// Knows all variables. What is the same at all cursors is made once.
class _Resolvers(
  final CodeEditor _editor,
  final SnippetInsertOptions _options,
  final int _count,
) {
  late final List<IVariableResolver> _shared = () {
    final environment = _editor.services.snippetEnvironment;
    return [
      ModelBasedVariableResolver(environment, _editor.text),
      TimeBasedVariableResolver(environment),
      WorkspaceBasedVariableResolver(environment),
      RandomBasedVariableResolver(environment),
    ];
  }();

  late final SnippetClipboard _clipboard = SnippetClipboard(
    _options.clipboardText,
    selectionCount: _count,
    isSpread: _editor.getOption(.multiCursorPaste) == .spread,
  );

  final TransformRunner _runner = TransformRunner();

  void resolve(TextmateSnippet snippet, Selection selection, int index) =>
      snippet.resolveVariables(
        CompositeSnippetVariableResolver([
          ..._shared,
          ClipboardBasedVariableResolver(_clipboard, index),
          SelectionBasedVariableResolver(
            _editor.text,
            selection,
            index,
            overtyped: _options.overtyped,
          ),
          CommentBasedVariableResolver(
            _editor.text,
            selection,
            _editor.services.languageConfigurations,
          ),
        ]),
        runner: _runner,
        lineEnding: _editor.text.eol,
      );
}
