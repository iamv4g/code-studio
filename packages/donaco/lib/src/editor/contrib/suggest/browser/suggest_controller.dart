import 'dart:async';
import 'dart:math' as math;

import '../../../../base/common/cancellation.dart';
import '../../../../base/common/errors.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../../nls.dart';
import '../../../browser/editor_extensions.dart';
import '../../../browser/stable_editor_scroll.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/core/edit_operation.dart';
import '../../../common/core/edits/text_edit.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/editor_common.dart';
import '../../../common/languages.dart';
import '../../../common/model.dart';
import '../../../common/model/mirror_text_model.dart' show ModelContentChange;
import '../../snippet/browser/snippet_controller.dart';
import '../../snippet/browser/snippet_parser.dart';
import '../../snippet/browser/snippet_session.dart';
import 'completion_model.dart';
import 'snippet_choices.dart';
import 'suggest_alternatives.dart';
import 'suggest_item.dart';
import 'suggest_list.dart';
import 'suggest_memory.dart';
import 'suggest_model.dart';
import 'suggest_overtyping_capturer.dart';

const _kNls = Nls('vs/editor/contrib/suggest/browser/suggestController');

/// Suggestions in one editor: when they come, where the user is in them, and what taking
/// one does to the text.
///
/// [list] is what a view shows.
class SuggestController(final CodeEditor _editor) extends Disposable {
  ///
  /// In the list of contributions it comes after that of [SnippetController].
  static const contribution = EditorContribution(SuggestController.new);

  static SuggestController? of(ICommandEditor editor) =>
      editor.getContribution(contribution);

  /// [of], with the list for all that was typed before a key. While a long list is still
  /// filtered the one before is shown, and the key must not go by that.
  static SuggestController? forKey(ICommandEditor editor) =>
      of(editor)?..model.finishFilter();

  /// The command that asks for suggestions. An item can have it too.
  static const triggerCommandId = 'editor.action.triggerSuggest';

  SuggestMemory get _memory => _editor.services.suggestMemory;

  late final SuggestModel model = registerDisposable(SuggestModel(_editor));
  late final SuggestList list = registerDisposable(
    SuggestList(_editor, _memory),
  );
  late final _overtyped = registerDisposable(
    OvertypingCapturer(_editor, model),
  );
  late final _alternatives = registerDisposable(SuggestAlternatives(_editor));
  _LineSuffix? _suffix;

  /// Whether the user replaces a word with an item. It stays as it was when the list came.
  SuggestInsertMode _insertMode = .insert;

  /// The command to run if the best item cannot be taken, see [acceptBest].
  ({Position position, String fallback})? _best;

  /// What still waits for a provider after an item was taken.
  final Set<CancellationTokenSource> _late = {};

  /// Lists from which an item was taken that still needs them.
  final Set<DisposableStore> _inUse = {};

  this {
    registerDisposable(
      model.onDidTrigger.listen((trigger) {
        _runFallback();
        _insertMode = _editor.getOption(.suggest).insertMode;
        list.showTriggered(
          isAuto: trigger.isAuto,
          delay: Duration(milliseconds: trigger.isShy ? 250 : 50),
        );
        _suffix?.dispose();
        _suffix = _LineSuffix(_editor);
      }),
    );
    registerDisposable(
      model.onDidCancel.listen((event) {
        if (!event.isRetrigger) {
          list.hide();
          _suffix?.dispose();
          _suffix = null;
          model.clear();
        }
        _runFallback();
      }),
    );
    registerDisposable(model.onDidSuggest.listen(_onDidSuggest));
    registerDisposable(
      list.onDidSelect.listen((selected) => _accept(selected)),
    );
    registerDisposable(_editor.onWillType.listen(_onWillType));
    registerDisposable(
      _editor.onDidChangeWidgetFocus.listen((hasFocus) {
        if (hasFocus) return;
        model.cancel();
        _disposeOfLists();
      }),
    );
    // Before the first letter.
    _overtyped;
    if (_editor.getContribution(SnippetController.contribution)
        case final snippets?) {
      registerDisposable(SnippetChoices(_editor, snippets, this));
    }
  }

  @override
  void dispose() {
    _best = null;
    super.dispose();
    _suffix?.dispose();
    for (final source in _late.toList()) {
      source.cancel();
    }
    _disposeOfLists();
  }

  // region What the keys need to know

  bool get isVisible => list.isVisible;

  /// Whether Enter takes the item with the focus, and does not begin a line.
  bool get acceptsOnEnter =>
      switch (_editor.getOption(.acceptSuggestionOnEnter)) {
        .on => true,
        .off => false,
        .smart => switch (list.focused?.item) {
          final item? =>
            !(model.activeTrigger?.isAuto ?? false) || _changesText(item),
          null => true,
        },
      };

  bool _changesText(SuggestItem item) {
    final CompletionItem(:insertText, :insertAsSnippet, :additionalTextEdits) =
        item.completion;
    if (insertAsSnippet || additionalTextEdits != null) return true;
    final Position(:lineNumber, :column) = _editor.position;
    return column - item.startColumn != insertText.length ||
        _editor.text.getValueInRange(
              Range(lineNumber, item.startColumn, lineNumber, column),
            ) !=
            insertText;
  }

  /// Whether the cursor is at the end of a word, where the option `tabCompletion` lets
  /// Tab complete it.
  bool get isAtEndOfWord {
    if (!_editor.hasOpenText) return false;
    final selection = _editor.selection;
    final start = selection.startPosition;
    return selection.startLineNumber == selection.endLineNumber &&
        _editor.text.getWordAtPosition(start)?.endColumn == start.column;
  }

  /// In a snippet Tab goes to the next placeholder.
  bool get completesWithTab =>
      _editor.getOption(.tabCompletion) == .on &&
      !(_editor
              .getContribution(SnippetController.contribution)
              ?.isInSnippet
              .get() ??
          false);

  bool get hasAlternatives => _alternatives.isNotEmpty;

  /// What the user can do with the item that has the focus, for a bar below the list.
  List<SuggestAction> get actions {
    final item = list.focused?.item;
    if (item == null) {
      return [
        if (list.items.isNotEmpty)
          (
            label: _kNls.localize('focus.suggestion', 'Select'),
            commandId: 'selectNextSuggestion',
            isAtEnd: false,
          ),
      ];
    }
    final insert = _kNls.localize('accept.insert', 'Insert');
    final replace = _kNls.localize('accept.replace', 'Replace');
    final hasBoth = item.insertEndColumn != item.replaceEndColumn;
    final replaces = hasBoth && _insertMode == .replace;
    final completion = item.completion;
    return [
      (
        label: replaces ? replace : insert,
        commandId: 'acceptSelectedSuggestion',
        isAtEnd: false,
      ),
      if (hasBoth)
        (
          label: replaces ? insert : replace,
          commandId: 'acceptAlternativeSelectedSuggestion',
          isAtEnd: false,
        ),
      if (item.provider.resolveCompletionItem != null ||
          completion.documentation != null ||
          completion.detail != null && completion.detail != completion.label)
        (
          label: list.areDetailsVisible
              ? _kNls.localize('detail.more', 'Show Less')
              : _kNls.localize('detail.less', 'Show More'),
          commandId: 'toggleSuggestionDetails',
          isAtEnd: true,
        ),
    ];
  }

  // endregion

  // region When the list comes

  /// Asks for suggestions at the cursor: from all providers, or [only] from some. With
  /// [showsAllKinds] also for those that the options hide.
  void trigger({
    Set<ICompletionItemProvider> only = const {},
    bool isAuto = false,
    bool showsAllKinds = false,
  }) {
    if (!_editor.hasOpenText) return;
    model.trigger(
      SuggestTrigger(
        isAuto: isAuto,
        only: only,
        hiddenKinds: showsAllKinds ? const {} : null,
      ),
    );
    _showCursor();
  }

  void _showCursor() {
    if (!_editor.hasOpenText) return;
    _editor
      ..reveal(.fromPositions(_editor.position))
      ..focus();
  }

  void cancel() {
    final hadDetails = list.state == .details;
    model.cancel();
    list.hide();
    _disposeOfLists();
    if (hadDetails) _editor.focus();
  }

  /// A provider that never answers must not keep them for ever.
  void _disposeOfLists() {
    for (final lists in _inUse.toList()) {
      lists.dispose();
    }
    _inUse.clear();
  }

  void _onDidSuggest(SuggestedEvent event) {
    final (list: completions, :trigger, :isFrozen) = event;
    if (trigger.isShy) return _acceptBest(completions);

    final items = completions.items;
    final index = items.isEmpty ? 0 : _bestOf(items);
    final mode = _editor.getOption(.suggest).selectionMode;
    final isAfterCharacter = trigger.kind == .triggerCharacter;
    list.show(
      completions,
      index: index,
      isFrozen: isFrozen,
      isAuto: trigger.isAuto,
      hasFocus:
          !trigger.isAuto ||
          switch (mode) {
            .always => true,
            .never => false,
            .whenTriggerCharacter => isAfterCharacter,
            .whenQuickSuggestion => !isAfterCharacter || trigger.isRefilter,
          },
    );
  }

  /// The place of the one that the user took before, or that fits best.
  int _bestOf(List<SuggestItem> items) => _memory.select(
    _editor.text,
    _editor.position,
    items,
    mode: _editor.getOption(.suggestSelection),
    isShared: _editor.getOption(.suggest).shareSuggestSelections,
  );

  // endregion

  // region Taking an item

  /// A character that an item takes as the end of it, such as `(` after a function.
  void _onWillType(String typed) {
    if (!list.isVisible ||
        !_editor.getOption(.acceptSuggestionOnCommitCharacter)) {
      return;
    }
    final character = typed.codeUnitAt(typed.length - 1);
    bool isCommit() {
      final focused = list.focused;
      return focused != null &&
          list.state != .frozen &&
          model.isUpToDate &&
          focused.item.completion.commitCharacters.any(
            (it) => it.isNotEmpty && it.codeUnitAt(0) == character,
          );
    }

    // A letter goes on with the word, and does not wait for a long list.
    if (isCommit() || !_isLetter(character)) model.finishFilter();
    if (isCommit()) _accept(list.focused!, undoStopAfter: false);
  }

  static bool _isLetter(int unit) =>
      unit >= 0x61 && unit <= 0x7a ||
      unit >= 0x41 && unit <= 0x5a ||
      unit >= 0x30 && unit <= 0x39 ||
      unit == 0x5f ||
      unit >= 0x80;

  /// Takes the item with the focus. With [togglesInsertMode] it replaces a word if the
  /// option `suggest.insertMode` is to insert, and the other way around.
  void acceptSelected({
    bool keepsAlternatives = false,
    bool togglesInsertMode = false,
  }) {
    model.finishFilter();
    if (list.focused case final focused?) {
      _accept(
        focused,
        keepsAlternatives: keepsAlternatives,
        togglesInsertMode: togglesInsertMode,
      );
    } else {
      _alternatives.clear();
      cancel();
    }
  }

  void acceptNextAlternative() => _alternatives.takeNext();
  void acceptPreviousAlternative() => _alternatives.takePrevious();

  /// Completes the word at the cursor with the best item, without a list. If there is
  /// none, or if the text already has it, the command [fallback] runs.
  void acceptBest({String fallback = 'tab'}) {
    if (!_editor.hasOpenText) return;
    final position = _editor.position;
    model.trigger(const SuggestTrigger(isAuto: false, isShy: true));
    _best = (position: position, fallback: fallback);
    if (!(model.activeTrigger?.isShy ?? false)) return _runFallback();
    _showCursor();
  }

  void _acceptBest(CompletionModel completions) {
    if (_best == null) return;
    final items = completions.items;
    if (items.isNotEmpty) {
      final index = _bestOf(items);
      final item = items[index];
      if (_changesText(item)) {
        _best = null;
        _accept(
          (item: item, index: index, list: completions),
          keepsAlternatives: true,
          undoStopAfter: false,
        );
        return;
      }
    }
    // This runs the fallback.
    model.cancel();
  }

  void _runFallback() {
    final best = _best;
    _best = null;
    if (best == null || !_editor.hasOpenText) return;
    if (best.position == _editor.position) _run(best.fallback);
  }

  /// A command of the editor, or one of the application.
  Future<void>? _run(String id, [List<Object?> arguments = const []]) {
    try {
      final (:status, :completion) = _editor.runCommand(
        id,
        arguments: arguments.firstOrNull,
        source: kKeyboardSource,
      );
      final task = status == .unknown
          ? _editor.services.runApplicationCommand?.call(id, arguments)
          : completion;
      return task is Future<void>
          ? task.catchError(onUnexpectedExternalError)
          : null;
    } catch (error, stackTrace) {
      onUnexpectedExternalError(error, stackTrace);
      return null;
    }
  }

  /// What it returns ends the edits that are still to come.
  CancellationTokenSource? _accept(
    SelectedSuggestion selected, {
    bool keepsAlternatives = false,
    bool togglesInsertMode = false,
    bool undoStopBefore = true,
    bool undoStopAfter = true,
    int? suffixDelta,
  }) {
    final snippets = _editor.getContribution(SnippetController.contribution);
    if (!_editor.hasOpenText || snippets == null) return null;
    final text = _editor.text;
    bool isSameText() => _editor.hasOpenText && identical(_editor.text, text);
    final version = text.alternativeVersionId;
    final (:item, index: _, :list) = selected;
    final CompletionItem(
      :insertText,
      :insertAsSnippet,
      :keepWhitespace,
      :additionalTextEdits,
      :command,
    ) = item.completion;

    if (undoStopBefore) _editor.pushUndoStop();

    // Before other edits move the cursor.
    final position = _editor.position;
    final replaces =
        (_editor.getOption(.suggest).insertMode == .replace) !=
        togglesInsertMode;
    final asked = item.position.column;
    final overwriteBefore = position.column - item.startColumn;
    final suffix = suffixDelta ?? _suffix?.deltaAt(position) ?? 0;
    final overwriteAfter =
        (replaces ? item.replaceEndColumn : item.insertEndColumn) -
        asked +
        suffix;

    _memory.memorize(
      text,
      position,
      item,
      mode: _editor.getOption(.suggestSelection),
      isShared: _editor.getOption(.suggest).shareSuggestSelections,
    );

    // They are needed until all is done, and the next list has its own.
    final received = DisposableStore();
    model.release().forEach(received.add);
    final source = CancellationTokenSource();
    final tasks = <Future<void>>[];
    try {
      if (additionalTextEdits == null && !item.isResolved) {
        tasks.add(_addLateEdits(item, source, pushesUndoStop: undoStopAfter));
        undoStopAfter = false;
      }
      model.cancel();
      if (!isSameText()) return null;

      if (additionalTextEdits != null && additionalTextEdits.isNotEmpty) {
        _edit([
          for (final TextReplacement(:range, :text) in additionalTextEdits)
            .replaceMove(
              // What is behind the cursor has moved with what was typed since.
              range.startLineNumber == item.position.lineNumber &&
                      range.startColumn > asked
                  ? Range(
                      range.startLineNumber,
                      range.startColumn + position.column - asked,
                      range.endLineNumber,
                      range.endColumn +
                          (range.startLineNumber == range.endLineNumber
                              ? position.column - asked
                              : 0),
                    )
                  : range,
              text,
            ),
        ], 'suggestController.additionalTextEdits.sync');
        if (!isSameText()) return null;
      }

      snippets.insert(
        insertAsSnippet ? insertText : SnippetParser.escape(insertText),
        options: SnippetInsertOptions(
          overwriteBefore: overwriteBefore,
          overwriteAfter: overwriteAfter,
          adjustWhitespace: !keepWhitespace,
          clipboardText: list.clipboardText,
          overtyped: (selectionIndex) => _overtyped[selectionIndex],
        ),
        undoStopBefore: false,
        undoStopAfter: false,
        reason: .suggest(null),
      );
      final inserted = text.alternativeVersionId;
      if (undoStopAfter) _editor.pushUndoStop();

      if (command != null) {
        if (command.id == triggerCommandId) {
          model.trigger(const SuggestTrigger(isAuto: true, isRetrigger: true));
        } else if (_run(command.id, command.arguments) case final task?) {
          tasks.add(task);
        }
      }

      // What a command has done to the text cannot be taken back with the item.
      if (keepsAlternatives && text.alternativeVersionId == inserted) {
        var current = source;
        _alternatives.offer(selected, (next) {
          current.cancel();
          if (!isSameText() || !text.canUndo) return;
          if (text.alternativeVersionId != version) text.undo();
          current =
              _accept(
                next,
                togglesInsertMode: togglesInsertMode,
                undoStopBefore: false,
                undoStopAfter: false,
                suffixDelta: suffix,
              ) ??
              current;
        });
      }

      if (additionalTextEdits != null && additionalTextEdits.isNotEmpty) {
        _editor.announce(
          _kNls.localize(
            'aria.alert.snippet',
            "Accepting '{0}' made {1} additional edits",
            [item.completion.label, additionalTextEdits.length],
          ),
        );
      }
      return source;
    } finally {
      unawaited(_disposeAfter(tasks, received));
    }
  }

  Future<void> _disposeAfter(
    List<Future<void>> tasks,
    DisposableStore received,
  ) async {
    if (tasks.isNotEmpty) {
      _inUse.add(received);
      // Without an error, so that the lists go in any case.
      await [
        for (final task in tasks) task.catchError(onUnexpectedExternalError),
      ].wait;
      _inUse.remove(received);
    }
    received.dispose();
  }

  /// Makes the edits of a provider. They can be wrong, such as two that overlap: then the
  /// user still gets the item.
  void _edit(List<SingleEditOperation> edits, String source) {
    final scroll = StableEditorScroll(_editor);
    try {
      _editor.edit(edits, source: source);
    } catch (error, stackTrace) {
      onUnexpectedExternalError(error, stackTrace);
    }
    scroll.restoreCursor();
  }

  /// Makes the other edits of [item] when its provider has them, unless something was
  /// changed before them by then.
  Future<void> _addLateEdits(
    SuggestItem item,
    CancellationTokenSource source, {
    required bool pushesUndoStop,
  }) async {
    final text = _editor.text;
    Position? firstChange;
    var hasTyped = false;
    final cancelled = Completer<void>();
    _late.add(source);
    final listeners = DisposableStore()
      ..add(
        source.token.onCancellationRequested.listen((_) {
          if (!cancelled.isCompleted) cancelled.complete();
        }),
      )
      ..add(_editor.onDidChangeText.listen((_) => source.cancel()))
      ..add(
        text.onDidChangeContent.listen((event) {
          if (event.isFlush) return source.cancel();
          for (final change in event.changes) {
            final end = change.range.endPosition;
            if (firstChange == null || end.isBefore(firstChange!)) {
              firstChange = end;
            }
          }
        }),
      )
      ..add(
        _editor.onWillType.listen((_) {
          if (hasTyped) return;
          hasTyped = true;
          if (pushesUndoStop) _editor.pushUndoStop();
        }),
      );
    // A provider that never answers holds on to nothing when the text goes.
    await Future.any([item.resolve(source.token), cancelled.future]);
    listeners.dispose();
    _late.remove(source);

    final edits = item.completion.additionalTextEdits;
    if (source.token.isCancellationRequested ||
        edits == null ||
        edits.isEmpty ||
        edits.any(
          (it) => firstChange?.isBefore(it.range.startPosition) ?? false,
        )) {
      return;
    }
    if (hasTyped) _editor.pushUndoStop();
    _edit([
      for (final TextReplacement(:range, :text) in edits)
        .replaceMove(range, text),
    ], 'suggestController.additionalTextEdits.async');
    if (hasTyped || pushesUndoStop) _editor.pushUndoStop();
  }

  // endregion
}

/// Something that the bar below the list offers.
typedef SuggestAction = ({
  String label,
  String commandId,

  /// Whether it stands at the other end, away from those that take an item.
  bool isAtEnd,
});

/// Finds out how much came or went behind the cursor since the providers were asked, such
/// as a bracket that closes by itself.
///
/// A decoration, as upstream has it, would make the editor tell of moves of the cursor
/// that it still holds back, in the middle of a trigger.
class _LineSuffix(CodeEditor editor) implements IDisposable {
  final ITextModel _text = editor.text;
  final Position _position = editor.position;

  /// Where the character is now that was behind the cursor. At the end of a line there is
  /// none.
  int? _next;
  IDisposable? _listener;

  this {
    if (_text.getLineMaxColumn(_position.lineNumber) != _position.column) {
      _next = _text.getOffsetAt(_position);
      _listener = _text.onDidChangeContent.listen((event) {
        // The last one in the text comes first.
        event.changes.forEach(_follow);
      });
    }
  }

  @override
  void dispose() => _listener?.dispose();

  void _follow(ModelContentChange change) {
    final next = _next!;
    final start = change.rangeOffset;
    final end = start + change.rangeLength;
    if (end <= next) {
      _next = next + change.text.length - change.rangeLength;
    } else if (start < next) {
      // It is gone itself.
      _next = start + math.min(change.text.length, next - start);
    }
  }

  int deltaAt(Position position) {
    if (_position.lineNumber != position.lineNumber) return 0;
    final next = _next;
    return next == null
        ? _text.getLineMaxColumn(position.lineNumber) - position.column
        : next - _text.getOffsetAt(position);
  }
}
