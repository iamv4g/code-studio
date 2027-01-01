import '../../../../base/common/lifecycle.dart';
import '../../../../base/common/observable.dart';
import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/range.dart';
import '../../../common/text_model_edit_source.dart';
import 'snippet_parser.dart';
import 'snippet_session.dart';

/// Puts snippets into the text of one editor, and goes with the user from one placeholder
/// to the next, until they have reached the last one or have gone elsewhere.
class SnippetController(final CodeEditor _editor) implements IDisposable {
  static const contribution = EditorContribution(SnippetController.new);

  SnippetSession? _session;

  /// That of the text before the session: who undoes until there has undone the snippet.
  int? _versionBefore;

  /// The one that an undo has taken out of the text, until a redo brings it back or
  /// something else is done.
  SnippetSession? _resting;

  /// What it listens to while there is one of the two.
  final DisposableStore _listeners = DisposableStore();
  bool _isMoving = false;

  /// Whether the user is in a placeholder.
  IObservable<bool> get isInSnippet => _isInSnippet;
  final ObservableValue<bool> _isInSnippet = ObservableValue(false);

  /// What the user can choose from in the placeholder in which they are.
  ///
  /// This is the place for contrib/suggest, which has to show the options when this
  /// changes, and to call [next] when the user has taken one. Until then the first one
  /// stands there, selected, and the user types over it.
  IObservable<Choice?> get choice => _choice;
  final ObservableValue<Choice?> _choice = ObservableValue(null);

  /// The place of [choice], for what takes its place.
  Range? get choiceRange => _session?.activeChoice?.range;

  bool get hasNextTabstop => switch (_session) {
    final session? when _isInSnippet.get() => !session.isAtLastPlaceholder,
    _ => false,
  };

  bool get hasPreviousTabstop => switch (_session) {
    final session? when _isInSnippet.get() => !session.isAtFirstPlaceholder,
    _ => false,
  };

  /// From the first placeholder to the last one.
  Range? get enclosingRange => _session?.enclosingRange;

  @override
  void dispose() {
    cancel();
    _listeners.dispose();
  }

  /// Puts the snippet [template] at all cursors. In the placeholder of another snippet it
  /// becomes a part of that.
  void insert(
    String template, {
    SnippetInsertOptions options = const SnippetInsertOptions(),
    bool undoStopBefore = true,
    bool undoStopAfter = true,
    TextModelEditSource reason = .snippet,
  }) => _insert(
    SnippetSession(_editor, template, options),
    template,
    options,
    undoStopBefore: undoStopBefore,
    undoStopAfter: undoStopAfter,
    reason: reason,
  );

  /// Makes [edits], whose placeholders with the same number belong together. Another
  /// snippet ends.
  void apply(
    List<SnippetEdit> edits, {
    SnippetInsertOptions options = const SnippetInsertOptions(),
    bool undoStopBefore = true,
    bool undoStopAfter = true,
    TextModelEditSource reason = .snippet,
  }) => _insert(
    SnippetSession.ofEdits(_editor, edits, options),
    null,
    options,
    undoStopBefore: undoStopBefore,
    undoStopAfter: undoStopAfter,
    reason: reason,
  );

  /// Begins [next], or puts [template] into the session that there is.
  void _insert(
    SnippetSession next,
    String? template,
    SnippetInsertOptions options, {
    required bool undoStopBefore,
    required bool undoStopAfter,
    required TextModelEditSource reason,
  }) {
    if (!_editor.hasOpenText) return;
    if (template == null) {
      final text = _editor.text;
      final version = text.versionId;
      cancel();
      // Who heard of it can have done something else, for which the edits are not. A
      // snippet that is still there has changed the text.
      if (!_editor.hasOpenText ||
          !identical(_editor.text, text) ||
          text.versionId != version) {
        return;
      }
    }
    // Not while the text is changed: it would look as if the user had gone elsewhere.
    _listeners.clear();
    _resting = null;
    if (undoStopBefore) _editor.pushUndoStop();
    final old = _session;
    final session = old ?? next;
    try {
      if (old == null) {
        _versionBefore = _editor.text.alternativeVersionId;
        _session = next;
        next.insert(reason);
      } else {
        old.merge(template!, options);
      }
    } on Object {
      cancel();
      rethrow;
    }
    // Who heard of the change can have ended it or begun another one.
    if (!identical(session, _session)) return;
    if (undoStopAfter) _editor.pushUndoStop();
    _listen();
    _updateState();
  }

  void _listen() {
    _listeners
      ..clear()
      ..add(
        // Of the text and not of the editor, which tells of an undo before the text has
        // its old version again.
        _editor.text.onDidChangeContent.listen((event) {
          if (event.isFlush) {
            cancel();
          } else if (_isUndone) {
            _rest();
          } else if (event.isUndoing || event.isRedoing) {
            _updateState();
          }
        }),
      )
      ..add(_editor.onDidChangeText.listen((_) => cancel()))
      ..add(
        _editor.onDidChangeCursor.listen((event) {
          // These, too, come before the text has its old version, and then it tells.
          if (event.reason case .undo || .redo) return;
          if (!_isMoving) _updateState();
        }),
      );
  }

  /// The snippet is not in the text any more. It ends, but comes back with a redo.
  void _rest() {
    final session = _resting = _session;
    _session = null;
    _listeners
      ..clear()
      ..add(
        _editor.text.onDidChangeContent.listen((event) {
          if (event.isRedoing && session!.isInsertedAgain) {
            _wake();
          } else if (!event.isUndoing && !event.isRedoing) {
            cancel();
          }
        }),
      )
      ..add(_editor.onDidChangeText.listen((_) => cancel()));
    _tell(isInSnippet: false, choice: null);
    session!.dispose();
  }

  void _wake() {
    final session = _session = _resting;
    _resting = null;
    _listen();
    session!.restore();
    _updateState();
  }

  bool get _isUndone => _editor.text.alternativeVersionId == _versionBefore;

  void _updateState() {
    final session = _session;
    if (session == null) return;
    // Undone is also one that could not be inserted.
    if (!session.isHere || _isUndone || !session.hasPlaceholder) {
      return cancel();
    }
    if (session.isAtLastPlaceholder || !session.isSelectionWithinPlaceholders) {
      _editor.pushUndoStop();
      return cancel();
    }
    _tell(isInSnippet: true, choice: session.activeChoice?.choice);
  }

  /// Who listens hears of both when both are right.
  void _tell({required bool isInSnippet, required Choice? choice}) =>
      transaction((tx) {
        _isInSnippet.set(isInSnippet, tx);
        _choice.set(choice, tx);
      });

  void next() => _move((session) => session.next());
  void previous() => _move((session) => session.previous());

  void _move(void Function(SnippetSession session) move) {
    final session = _session;
    if (session == null) return;
    // On the way the cursors are not yet where they belong.
    _isMoving = true;
    try {
      move(session);
    } finally {
      _isMoving = false;
    }
    _updateState();
  }

  /// Goes to the last placeholder, past the others.
  void finish() {
    final session = _session;
    if (session == null) return;
    // Not through one that somebody begins when this one ends, and not for ever if
    // somebody goes back each time.
    bool isIn() => _isInSnippet.get() && identical(session, _session);
    for (var left = session.placesLeft; left > 0 && isIn(); left--) {
      next();
    }
    if (isIn()) cancel();
  }

  /// Ends it. The text stays as it is, and the cursors too, or only the first one with
  /// [resetSelection].
  void cancel({bool resetSelection = false}) {
    final session = _session;
    _session = null;
    _resting = null;
    _versionBefore = null;
    _listeners.clear();
    // Before the decorations go: who hears of those can begin another one.
    _tell(isInSnippet: false, choice: null);
    session?.dispose();
    if (resetSelection && _session == null && _editor.hasOpenText) {
      _editor.selection = _editor.selection;
    }
  }
}

class const _SnippetCommand(
  super.id,
  final void Function(SnippetController controller) _run, {
  final bool Function(SnippetController controller) _canRun = _isIn,
}) extends SimpleEditorCommand {
  static bool _isIn(SnippetController controller) =>
      controller.isInSnippet.get();

  @override
  bool isEnabled(ICommandEditor editor) =>
      switch (editor.getContribution(SnippetController.contribution)) {
        null => false,
        final controller => _canRun(controller),
      };

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    if (editor.getContribution(SnippetController.contribution)
        case final controller?) {
      _run(controller);
    }
  }
}

/// The commands for going through the placeholders of a snippet.
abstract final class SnippetCommands {
  static const EditorCommand<void> nextPlaceholder = _SnippetCommand(
    'jumpToNextSnippetPlaceholder',
    _next,
    canRun: _hasNext,
  );
  static const EditorCommand<void> previousPlaceholder = _SnippetCommand(
    'jumpToPrevSnippetPlaceholder',
    _previous,
    canRun: _hasPrevious,
  );
  static const EditorCommand<void> leaveSnippet = _SnippetCommand(
    'leaveSnippet',
    _leave,
    canRun: _isInOrResting,
  );
  static const EditorCommand<void> acceptSnippet = _SnippetCommand(
    'acceptSnippet',
    _accept,
  );

  /// A redo does not bring back what the user has left.
  static bool _isInOrResting(SnippetController it) =>
      it.isInSnippet.get() || it._resting != null;
  static bool _hasNext(SnippetController it) => it.hasNextTabstop;
  static bool _hasPrevious(SnippetController it) => it.hasPreviousTabstop;
  static void _next(SnippetController it) => it.next();
  static void _previous(SnippetController it) => it.previous();
  static void _leave(SnippetController it) => it.cancel(resetSelection: true);
  static void _accept(SnippetController it) => it.finish();

  static bool _hasChoice(ICommandEditor editor) =>
      editor.getContribution(SnippetController.contribution)?.choice.get() !=
      null;

  static const all = [
    nextPlaceholder,
    previousPlaceholder,
    leaveSnippet,
    acceptSnippet,
  ];

  static const keyBindings = [
    KeyBinding(nextPlaceholder, [.new(.tab)], weight: _weight),
    KeyBinding(previousPlaceholder, [.new(.tab, shift: true)], weight: _weight),
    // Before the list of the choices, which has the same key.
    KeyBinding(
      previousPlaceholder,
      [.new(.tab, shift: true)],
      weight: KeyBindingWeight.editorContrib + 91,
      when: _hasChoice,
    ),
    KeyBinding(leaveSnippet, [
      .new(.escape),
      .new(.escape, shift: true),
    ], weight: _weight),
  ];

  static const _weight = KeyBindingWeight.editorContrib + 30;
}
