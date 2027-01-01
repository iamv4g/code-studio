import '../../../../base/common/async.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../browser/editor_extensions.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/model.dart';
import '../../../common/model/text_model.dart';
import '../../find/browser/find_controller.dart';
import '../../find/browser/find_state.dart';
import '../../word_highlighter/browser/highlight_decorations.dart';
import '../../word_highlighter/browser/near_places.dart';
import 'multicursor.dart';

/// The matches of [search] in [text] at a version of it, or the nearest of them.
typedef _Found = ({
  ITextModel text,
  int versionId,
  SelectedTextSearch search,
  String? wordSeparators,
  PlaceSearch finder,
  NearPlaces places,
});

/// Marks the other places with the text that is selected in one editor.
///
/// It looks for them with [MultiCursorController], so that they are those that a next
/// match can be. As long as nothing is selected it has nothing to do, and keeps nothing.
class SelectionHighlighter(final CodeEditor _editor) extends Disposable {
  static const contribution = EditorContribution(SelectionHighlighter.new);

  this {
    registerDisposable(
      _editor.onDidChangeOptions.listen((event) {
        if (event.hasChanged(.selectionHighlight)) _listen();
        if (event.hasChanged(.selectionHighlight) ||
            event.hasChanged(.selectionHighlightMaxLength) ||
            event.hasChanged(.selectionHighlightMultiline) ||
            event.hasChanged(.selectedTextMatchMode) ||
            event.hasChanged(.occurrencesHighlight) ||
            event.hasChanged(.wordSeparators)) {
          update();
        }
      }),
    );
    _listen();
    update();
  }

  /// What it listens to while the option is on.
  late final _listeners = registerDisposable(DisposableStore());

  /// Runs after the text has changed while something is selected, and never at rest.
  late final _soon = registerDisposable(
    RunOnceScheduler(update, const Duration(milliseconds: 300)),
  );

  _Found? _found;
  late final _watcher = registerDisposable(
    NearPlacesWatcher(_editor, () {
      // After a change of the text, [_soon] looks again.
      if (_found?.versionId == _editor.text.versionId) {
        _update(isMoreInView: true);
      }
    }),
  );

  /// The decoration of each match of [_found], or null where a selection is.
  List<String?> _shown = const [];
  ITextModel? _shownIn;
  late ModelDecorationOptions _shownOptions;

  bool get _isOff => !_editor.getOption(.selectionHighlight);

  void _listen() {
    _listeners.clear();
    if (_isOff) return;
    _listeners
      ..add(_editor.onDidChangeCursor.listen((_) => update()))
      ..add(
        _editor.onDidChangeContent.listen((_) {
          if (!_editor.selection.isEmpty) _soon.schedule();
        }),
      )
      ..add(_editor.onDidChangeText.listen((_) => update()))
      ..add(
        // The find box counts only while it has the keyboard.
        _editor.onDidChangeTextFocus.listen((_) => update()),
      );
    if (MultiCursorController.of(_editor) case final sessions?) {
      _listeners.add(sessions.onDidEndSession.listen((_) => update()));
    }
    if (FindController.of(_editor)?.state case final state?) {
      _listeners.add(
        state.onDidChange.listen((event) {
          if (event.has(.searchString) ||
              event.has(.isRevealed) ||
              event.has(.isRegex) ||
              event.has(.wholeWord) ||
              event.has(.matchCase)) {
            update();
          }
        }),
      );
    }
  }

  /// Shows the marks for what is selected now.
  void update() => _update(isMoreInView: false);

  /// With [isMoreInView] the editor shows lines that were not searched.
  void _update({required bool isMoreInView}) {
    _soon.cancel();
    final text = _editor.hasOpenText ? _editor.text : null;
    if (text != _shownIn) {
      // The editor took them out of the old text. Another one can have the same ids.
      _shown = const [];
      _found = null;
      _watcher.watch(null);
      _shownIn = text;
    }
    if (text == null) return;
    final search = _searchForSelection();
    if (search == null) {
      _found = null;
      _watcher.watch(null);
      if (_shown.isNotEmpty) _replace(const [], const []);
      return;
    }
    final last = _found;
    final found = _find(search, isMoreInView: isMoreInView);
    final matches = found.places.ranges;
    final isSelected = _findSelected(matches);
    final options = HighlightDecorations.forSelection(
      hasSymbolMarks:
          _editor.getOption(.occurrencesHighlight) != .off &&
          _editor.services.languageFeatures.documentHighlight.has(_editor.text),
    );
    if (identical(found, last) && options == _shownOptions) {
      _change(matches, isSelected);
    } else {
      _found = found;
      _shownOptions = options;
      _watcher.watch(found.places);
      _replace(matches, isSelected);
    }
  }

  /// Null if there is nothing to mark.
  SelectedTextSearch? _searchForSelection() {
    final Selection(:isEmpty, :startLineNumber, :endLineNumber) =
        _editor.selection;
    if (isEmpty ||
        _isOff ||
        _editor.text.isTooLargeForTokenization ||
        startLineNumber != endLineNumber &&
            !_editor.getOption(.selectionHighlightMultiline)) {
      return null;
    }
    final maxLength = _editor.getOption(.selectionHighlightMaxLength);
    final search = MultiCursorController.of(_editor)
        ?.selectedText(maxLength: maxLength == 0 ? null : maxLength);
    if (search == null || _isBlank(search.text)) return null;
    final box = FindController.of(_editor)?.state;
    return box != null && _isShownBy(box, search) ? null : search;
  }

  static bool _isBlank(String text) => !text.contains(_notBlank);
  static final _notBlank = RegExp(r'[^ \t]');

  /// Whether the find box marks the same places.
  static bool _isShownBy(FindReplaceState box, SelectedTextSearch search) {
    final (:text, :wholeWord, :matchCase) = search;
    return box.isRevealed &&
        !box.isRegex &&
        box.wholeWord == wholeWord &&
        box.matchCase == matchCase &&
        (matchCase
            ? box.searchString == text
            : box.searchString.toLowerCase() == text.toLowerCase());
  }

  _Found _find(SelectedTextSearch search, {required bool isMoreInView}) {
    final text = _editor.text;
    final wordSeparators = search.wholeWord
        ? _editor.getOption(.wordSeparators)
        : null;
    PlaceSearch? finder;
    if (_found case final last?
        when last.text == text &&
            last.versionId == text.versionId &&
            last.search == search &&
            last.wordSeparators == wordSeparators) {
      if (!isMoreInView) return last;
      finder = last.finder;
    }
    finder ??= PlaceSearch(
      text,
      search.text,
      matchCase: search.matchCase,
      wordSeparators: wordSeparators,
    );
    return (
      text: text,
      versionId: text.versionId,
      search: search,
      wordSeparators: wordSeparators,
      finder: finder,
      places: finder.findNear(
        _editor.viewModel.partlyVisibleRanges,
        _editor.position,
        hasMore: isMoreInView,
      ),
    );
  }

  /// Which of [matches] a selection shares some text with.
  List<bool> _findSelected(List<Range> matches) {
    final result = List.filled(matches.length, false);
    for (final selection in _editor.selections) {
      if (selection.isEmpty) continue;
      // The first one that ends behind the start of the selection.
      var (low, high) = (0, matches.length);
      while (low < high) {
        final middle = (low + high) >> 1;
        if (selection.startPosition.isBefore(matches[middle].endPosition)) {
          high = middle;
        } else {
          low = middle + 1;
        }
      }
      for (
        var i = low;
        i < matches.length &&
            matches[i].startPosition.isBefore(selection.endPosition);
        i++
      ) {
        result[i] = true;
      }
    }
    return result;
  }

  void _replace(List<Range> matches, List<bool> isSelected) =>
      _editor.changeDecorations((accessor) {
        final ids = accessor.deltaDecorations(_shown.nonNulls.toList(), [
          for (final (i, range) in matches.indexed)
            if (!isSelected[i])
              ModelDeltaDecoration(range: range, options: _shownOptions),
        ]);
        var next = 0;
        _shown = [
          for (final isHidden in isSelected) isHidden ? null : ids[next++],
        ];
      });

  /// The same matches, but others of them are selected. That is mostly one more.
  void _change(List<Range> matches, List<bool> isSelected) {
    final hidden = <String>[];
    final others = <int>[];
    for (final (i, id) in _shown.indexed) {
      if (id != null && isSelected[i]) {
        hidden.add(id);
        _shown[i] = null;
      } else if (id == null && !isSelected[i]) {
        others.add(i);
      }
    }
    if (hidden.isEmpty && others.isEmpty) return;
    _editor.changeDecorations((accessor) {
      final ids = accessor.deltaDecorations(hidden, [
        for (final i in others)
          ModelDeltaDecoration(range: matches[i], options: _shownOptions),
      ]);
      for (final (next, i) in others.indexed) {
        _shown[i] = ids[next];
      }
    });
  }
}
