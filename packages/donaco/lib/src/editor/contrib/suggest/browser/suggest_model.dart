import 'dart:async';
import 'dart:math' as math;

import '../../../../base/common/cancellation.dart';
import '../../../../base/common/errors.dart';
import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../../base/common/strings.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/core/position.dart';
import '../../../common/core/selection.dart';
import '../../../common/core/word_helper.dart';
import '../../../common/editor_common.dart';
import '../../../common/languages.dart';
import '../../../common/model.dart';
import '../../../common/view_model_event_dispatcher.dart';
import '../../snippet/browser/snippet_controller.dart';
import 'completion_model.dart';
import 'suggest.dart';
import 'suggest_item.dart';
import 'word_distance.dart';
import 'words_in_line.dart';

/// Why and how suggestions are asked for.
class const SuggestTrigger({
  /// Whether nobody has asked, and the list goes away by itself if it is empty.
  required final bool isAuto,

  /// Whether nothing is shown until there is something to show.
  final bool isShy = false,

  /// Whether the list was there already, and is only filtered again.
  final bool isRefilter = false,

  /// Whether the list goes on that was there before.
  final bool isRetrigger = false,
  final CompletionTriggerKind kind = .invoke,

  /// What was typed, for [CompletionTriggerKind.triggerCharacter].
  final String? character,

  /// What was in the clipboard, if somebody knows it already.
  final String? clipboardText,

  /// Only these providers are asked, unless it is empty.
  final Set<ICompletionItemProvider> only = const {},

  /// What these have said before counts still.
  final Map<ICompletionItemProvider, List<SuggestItem>> reused = const {},

  /// In place of those of the options.
  final Set<CompletionItemKind>? hiddenKinds,
}) {
  SuggestTrigger _asRefilter() => SuggestTrigger(
    isAuto: isAuto,
    isShy: isShy,
    isRefilter: true,
    isRetrigger: isRetrigger,
    kind: kind,
    character: character,
    clipboardText: clipboardText,
    only: only,
    reused: reused,
    hiddenKinds: hiddenKinds,
  );
}

/// There is a list now, or another one.
typedef SuggestedEvent = ({
  CompletionModel list,
  SuggestTrigger trigger,

  /// Whether nothing fits what was typed last, and this is the list from before.
  bool isFrozen,
});

/// Decides when the providers of a text are asked for suggestions, and keeps their list
/// while the user types.
///
/// An answer counts for the request that it belongs to, and is dropped when that is over.
class SuggestModel(final CodeEditor _editor) extends Disposable {
  Selection _selection = _editor.selection;
  _Session? _session;

  /// Asks a moment after the last letter.
  Timer? _quickSuggestions;

  /// Whether a letter is composed, until all that its end does to the text is done, such as
  /// a second quotation mark.
  late bool _isComposing = _editor.isComposing;

  /// Goes on with a long list that is not filtered to the end.
  ({Timer timer, void Function() finish})? _filtering;

  /// Who wants to be asked when a character is typed, apart from the snippets.
  final _providersByCharacter = <String, Set<ICompletionItemProvider>>{};

  /// The line and its beginning before what was typed last, if nothing fitted that
  /// anymore and the list closed. Backspace brings it back, if the option
  /// `suggest.reopenOnDelete` is on.
  ({int lineNumber, String prefix})? _closedWithoutMatch;

  /// Whom the user has asked with the last trigger that began a list, empty for all.
  Set<ICompletionItemProvider> _askedProviders = const {};
  bool _hasShownItems = false;

  /// What has to be disposed of, until [clear].
  final _received = <Suggestions>[];

  late final _onDidCancel = registerDisposable(Emitter<({bool isRetrigger})>());
  Event<({bool isRetrigger})> get onDidCancel => _onDidCancel.event;

  late final _onDidTrigger = registerDisposable(Emitter<SuggestTrigger>());
  Event<SuggestTrigger> get onDidTrigger => _onDidTrigger.event;

  late final _onDidSuggest = registerDisposable(Emitter<SuggestedEvent>());
  Event<SuggestedEvent> get onDidSuggest => _onDidSuggest.event;

  this {
    final completion = _editor.services.languageFeatures.completion;
    registerDisposable(
      _editor.onDidChangeText.listen((_) => _onDidChangeLanguage()),
    );
    registerDisposable(
      _editor.onDidChangeLanguage.listen((_) => _onDidChangeLanguage()),
    );
    registerDisposable(
      _editor.onDidChangeOptions.listen((event) {
        if (event.hasChanged(.readOnly) ||
            event.hasChanged(.suggestOnTriggerCharacters)) {
          _updateTriggerCharacters();
        }
      }),
    );
    registerDisposable(
      completion.onDidChange.listen((_) {
        _updateTriggerCharacters();
        final trigger = _session?.trigger;
        if (trigger == null) return;
        if (_hasProvider) {
          this.trigger(
            SuggestTrigger(isAuto: trigger.isAuto, isRetrigger: true),
          );
        } else {
          cancel();
        }
      }),
    );
    // While a letter is composed, such as ü from ¨ and u, what is in the text is not what
    // the user means.
    registerDisposable(
      _editor.onDidChangeComposition.listen((isComposing) {
        _isComposing = isComposing;
        if (isComposing) return;
        if (_session == null) {
          _suggestSoon();
        } else {
          _refilter();
        }
        _suggestAfterCharacter(null);
      }),
    );
    registerDisposable(
      _editor.onDidChangeCursor.listen((event) {
        if (!_isComposing) _onDidChangeCursor(event);
      }),
    );
    registerDisposable(
      _editor.onDidChangeContent.listen((_) {
        if (!_isComposing && _session != null) {
          _refilter(isTextChanged: true);
        }
      }),
    );
    registerDisposable(_editor.onDidType.listen(_suggestAfterCharacter));
    _updateTriggerCharacters();
  }

  @override
  void dispose() {
    super.dispose();
    _end();
    clear();
  }

  bool get _hasProvider =>
      _editor.hasOpenText &&
      _editor.services.languageFeatures.completion.has(_editor.text);

  void _onDidChangeLanguage() {
    _updateTriggerCharacters();
    cancel();
    _selection = _editor.selection;
    _isComposing = _editor.isComposing;
  }

  void _updateTriggerCharacters() {
    _providersByCharacter.clear();
    if (!_editor.hasOpenText ||
        _editor.getOption(.readOnly) ||
        !_editor.getOption(.suggestOnTriggerCharacters)) {
      return;
    }
    final completion = _editor.services.languageFeatures.completion;
    for (final provider in completion.all(_editor.text)) {
      for (final character in provider.triggerCharacters) {
        (_providersByCharacter[character] ??= {}).add(provider);
      }
    }
  }

  /// What the user has now, null if there is no list and none is asked for.
  SuggestTrigger? get activeTrigger => _session?.trigger;

  /// Ends the list, and the questions to the providers.
  void cancel({bool isRetrigger = false}) {
    if (_end()) _onDidCancel.fire((isRetrigger: isRetrigger));
  }

  bool _end() {
    _quickSuggestions?.cancel();
    _quickSuggestions = null;
    _filtering?.timer.cancel();
    _filtering = null;
    _closedWithoutMatch = null;
    final session = _session;
    _session = null;
    session?.source.cancel();
    return session != null;
  }

  /// Disposes of the lists of the providers. Who shows them calls it when that is over.
  void clear() {
    for (final suggestions in release()) {
      suggestions.dispose();
    }
  }

  /// Hands over the lists of the providers, which the caller then disposes of.
  List<Suggestions> release() {
    final received = [..._received];
    _received.clear();
    return received;
  }

  /// Whether the providers have answered, and not only what they said before is there.
  bool get isUpToDate => _session?.list != null;

  /// Filters to the end what was typed last. A long list takes some slices, and who takes
  /// an item of it does not want the one from before.
  void finishFilter() => _filtering?.finish();

  // region When the list comes

  void _onDidChangeCursor(CursorStateChangedEvent event) {
    if (!_editor.hasOpenText) return;
    final before = _selection;
    final selection = _selection = _editor.selection;
    final CursorStateChangedEvent(:reason, :source, :selections) = event;
    if (!selections.first.isEmpty ||
        reason != .notSet && reason != .explicit ||
        source != kKeyboardSource && source != 'deleteLeft') {
      cancel();
      return;
    }

    if (_session != null) {
      // The cursor moved with a key: what is in front of it is another word.
      if (reason == .explicit) _refilter();
    } else if (reason == .explicit) {
      _closedWithoutMatch = null;
    } else if (before.containsRange(selection) ||
        before.endPosition.isBeforeOrEqual(selection.position)) {
      // It moved to the right, because somebody types.
      _suggestSoon();
    } else if (source == 'deleteLeft') {
      _reopenAfterDelete();
    }
  }

  void _suggestSoon() {
    if (_editor.getOption(.quickSuggestions).isAllOff) return;
    if (_editor.getOption(.suggest).snippetsPreventQuickSuggestions &&
        (_editor
                .getContribution(SnippetController.contribution)
                ?.isInSnippet
                .get() ??
            false)) {
      return;
    }
    cancel();
    if (!_hasProvider) return;
    _quickSuggestions = Timer(
      Duration(milliseconds: _editor.getOption(.quickSuggestionsDelay)),
      () {
        _quickSuggestions = null;
        if (_session == null && _canSuggestNow()) {
          trigger(const SuggestTrigger(isAuto: true));
        }
      },
    );
  }

  bool _canSuggestNow() {
    if (!canSuggestByItself(_editor) || !_editor.hasWidgetFocus) return false;
    final options = _editor.getOption(.quickSuggestions);
    if (options.isAllOff) return false;
    if (!options.isAllOn) {
      // It depends on what the letter is.
      final Position(:lineNumber, :column) = _editor.position;
      final tokenization = _editor.text.tokenization
        ..tokenizeIfCheap(lineNumber);
      final tokens = tokenization.getLineTokens(lineNumber);
      final type = tokens.getStandardTokenType(
        tokens.findTokenIndexAtOffset(math.max(column - 2, 0)),
      );
      final value = switch (type) {
        .comment => options.comments,
        .string => options.strings,
        _ => options.other,
      };
      if (value == .off || value == .inline) return false;
    }
    return _hasProvider;
  }

  /// Without [typed] what is in front of the cursor counts.
  void _suggestAfterCharacter(String? typed) {
    if (_providersByCharacter.isEmpty || !_editor.hasOpenText) return;
    // A letter brings the list anyway.
    if (canSuggestByItself(_editor)) return;
    final text =
        typed ?? _SuggestLine(_editor.text, _editor.position).leadingContent;
    _triggerOnLastCharacter(text);
  }

  /// Asks those who want to be asked after the last character of [text]. It says whether
  /// there is one.
  bool _triggerOnLastCharacter(String text) {
    if (text.isEmpty) return false;
    var character = text[text.length - 1];
    if (isLowSurrogate(character.codeUnitAt(0))) {
      if (text.length < 2 ||
          !isHighSurrogate(text.codeUnitAt(text.length - 2))) {
        return false;
      }
      character = text.substring(text.length - 2);
    }
    final providers = _providersByCharacter[character];
    if (providers == null) return false;

    final asked = {
      ?_editor.services.languageFeatures.snippetCompletion,
      ...providers,
    };
    final list = _session?.list;
    if (list != null && _askedProviders.isNotEmpty) {
      _askedProviders = {..._askedProviders, ...asked};
    }
    trigger(
      SuggestTrigger(
        isAuto: true,
        kind: .triggerCharacter,
        character: character,
        isRetrigger: list != null,
        clipboardText: list?.clipboardText,
        only: asked,
        reused: {
          if (list != null)
            for (final MapEntry(key: provider, value: items)
                in list.itemsByProvider.entries)
              if (!asked.contains(provider)) provider: items,
        },
      ),
    );
    return true;
  }

  void _reopenAfterDelete() {
    final closed = _closedWithoutMatch;
    _closedWithoutMatch = null;
    if (closed == null || !_editor.getOption(.suggest).reopenOnDelete) return;

    final line = _SuggestLine(_editor.text, _editor.position);
    final content = line.leadingContent;
    if (line.lineNumber != closed.lineNumber ||
        content.length <= closed.prefix.length ||
        !content.startsWith(closed.prefix) ||
        content.contains(_whiteSpace, closed.prefix.length)) {
      // All of it was deleted, or more was typed.
      return;
    }
    if (line.leadingWord.word.isEmpty) {
      _reopenOnCharacter(line);
    } else {
      trigger(
        SuggestTrigger(isAuto: true, isRetrigger: true, only: _askedProviders),
      );
    }
  }

  bool _reopenOnCharacter(_SuggestLine line) =>
      _editor.getOption(.suggest).reopenOnDelete &&
      _triggerOnLastCharacter(line.leadingContent);

  static final _whiteSpace = RegExp(r'\s');

  // endregion

  /// Asks the providers for suggestions at the cursor, in place of what is there.
  void trigger(SuggestTrigger trigger) {
    if (!_editor.hasOpenText) return;
    final line = _SuggestLine(_editor.text, _editor.position);
    cancel(isRetrigger: trigger.isRetrigger);
    // A listener can have asked too.
    _end();
    if (!trigger.isRetrigger) {
      _askedProviders = trigger.only;
      _hasShownItems = false;
    }
    final session = _session = _Session(trigger, line);
    _onDidTrigger.fire(trigger);
    if (_isActive(session)) unawaited(_ask(session));
  }

  bool _isActive(_Session session) =>
      identical(session, _session) && _editor.hasOpenText;

  Future<void> _ask(_Session session) async {
    final trigger = session.trigger;
    final token = session.source.token;
    final options = _editor.getOption(.suggest);
    try {
      final distance = WordDistance.around(_editor, token: token);
      final suggestions = await provideSuggestions(
        _editor.services.languageFeatures,
        _editor.text,
        _editor.position,
        context: CompletionContext(
          triggerKind: trigger.kind,
          triggerCharacter: trigger.character,
        ),
        token: token,
        snippets: _editor.getOption(.snippetSuggestions),
        hiddenKinds: trigger.hiddenKinds ?? options.hiddenKinds,
        showDeprecated: options.showDeprecated,
        only: trigger.only,
        reused: trigger.reused,
      );
      if (suggestions == null) return;
      var clipboardText = trigger.clipboardText;
      if (suggestions.needsClipboard && (clipboardText ?? '').isEmpty) {
        clipboardText = await _readClipboard(token);
      }
      final wordDistance = await distance;
      if (!_isActive(session)) {
        suggestions.dispose();
        return;
      }

      _received.add(suggestions);
      final line = _SuggestLine(_editor.text, _editor.position);
      // What fits now stays if nothing fits the next letter, also if that comes while this
      // is still filtered.
      session.shownLine = session.typedUpTo(line);
      final EditorSuggestOptions(:filterGraceful, :matchOnWordStartOnly) =
          _editor.getOption(.suggest);
      session.list = CompletionModel(
        suggestions.items,
        column: session.line.column,
        line: session.typedUpTo(line),
        wordDistance: wordDistance,
        filterGraceful: filterGraceful,
        matchOnWordStartOnly: matchOnWordStartOnly,
        snippetSuggestions: _editor.getOption(.snippetSuggestions),
        clipboardText: clipboardText,
      );
      _onDidChangeLine(session, line, trigger);
    } catch (error, stackTrace) {
      onUnexpectedError(error, stackTrace);
    }
  }

  /// A clipboard that does not answer holds nothing up for long.
  Future<String?> _readClipboard(CancellationToken token) async {
    final givenUp = Completer<String?>();
    void giveUp() {
      if (!givenUp.isCompleted) givenUp.complete(null);
    }

    final timer = Timer(const Duration(milliseconds: 500), giveUp);
    final listener = token.onCancellationRequested.listen((_) => giveUp());
    Future<String?> read() async {
      try {
        return (await _editor.services.clipboard.read()).text;
      } catch (error, stackTrace) {
        onUnexpectedExternalError(error, stackTrace);
        return null;
      }
    }

    try {
      return await Future.any([read(), givenUp.future]);
    } finally {
      timer.cancel();
      listener.dispose();
    }
  }

  // region While the user types

  void _refilter({bool isTextChanged = false}) {
    final session = _session;
    if (session == null || !_editor.hasOpenText) return;
    _onDidChangeLine(
      session,
      _SuggestLine(_editor.text, _editor.position),
      session.trigger._asRefilter(),
      isTextChanged: isTextChanged,
    );
  }

  void _onDidChangeLine(
    _Session session,
    _SuggestLine line,
    SuggestTrigger trigger, {
    bool isTextChanged = false,
  }) {
    final unfinished = _filtering;
    unfinished?.timer.cancel();
    _filtering = null;
    final asked = session.line;
    // Another line, as after Enter, or one that begins in another way, as when the word
    // in front is moved to the left.
    if (line.lineNumber != asked.lineNumber ||
        getLeadingWhitespace(line.leadingContent) !=
            getLeadingWhitespace(asked.leadingContent)) {
      cancel();
      return;
    }

    final isAuto = session.trigger.isAuto;
    final hasWord = line.leadingWord.word.isNotEmpty;
    if (line.column < asked.column) {
      if (hasWord) {
        this.trigger(SuggestTrigger(isAuto: isAuto, isRetrigger: true));
      } else if (!isTextChanged || !_reopenOnCharacter(line)) {
        cancel();
      }
      return;
    }

    final list = session.list;
    if (list == null) return;
    if (hasWord &&
        line.leadingWord.startColumn > asked.leadingWord.startColumn) {
      // Another word begins. What is there may still fit, and others are asked.
      final canSuggest = canSuggestByItself(_editor);
      if (!_isActive(session)) return;
      if (!canSuggest) {
        // Nobody is asked about a number. The list may have ended before it.
        unfinished?.finish();
      } else {
        this.trigger(
          SuggestTrigger(
            isAuto: isAuto,
            isRetrigger: true,
            clipboardText: list.clipboardText,
            reused: list.itemsByProvider,
          ),
        );
      }
      return;
    }

    if (line.column > asked.column && hasWord) {
      final incomplete = list.incompleteProviders;
      if (incomplete.isNotEmpty) {
        this.trigger(
          SuggestTrigger(
            isAuto: isAuto,
            kind: .triggerForIncompleteCompletions,
            isRetrigger: true,
            clipboardText: list.clipboardText,
            only: incomplete,
            reused: {
              for (final MapEntry(key: provider, value: items)
                  in list.itemsByProvider.entries)
                if (!incomplete.contains(provider)) provider: items,
            },
          ),
        );
        return;
      }
    }

    list.line = session.typedUpTo(line);
    void show() {
      _filtering = null;
      _onDidFilter(session, list, line, trigger);
    }

    void goOn() {
      if (list.prepare(_slice)) {
        show();
      } else {
        _filtering = (
          timer: Timer(Duration.zero, goOn),
          finish: () {
            _filtering?.timer.cancel();
            show();
          },
        );
      }
    }

    goOn();
  }

  /// So long a letter is held up at most.
  static const _slice = Duration(milliseconds: 4);

  void _onDidFilter(
    _Session session,
    CompletionModel list,
    _SuggestLine line,
    SuggestTrigger trigger,
  ) {
    var isFrozen = false;
    if (list.items.isEmpty) {
      final canSuggest = canSuggestByItself(_editor);
      // That can read the line, and who listens to it can end the list.
      if (!_isActive(session)) return;

      if (canSuggest &&
          session.line.leadingWord.endColumn < line.leadingWord.startColumn) {
        this.trigger(
          SuggestTrigger(isAuto: session.trigger.isAuto, isRetrigger: true),
        );
        return;
      }
      if (session.trigger.isAuto) {
        cancel();
        if (_hasShownItems && _editor.getOption(.suggest).reopenOnDelete) {
          _closedWithoutMatch = (
            lineNumber: line.lineNumber,
            prefix: line.contentBeforeLastText,
          );
        }
        return;
      }
      // The user asked for it, so what fitted before stays.
      list.line = session.shownLine ?? list.line;
      isFrozen = list.items.isNotEmpty;
      if (isFrozen && line.leadingWord.word.isEmpty) {
        cancel();
        return;
      }
    }
    session.shownLine = list.line;
    _hasShownItems |= list.items.isNotEmpty;
    _onDidSuggest.fire((list: list, trigger: trigger, isFrozen: isFrozen));
  }

  // endregion
}

/// A list, or the question for it, from [trigger] on.
class _Session(
  final SuggestTrigger trigger,

  /// Where the providers were asked.
  final _SuggestLine line,
) {
  final source = CancellationTokenSource();

  /// Null until all have answered.
  CompletionModel? list;

  /// What was typed when [list] was shown last, or when it came.
  TypedLine? shownLine;

  TypedLine typedUpTo(_SuggestLine now) => (
    leadingContent: now.leadingContent,
    characterCountDelta: now.column - line.column,
  );
}

/// The line with the cursor, up to there.
class _SuggestLine(ITextModel text, Position position) {
  final int lineNumber = position.lineNumber;
  final int column = position.column;
  final String leadingContent = text
      .getLineContent(position.lineNumber)
      .substring(0, position.column - 1);
  final WordAtPosition leadingWord = text.getWordUntilPosition(position);

  /// The content without its last characters up to a white space, and without the white
  /// space behind them.
  String get contentBeforeLastText {
    var end = leadingContent.length;
    bool isSpace() =>
        SuggestModel._whiteSpace.hasMatch(leadingContent[end - 1]);
    while (end > 0 && isSpace()) {
      end--;
    }
    while (end > 0 && !isSpace()) {
      end--;
    }
    return leadingContent.substring(0, end);
  }
}

/// Whether the cursor of [editor] is where a list may come without being asked for: behind
/// a word that is no number, or behind the first letter of one.
bool canSuggestByItself(CodeEditor editor) {
  if (!editor.hasOpenText) return false;
  final text = editor.text;
  final position = editor.position;
  text.tokenization.tokenizeIfCheap(position.lineNumber);
  final word = text.getWordAtPosition(position);
  return word != null &&
      (word.endColumn == position.column ||
          word.startColumn + 1 == position.column) &&
      !isNumber(word.word);
}

extension on EditorQuickSuggestionsOptions {
  bool get isAllOff => other == .off && comments == .off && strings == .off;
  bool get isAllOn => other == .on && comments == .on && strings == .on;
}
