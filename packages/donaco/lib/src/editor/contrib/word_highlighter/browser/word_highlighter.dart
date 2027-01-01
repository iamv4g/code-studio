import 'dart:async';
import 'dart:math';

import '../../../../base/common/async.dart';
import '../../../../base/common/cancellation.dart';
import '../../../../base/common/errors.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../../base/common/uri.dart';
import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../browser/services/editor_services.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/core/word_helper.dart';
import '../../../common/editor_common.dart';
import '../../../common/language_feature_registry.dart';
import '../../../common/languages.dart';
import '../../../common/model.dart';
import '../../../common/text_model_events.dart';
import '../../../common/view_model_event_dispatcher.dart';
import 'highlight_decorations.dart';
import 'near_places.dart';
import 'textual_highlight_provider.dart';

// region What the providers say

/// The places in [model] that belong to the symbol at [position], or null if no provider
/// of the [registry] knows. It is a future only if a provider answers with one.
///
/// The providers are asked in their order until one answers, also with an empty list.
/// With [mergeProviders] all of them are asked at once, and that which only looks for the
/// word counts if it is the only one.
FutureOr<List<DocumentHighlight>?> getOccurrencesAtPosition(
  LanguageFeatureRegistry<IDocumentHighlightProvider> registry,
  ITextModel model,
  Position position,
  CancellationToken token, {
  required bool mergeProviders,
}) => _askForOccurrences(
  registry.ordered(model),
  (provider) => provider.provideDocumentHighlights(model, position, token),
  token,
  mergeProviders: mergeProviders,
);

FutureOr<List<DocumentHighlight>?> _askForOccurrences(
  List<IDocumentHighlightProvider> ordered,
  FutureOr<List<DocumentHighlight>?> Function(
    IDocumentHighlightProvider provider,
  )
  ask,
  CancellationToken token, {
  required bool mergeProviders,
}) {
  if (!mergeProviders) return _firstAnswer(ordered, ask, token);

  final others = [
    for (final provider in ordered)
      if (provider is! TextualHighlightProvider) provider,
  ];
  final answers = [
    for (final provider in others.isEmpty ? ordered : others)
      _answerOf(provider, ask),
  ];
  return answers.any((answer) => answer is Future<Object?>)
      ? Future.wait([for (final answer in answers) Future.value(answer)])
            .then(_merge)
      : _merge([
          for (final answer in answers) answer as List<DocumentHighlight>?,
        ]);
}

/// Of several for the same range the first one counts.
List<DocumentHighlight>? _merge(List<List<DocumentHighlight>?> answers) {
  final highlights = answers.nonNulls;
  if (highlights.isEmpty) return null;
  final ranges = <Range>{};
  return [
    for (final highlight in highlights.expand((answer) => answer))
      if (ranges.add(highlight.range)) highlight,
  ];
}

/// The same for [model] and those of [otherModels] that a provider is for, by the
/// addresses of the texts.
FutureOr<Map<ResourceUri, List<DocumentHighlight>>?>
getOccurrencesAcrossMultipleModels(
  LanguageFeatureRegistry<IMultiDocumentHighlightProvider> registry,
  ITextModel model,
  Position position,
  CancellationToken token,
  List<ITextModel> otherModels,
) => _askForOccurrencesInAll(
  registry.ordered(model),
  (provider, others) =>
      provider.provideMultiDocumentHighlights(model, position, others, token),
  token,
  otherModels,
);

FutureOr<Map<ResourceUri, List<DocumentHighlight>>?> _askForOccurrencesInAll(
  List<IMultiDocumentHighlightProvider> ordered,
  FutureOr<Map<ResourceUri, List<DocumentHighlight>>?> Function(
    IMultiDocumentHighlightProvider provider,
    List<ITextModel> otherModels,
  )
  ask,
  CancellationToken token,
  List<ITextModel> otherModels,
) => _firstAnswer(
  ordered,
  (provider) => ask(provider, [
    for (final other in otherModels)
      if (shouldSynchronizeModel(other) &&
          provider.selector.score(
                other.uri,
                other.languageId,
                isSynchronized: true,
              ) >
              0)
        other,
  ]),
  token,
);

/// Asks one provider after the other, until one answers or nobody waits any more.
FutureOr<T?> _firstAnswer<P, T extends Object>(
  List<P> providers,
  FutureOr<T?> Function(P provider) ask,
  CancellationToken token, [
  int from = 0,
]) {
  for (var i = from; i < providers.length; i++) {
    if (token.isCancellationRequested) return null;
    final answer = _answerOf(providers[i], ask);
    if (answer is Future<T?>) {
      return answer.then(
        (answer) => answer ?? _firstAnswer(providers, ask, token, i + 1),
      );
    }
    if (answer != null) return answer;
  }
  return null;
}

/// One that fails has no answer.
FutureOr<T?> _answerOf<P, T extends Object>(
  P provider,
  FutureOr<T?> Function(P provider) ask,
) {
  T? report(Object error, StackTrace stackTrace) {
    onUnexpectedExternalError(error, stackTrace);
    return null;
  }

  try {
    final answer = ask(provider);
    return answer is Future<T?>
        ? answer.then((answer) => answer, onError: report)
        : answer;
  } catch (error, stackTrace) {
    return report(error, stackTrace);
  }
}

// endregion

/// What is looked for, and then shown, until the cursor goes to something else.
class _Search(
  /// Where the cursor is. That can change while the same is shown.
  WordHighlighter origin,

  /// The texts in which it is looked for, that of [origin] first.
  final List<ITextModel> texts,
  final Range word,
) {
  WordHighlighter origin = origin;

  final List<int> _versionIds = [for (final text in texts) text.versionId];
  final List<int> _lengths = [for (final text in texts) text.getValueLength()];

  final _source = CancellationTokenSource();
  CancellationToken get token => _source.token;

  /// Runs until the marks may be there.
  Timer? delay;

  /// Null until the providers have answered.
  Map<ResourceUri, List<DocumentHighlight>>? _found;
  final _marks = <ResourceUri, List<ModelDeltaDecoration>>{};

  /// Where the word itself is looked for, as nobody knows more. Each editor does that
  /// when it shows the marks, since it can depend on the lines that it shows.
  Set<ITextModel> _textsWithWord = const {};
  late String _wordText;

  /// Whether the text that was looked through last has more places than can be marked.
  bool _isCutOff = false;

  void lookForWord(List<ITextModel> texts) {
    _textsWithWord = {...texts};
    _wordText = this.texts.first.getValueInRange(word);
  }

  bool get isAnswered => _found != null;
  bool get isShown => isAnswered && delay == null;

  void answer(Map<ResourceUri, List<DocumentHighlight>> found) {
    _found = found;
    _source.dispose();
  }

  void cancel() {
    delay?.cancel();
    _source
      ..cancel()
      ..dispose();
  }

  /// Whether the places are right for [text] as it is now.
  bool isFor(ITextModel text) {
    final i = texts.indexOf(text);
    return i >= 0 && _versionIds[i] == text.versionId;
  }

  /// Returns whether [change] left everything in [text] where it was looked for, and
  /// concerns only what came behind it. Then the places stay right.
  bool goesOnWith(ITextModel text, ModelContentChangedEvent change) {
    final i = texts.indexOf(text);
    final next = change.versionId - _versionIds[i];
    // Each editor with the text tells of it, one after the other.
    if (next <= 0) return true;
    // One that was not behind may have come before.
    if (next != 1 || change.changes.any((it) => it.rangeOffset < _lengths[i])) {
      return false;
    }
    _versionIds[i]++;
    return true;
  }

  /// The marks for [editor]. Those of a text that are not all have the search with which
  /// the others can be found.
  _Marks marksIn(CodeEditor editor) {
    final text = editor.text;
    if (!isShown || !isFor(text)) return _kNoMarks;
    final known = _marks[text.uri];
    if (known != null) return (decorations: known, places: null, search: null);
    if (!_textsWithWord.contains(text)) {
      final decorations = _marks[text.uri] = [
        for (final DocumentHighlight(:range, :kind)
            in _found![text.uri] ?? const [])
          ModelDeltaDecoration(
            range: range,
            options: HighlightDecorations.of(kind),
          ),
      ];
      return (decorations: decorations, places: null, search: null);
    }
    final search = PlaceSearch(
      text,
      _wordText,
      matchCase: true,
      wordSeparators: kUsualWordSeparators,
    );
    final places = search.findNear(
      getPartsInView(editor),
      editor.position,
      hasMore: _isCutOff,
    );
    _isCutOff = !places.isComplete;
    final decorations = [
      for (final range in places.ranges)
        ModelDeltaDecoration(
          range: range,
          options: HighlightDecorations.of(.text),
        ),
    ];
    if (places.isComplete) _marks[text.uri] = decorations;
    return (
      decorations: decorations,
      places: places,
      search: places.isComplete ? null : search,
    );
  }
}

typedef _Marks = ({
  List<ModelDeltaDecoration> decorations,
  NearPlaces? places,
  PlaceSearch? search,
});

const _Marks _kNoMarks = (decorations: [], places: null, search: null);

/// The marks that all editors of an application show together: those for the one in which
/// the user is.
class _SharedMarks._(final EditorServices _services) {
  factory of(EditorServices services) =>
      _all[services] ??= _SharedMarks._(services);
  static final _all = Expando<_SharedMarks>();

  _Search? search;

  /// Takes the marks away, and with them what is still looked for.
  void clear() {
    final last = search;
    if (last == null) return;
    search = null;
    last.cancel();
    _show();
  }

  /// Shows what is known, also if the delay is not over.
  void endDelay() {
    final shown = search;
    if (shown?.delay case final delay?) {
      delay.cancel();
      shown!.delay = null;
      if (shown.isShown) _show();
    }
  }

  /// Looks for the symbol at the cursor of [origin], which is at [word]. What is found
  /// [isAtOnce] shown, or after the delay of the options.
  void start(WordHighlighter origin, Range word, {required bool isAtOnce}) {
    search?.cancel();
    final editor = origin._editor;
    final text = editor.text;
    final started = search = _Search(origin, [
      text,
      if (editor.getOption(.occurrencesHighlight) == .multiFile) ...{
        for (final other in _services.editors)
          if (other.hasOpenText && other.text != text) other.text,
      },
    ], word);
    final delay = editor.getOption(.occurrencesHighlightDelay);
    if (delay > 0 && !isAtOnce) {
      started.delay = Timer(Duration(milliseconds: delay), () {
        started.delay = null;
        if (started.isShown) _show();
      });
    }

    void receive(Map<ResourceUri, List<DocumentHighlight>>? answer) {
      if (search != started) return;
      started.answer(answer ?? const {});
      if (started.isShown) _show();
    }

    final answer = _ask(started, editor);
    if (answer is Future<Map<ResourceUri, List<DocumentHighlight>>?>) {
      unawaited(answer.then(receive, onError: onUnexpectedError));
    } else {
      receive(answer);
    }
    // Those of before do not wait for the answer.
    if (search == started && !started.isShown) _show();
  }

  FutureOr<Map<ResourceUri, List<DocumentHighlight>>?> _ask(
    _Search search,
    CodeEditor editor,
  ) {
    final features = _services.languageFeatures;
    final _Search(texts: [text, ...others], :token) = search;
    final position = editor.position;
    if (others.isNotEmpty) {
      return _askForOccurrencesInAll(
        features.multiDocumentHighlight.ordered(text),
        (provider, others) {
          if (provider is! TextualHighlightProvider) {
            return provider.provideMultiDocumentHighlights(
              text,
              position,
              others,
              token,
            );
          }
          search.lookForWord([text, ...others]);
          return const {};
        },
        token,
        others,
      );
    }
    Map<ResourceUri, List<DocumentHighlight>>? inText(
      List<DocumentHighlight>? highlights,
    ) => highlights == null ? null : {text.uri: highlights};

    final answer = _askForOccurrences(
      features.documentHighlight.ordered(text),
      (provider) {
        if (provider is! TextualHighlightProvider) {
          return provider.provideDocumentHighlights(text, position, token);
        }
        search.lookForWord([text]);
        return const [];
      },
      token,
      mergeProviders: editor.getOption(.occurrencesHighlightFromAllProviders),
    );
    return answer is Future<List<DocumentHighlight>?>
        ? answer.then(inText)
        : inText(answer);
  }

  /// Brings all editors to what [search] has, which is nothing while it goes on.
  void _show() {
    final shown = search;
    for (final editor in _services.editors) {
      WordHighlighter.of(editor)?._show();
      // A listener did something, and all editors know of it already.
      if (search != shown) return;
    }
  }
}

/// Marks the other places with the symbol at the cursor, shortly after the cursor has
/// come there.
///
/// Each editor has one, but all of them show the same: the marks for the cursor of the
/// editor that has the focus, also in another editor with the same text, and with the
/// option `multiFile` in those with other texts.
class WordHighlighter(
  final CodeEditor _editor, {

  /// The time since the last move, for a test another one than that of the machine.
  final Stopwatch? _sinceMove,
}) extends Disposable {
  static const contribution = EditorContribution(WordHighlighter.new);

  static WordHighlighter? of(ICommandEditor editor) =>
      editor.getContribution(contribution);

  this {
    registerDisposable(
      _editor.onDidChangeOptions.listen((event) {
        final isOther = event.hasChanged(.occurrencesHighlight);
        if (isOther) _listen();
        if (isOther ||
            event.hasChanged(.occurrencesHighlightFromAllProviders)) {
          _refresh();
        }
      }),
    );
    // Also while the option is off: the marks are those of somebody else then.
    registerDisposable(
      _editor.onDidChangeWidgetFocus.listen((hasFocus) {
        if (!hasFocus) _clearWithoutFocus();
      }),
    );
    _listen();
    _refresh();
  }

  final _SharedMarks _shared = _SharedMarks.of(_editor.services);

  /// What it listens to while the option is on.
  late final _listeners = registerDisposable(DisposableStore());

  /// Runs while the cursor moves, and never at rest.
  late final _soon = registerDisposable(
    PauseScheduler(
      _onPause,
      const Duration(milliseconds: 50),
      sinceLast: _sinceMove,
    ),
  );

  /// What [_soon] does: whether the marks go, whatever is at the cursor.
  late bool _isToStop;

  /// The decorations in the text that the editor shows.
  List<String> _shown = const [];

  /// Looks for the places that [_shown] does not have. Null if it has all of them.
  PlaceSearch? _search;
  late final _watcher = registerDisposable(
    NearPlacesWatcher(_editor, () {
      // In a text that has changed they stay where they are, as all others.
      if (_shared.search?.isFor(_editor.text) ?? false) _show();
    }),
  );
  bool _isMoving = false;

  bool get _isOff => _editor.getOption(.occurrencesHighlight) == .off;

  bool get _isOrigin => _shared.search?.origin == this;

  @override
  void dispose() {
    _shown = const [];
    if (_isOrigin) _shared.clear();
    _clearWithoutFocus();
    super.dispose();
  }

  void _listen() {
    _listeners.clear();
    if (_isOff) return;
    _listeners
      ..add(_editor.onDidChangeCursor.listen(_onCursorChanged))
      ..add(_editor.onDidChangeContent.listen(_onContentChanged))
      ..add(_editor.onDidChangeText.listen((_) => _onTextChanged()))
      ..add(
        _editor.onDidChangeTextFocus.listen((hasFocus) {
          if (hasFocus) _runSoon();
        }),
      );
  }

  /// The marks are for where the user is.
  void _clearWithoutFocus() {
    if (_editor.services.focusedEditor == null) _shared.clear();
  }

  void _refresh() {
    // What is known now counts more than a move that waits.
    _soon.cancel();
    if (_isOff && _isOrigin) _shared.clear();
    final shown = _shared.search;
    _show();
    // A listener had others shown, and nobody tells an editor that is only being made.
    if (_shared.search != shown) return _show();
    _run(again: true);
  }

  void _runSoon() {
    _isToStop = false;
    _soon.schedule();
  }

  void _onPause() {
    if (!_isToStop) {
      _run();
    } else if (_isOrigin || _editor.hasTextFocus) {
      _shared.clear();
    }
  }

  void _onCursorChanged(CursorStateChangedEvent event) {
    if (_isMoving) return;
    final CursorStateChangedEvent(:source, :reason) = event;
    if (reason == .explicit ||
        source == kProgramSource ||
        source == kRestoreStateSource) {
      _editor.hasTextFocus ? _runSoon() : _soon.cancel();
    } else if (_shared.search != null && (_isOrigin || _editor.hasTextFocus)) {
      _isToStop = true;
      _soon.schedule();
    } else {
      // The user types, and there is nothing that could go.
      _soon.cancel();
    }
  }

  void _onContentChanged(ModelContentChangedEvent event) {
    final text = _editor.text;
    final search = _shared.search;
    if (search == null || !search.texts.contains(text)) return;
    if (text.uri.scheme == 'output' && !event.isFlush) {
      // What a program writes comes all the time, at the end of what is there.
      if (search.goesOnWith(text, event) || search.isShown) return;
    }
    _shared.clear();
  }

  void _onTextChanged() {
    // The editor took them out of the old text. Another one can have the same ids.
    _shown = const [];
    if (_isOrigin) _shared.clear();
    _show();
    if (_editor.hasTextFocus) _runSoon();
  }

  /// Shows the marks for the symbol at the cursor, at once and not after a pause. Does
  /// nothing if they are off or the user is not in this editor.
  void trigger() {
    _soon.cancel();
    _run(isAsked: true);
  }

  /// With [again] also if the same is shown already, or when the focus is only in a widget
  /// of the editor. Who has [isAsked] for the marks does not wait for a delay, and may know
  /// that there is an answer now.
  void _run({bool again = false, bool isAsked = false}) {
    if (_isOff || !(_editor.hasTextFocus || again && _isOrigin)) return;
    final word = _editor.hasOpenText ? _wordAtCursor() : null;
    if (word == null) return _shared.clear();
    if (_shared.search case final search?
        when !again &&
            (search.word == word &&
                    search.texts.first == _editor.text &&
                    search.isFor(_editor.text) ||
                _isMarked(_editor.position))) {
      search.origin = this;
      if (!isAsked) return;
      _shared.endDelay();
      if (_shared.search != search ||
          !search.isAnswered ||
          _isMarked(_editor.position)) {
        return;
      }
    }
    _shared.start(this, word, isAtOnce: isAsked);
  }

  /// Null if something else than one word is selected, or a part of it.
  Range? _wordAtCursor() {
    final text = _editor.text;
    final Selection(
      :startLineNumber,
      :startColumn,
      :endLineNumber,
      :endColumn,
      :startPosition,
    ) = _editor.selection;
    if (text.isTooLargeForTokenization || startLineNumber != endLineNumber) {
      return null;
    }
    final word = text.getWordAtPosition(startPosition);
    return word == null ||
            word.startColumn > startColumn ||
            word.endColumn < endColumn
        ? null
        : Range(
            startLineNumber,
            word.startColumn,
            startLineNumber,
            word.endColumn,
          );
  }

  Iterable<Range> get _marks =>
      _shown.map(_editor.text.getDecorationRange).nonNulls;

  bool _isMarked(Position position) =>
      _marks.any((range) => range.containsPosition(position));

  void _show() {
    final (:decorations, :places, :search) = _isOff || !_editor.hasOpenText
        ? _kNoMarks
        : _shared.search?.marksIn(_editor) ?? _kNoMarks;
    _search = search;
    _watcher.watch(places);
    if (_shown.isEmpty && decorations.isEmpty) return;
    _editor.changeDecorations((accessor) {
      _shown = accessor.deltaDecorations(_shown, decorations);
    });
  }

  // region Going from mark to mark

  /// Also if all marks are in folded lines or far away.
  bool get hasMarks => _shown.isNotEmpty || _search != null;

  /// Brings the cursor to the next mark, or to the one before, and from the last one to
  /// the first. If not all places are marked, it is the next place.
  void goToMark({required bool isNext}) {
    if (!hasMarks) return;
    final CodeEditor(:text, :services, :position) = _editor;
    final Range target;
    var number = '';
    if (_search case final search?) {
      final next = isNext
          ? search.findNext(position)
          : search.findPrevious(position);
      if (next == null) return;
      target = next;
    } else {
      final marks = _marks.toList()..sort(Range.compareRangesUsingStarts);
      if (marks.isEmpty) return;
      final index = _findMark(marks, position, isNext: isNext);
      target = marks[index];
      number = '${index + 1} of ${marks.length} ';
    }
    final start = target.startPosition;
    final message = switch (text.getWordAtPosition(start)) {
      final word? =>
        '${text.getLineContent(start.lineNumber)}, '
            "${number}for '${word.word}'",
      null => null,
    };
    _isMoving = true;
    try {
      _editor.position = start;
    } finally {
      _isMoving = false;
    }
    if (!_editor.hasOpenText || _editor.text != text) return;
    _editor.reveal(target, place: .centerIfOutsideViewport);
    if (message != null) services.announce(message);
  }

  /// Where the one to go to is in [marks], which are in the order of their starts.
  static int _findMark(
    List<Range> marks,
    Position position, {
    required bool isNext,
  }) {
    if (isNext) {
      // The first one if there is none behind
      return max(
        0,
        marks.indexWhere((mark) => position.isBefore(mark.startPosition)),
      );
    }
    // From inside of a mark not to its own start.
    final own = marks.lastIndexWhere((mark) => mark.containsPosition(position));
    final from = own < 0 ? position : marks[own].startPosition;
    final i = marks.lastIndexWhere((mark) => mark.startPosition.isBefore(from));
    return i < 0 ? marks.length - 1 : i;
  }

  // endregion
}

/// A command for the marks of the symbol at the cursor.
class const _MarksCommand(
  super.id,
  final void Function(WordHighlighter highlighter) _run, {
  final bool _needsMarks = false,
}) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) => switch (WordHighlighter.of(editor)) {
    final highlighter? => !_needsMarks || highlighter.hasMarks,
    null => false,
  };

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    if (WordHighlighter.of(editor) case final highlighter?) _run(highlighter);
  }
}

/// The commands for the marks of the symbol at the cursor.
abstract final class WordHighlightCommands {
  static const EditorCommand<void> next = _MarksCommand(
    'editor.action.wordHighlight.next',
    _goToNext,
    needsMarks: true,
  );
  static const EditorCommand<void> previous = _MarksCommand(
    'editor.action.wordHighlight.prev',
    _goToPrevious,
    needsMarks: true,
  );
  static const EditorCommand<void> trigger = _MarksCommand(
    'editor.action.wordHighlight.trigger',
    _trigger,
  );

  static void _goToNext(WordHighlighter it) => it.goToMark(isNext: true);
  static void _goToPrevious(WordHighlighter it) => it.goToMark(isNext: false);
  static void _trigger(WordHighlighter it) => it.trigger();

  static const all = <EditorCommand<Object?>>[next, previous, trigger];

  static const keyBindings = [
    KeyBinding(next, [.new(.f7)], weight: KeyBindingWeight.editorContrib),
    KeyBinding(previous, [
      .new(.f7, shift: true),
    ], weight: KeyBindingWeight.editorContrib),
  ];
}
