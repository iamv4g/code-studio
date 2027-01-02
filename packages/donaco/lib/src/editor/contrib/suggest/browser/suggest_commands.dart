import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import 'suggest_controller.dart';

/// Asks for suggestions. With `auto` the list goes by itself if there is nothing.
class const _TriggerSuggest() extends EditorCommand<({bool isAuto})> {
  this : super(SuggestController.triggerCommandId);

  @override
  ({({bool isAuto}) arguments}) parseArguments(Object? json) => (
    arguments: (isAuto: json is Map<String, Object?> && json['auto'] == true),
  );

  @override
  bool isEnabled(ICommandEditor editor) {
    final text = editor.viewModel.model;
    return !editor.viewModel.cursorConfig.readOnly &&
        editor.languageFeatures.completion.has(text) &&
        SuggestController.forKey(editor)?.isVisible == false;
  }

  @override
  void run(ICommandEditor editor, ({bool isAuto}) arguments, String source) =>
      SuggestController.of(editor)?.trigger(isAuto: arguments.isAuto);
}

class const _SuggestCommand(
  super.id,
  final bool Function(SuggestController controller) _canRun,
  final void Function(SuggestController controller) _run,
) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      switch (SuggestController.forKey(editor)) {
        null => false,
        final controller => _canRun(controller),
      };

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    if (SuggestController.of(editor) case final controller?) _run(controller);
  }
}

/// Completes the word before the cursor, if the option `tabCompletion` is on. `fallback`
/// is the command that runs if nothing fits.
class const _InsertBest() extends EditorCommand<({String fallback})> {
  this : super('insertBestCompletion');

  @override
  ({({String fallback}) arguments}) parseArguments(Object? json) => (
    arguments: (
      fallback: switch (json) {
        {'fallback': final String fallback} => fallback,
        _ => 'tab',
      },
    ),
  );

  @override
  bool isEnabled(ICommandEditor editor) {
    final controller = SuggestController.forKey(editor);
    return controller != null &&
        controller.completesWithTab &&
        !controller.isVisible &&
        !controller.hasAlternatives &&
        controller.isAtEndOfWord;
  }

  @override
  void run(
    ICommandEditor editor,
    ({String fallback}) arguments,
    String source,
  ) => SuggestController.of(editor)?.acceptBest(fallback: arguments.fallback);
}

/// The next or the previous item in place of the one that Tab has put there.
class const _Alternative(
  super.id,
  final void Function(SuggestController controller) _run,
) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) {
    final controller = SuggestController.forKey(editor);
    return controller != null &&
        controller.hasAlternatives &&
        !controller.isVisible &&
        controller.completesWithTab;
  }

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    if (SuggestController.of(editor) case final controller?) _run(controller);
  }
}

/// The commands for the list of suggestions.
abstract final class SuggestCommands {
  static const EditorCommand<({bool isAuto})> trigger = _TriggerSuggest();

  static const EditorCommand<void> acceptSelected = _SuggestCommand(
    'acceptSelectedSuggestion',
    _hasFocus,
    _accept,
  );

  /// Another name of [acceptSelected], from before.
  static const EditorCommand<void> acceptSelectedOnEnter = _SuggestCommand(
    'acceptSelectedSuggestionOnEnter',
    _hasFocus,
    _accept,
  );

  /// Replaces the word if the other one inserts, and the other way around.
  static const EditorCommand<void> acceptAlternative = _SuggestCommand(
    'acceptAlternativeSelectedSuggestion',
    _hasFocus,
    _acceptAlternative,
  );
  static const EditorCommand<void> hide = _SuggestCommand(
    'hideSuggestWidget',
    _isVisible,
    _hide,
  );
  static const EditorCommand<void> selectNext = _SuggestCommand(
    'selectNextSuggestion',
    _canMove,
    _selectNext,
  );
  static const EditorCommand<void> selectNextPage = _SuggestCommand(
    'selectNextPageSuggestion',
    _canMove,
    _selectNextPage,
  );
  static const EditorCommand<void> selectLast = _SuggestCommand(
    'selectLastSuggestion',
    _canMove,
    _selectLast,
  );
  static const EditorCommand<void> selectPrevious = _SuggestCommand(
    'selectPrevSuggestion',
    _canMove,
    _selectPrevious,
  );
  static const EditorCommand<void> selectPreviousPage = _SuggestCommand(
    'selectPrevPageSuggestion',
    _canMove,
    _selectPreviousPage,
  );
  static const EditorCommand<void> selectFirst = _SuggestCommand(
    'selectFirstSuggestion',
    _canMove,
    _selectFirst,
  );

  /// For a list in which no item has the focus.
  static const EditorCommand<void> focus = _SuggestCommand(
    'focusSuggestion',
    _hasNoFocus,
    _selectFirst,
  );
  static const EditorCommand<void> focusAndAccept = _SuggestCommand(
    'focusAndAcceptSuggestion',
    _hasNoFocus,
    _focusAndAccept,
  );
  static const EditorCommand<void> toggleDetails = _SuggestCommand(
    'toggleSuggestionDetails',
    _hasFocus,
    _toggleDetails,
  );
  static const EditorCommand<void> toggleExplainMode = _SuggestCommand(
    'toggleExplainMode',
    _isVisible,
    _toggleExplaining,
  );
  static const EditorCommand<void> toggleFocus = _SuggestCommand(
    'toggleSuggestionFocus',
    _isVisible,
    _toggleFocus,
  );
  static const EditorCommand<({String fallback})> insertBest = _InsertBest();
  static const EditorCommand<void> insertNext = _Alternative(
    'insertNextSuggestion',
    _insertNext,
  );
  static const EditorCommand<void> insertPrevious = _Alternative(
    'insertPrevSuggestion',
    _insertPrevious,
  );

  static bool _isVisible(SuggestController it) => it.isVisible;
  static bool _hasFocus(SuggestController it) => it.list.focused != null;
  static bool _hasNoFocus(SuggestController it) =>
      it.isVisible && it.list.focused == null;

  /// With one item that has the focus already, the keys go to the text.
  static bool _canMove(SuggestController it) =>
      it.isVisible && (it.list.items.length > 1 || it.list.focused == null);

  static void _accept(SuggestController it) =>
      it.acceptSelected(keepsAlternatives: true);
  static void _acceptAlternative(SuggestController it) =>
      it.acceptSelected(togglesInsertMode: true);
  static void _hide(SuggestController it) => it.cancel();
  static void _selectNext(SuggestController it) => it.list.focusNext();
  static void _selectNextPage(SuggestController it) => it.list.focusNextPage();
  static void _selectLast(SuggestController it) => it.list.focusLast();
  static void _selectPrevious(SuggestController it) => it.list.focusPrevious();
  static void _selectPreviousPage(SuggestController it) =>
      it.list.focusPreviousPage();
  static void _selectFirst(SuggestController it) => it.list.focusFirst();
  static void _focusAndAccept(SuggestController it) {
    it.list.focusFirst();
    it.acceptSelected(keepsAlternatives: true);
  }

  static void _toggleDetails(SuggestController it) => it.list.toggleDetails();
  static void _toggleExplaining(SuggestController it) =>
      it.list.toggleExplaining();
  static void _toggleFocus(SuggestController it) =>
      it.list.toggleDetailsFocus();
  static void _insertNext(SuggestController it) => it.acceptNextAlternative();
  static void _insertPrevious(SuggestController it) =>
      it.acceptPreviousAlternative();

  static bool _acceptsOnEnter(ICommandEditor editor) =>
      SuggestController.of(editor)?.acceptsOnEnter ?? false;

  static const all = <EditorCommand<Object?>>[
    trigger,
    acceptSelected,
    acceptSelectedOnEnter,
    acceptAlternative,
    hide,
    selectNext,
    selectNextPage,
    selectLast,
    selectPrevious,
    selectPreviousPage,
    selectFirst,
    focus,
    focusAndAccept,
    toggleDetails,
    toggleExplainMode,
    toggleFocus,
    insertBest,
    insertNext,
    insertPrevious,
  ];

  static const _weight = KeyBindingWeight.editorContrib + 90;

  static const keyBindings = [
    KeyBinding(
      trigger,
      [.new(.space, ctrlCmd: true), .new(.keyI, ctrlCmd: true)],
      mac: [
        .new(.space, winCtrl: true),
        .new(.escape, alt: true),
        .new(.keyI, ctrlCmd: true),
      ],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(acceptSelected, [.new(.tab)], weight: _weight),
    KeyBinding(
      acceptSelected,
      [.new(.enter)],
      weight: _weight,
      when: _acceptsOnEnter,
    ),
    KeyBinding(acceptAlternative, [
      .new(.enter, shift: true),
      .new(.tab, shift: true),
    ], weight: _weight),
    KeyBinding(hide, [
      .new(.escape),
      .new(.escape, shift: true),
    ], weight: _weight),
    KeyBinding(
      selectNext,
      [.new(.downArrow), .new(.downArrow, ctrlCmd: true)],
      mac: [
        .new(.downArrow),
        .new(.downArrow, ctrlCmd: true),
        .new(.keyN, winCtrl: true),
      ],
      weight: _weight,
    ),
    KeyBinding(selectNextPage, [
      .new(.pageDown),
      .new(.pageDown, ctrlCmd: true),
    ], weight: _weight),
    KeyBinding(
      selectPrevious,
      [.new(.upArrow), .new(.upArrow, ctrlCmd: true)],
      mac: [
        .new(.upArrow),
        .new(.upArrow, ctrlCmd: true),
        .new(.keyP, winCtrl: true),
      ],
      weight: _weight,
    ),
    KeyBinding(selectPreviousPage, [
      .new(.pageUp),
      .new(.pageUp, ctrlCmd: true),
    ], weight: _weight),
    KeyBinding(
      focus,
      [.new(.space, ctrlCmd: true), .new(.keyI, ctrlCmd: true)],
      mac: [.new(.space, winCtrl: true), .new(.keyI, ctrlCmd: true)],
      weight: _weight,
    ),
    KeyBinding(
      toggleDetails,
      [.new(.space, ctrlCmd: true), .new(.keyI, ctrlCmd: true)],
      mac: [.new(.space, winCtrl: true), .new(.keyI, ctrlCmd: true)],
      weight: _weight,
    ),
    KeyBinding(
      toggleExplainMode,
      [.new(.slash, ctrlCmd: true)],
      weight: KeyBindingWeight.editorContrib,
      whileInWidget: true,
    ),
    KeyBinding(
      toggleFocus,
      [.new(.space, ctrlCmd: true, alt: true)],
      mac: [.new(.space, winCtrl: true, alt: true)],
      weight: _weight,
    ),
    KeyBinding(insertBest, [.new(.tab)], weight: _weight),
    KeyBinding(insertNext, [.new(.tab)], weight: _weight),
    KeyBinding(insertPrevious, [.new(.tab, shift: true)], weight: _weight),
  ];
}
