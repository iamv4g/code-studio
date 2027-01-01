import 'dart:async';

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../common/core/selection.dart';
import '../../../common/cursor_common.dart';
import '../../../common/editor_common.dart';
import '../../../common/languages.dart';
import '../../../common/languages/language_configuration_registry.dart';
import 'folding.dart';
import 'folding_model.dart';
import 'folding_ranges.dart';

/// Which regions [FoldingCommands.fold] and [FoldingCommands.unfold] change.
@immutable
class const FoldingArguments({
  /// How many around each other. Null stands for one.
  final int? levels,

  /// Whether from the smallest region outwards, or from there inwards. If this and
  /// [levels] are null, the smallest region that is not folded yet is folded.
  final bool? isUp,

  /// The lines whose regions are meant. Null stands for those where a selection starts.
  final List<int>? lineNumbers,
});

/// What a command works with.
class _Context(
  final ICommandEditor _editor,
  final FoldingController controller,
  final FoldingModel model,
) {
  List<Selection> get selections => _editor.viewModel.selections;

  /// Where the selections start.
  List<int> get lineNumbers => [
    for (final selection in selections) selection.startLineNumber,
  ];

  ResolvedLanguageConfiguration get language => _editor
      .viewModel
      .cursorConfig
      .languageConfigurationService
      .getLanguageConfiguration(model.text.languageId);

  void goToLine(int? lineNumber) {
    if (lineNumber != null) {
      _editor.viewModel.setCursorStates(
        kProgramSource,
        .notSet,
        PartialModelCursorState.fromSelections([
          Selection(lineNumber, 1, lineNumber, 1),
        ]),
      );
    }
  }
}

/// Does something with the regions of the text as it is now, and shows where the first
/// selection starts.
FutureOr<void> _change(
  ICommandEditor editor,
  void Function(_Context context) change,
) => switch (editor.getContribution(FoldingController.contribution)) {
  final controller? => controller.change(
    (model) => change(_Context(editor, controller, model)),
  ),
  null => null,
};

class const _FoldingCommand(
  super.id,
  final void Function(_Context context) _fold,
) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      editor.viewModel.getEditorOption(.folding);

  @override
  FutureOr<void> run(ICommandEditor editor, void arguments, String source) =>
      _change(editor, _fold);
}

/// Folds all regions of a level, but not those with a selection.
class const _FoldLevelCommand(final int _level) extends SimpleEditorCommand {
  this : super('editor.foldLevel$_level');

  @override
  bool isEnabled(ICommandEditor editor) =>
      editor.viewModel.getEditorOption(.folding);

  @override
  FutureOr<void> run(ICommandEditor editor, void arguments, String source) =>
      _change(
        editor,
        (context) => context.model.setCollapsedAtLevel(
          _level,
          isCollapsed: true,
          except: SelectedLines(context.selections),
        ),
      );
}

class const _FoldLinesCommand(super.id, {required final bool _isCollapsed})
    extends EditorCommand<FoldingArguments> {
  @override
  bool isEnabled(ICommandEditor editor) =>
      editor.viewModel.getEditorOption(.folding);

  /// Knows `levels`, a number, `direction`, which is `up` or another text, and
  /// `selectionLines`, a list of numbers that begin with 0.
  @override
  ({FoldingArguments arguments})? parseArguments(Object? json) {
    if (json == null) return (arguments: const FoldingArguments());
    if (json is! Map<Object?, Object?> ||
        // As in VS Code, where only what is not there can be left out.
        [
          'levels',
          'direction',
          'selectionLines',
        ].any((name) => json.containsKey(name) && json[name] == null)) {
      return null;
    }
    return switch ((
      json['levels'],
      json['direction'],
      json['selectionLines'],
    )) {
      (final num? levels, final String? direction, final List<Object?>? lines)
          when lines?.every((line) => line is num) ?? true =>
        (
          arguments: FoldingArguments(
            levels: levels?.toInt(),
            isUp: direction == null ? null : direction == 'up',
            lineNumbers: lines == null
                ? null
                : [for (final line in lines) (line! as num).toInt() + 1],
          ),
        ),
      _ => null,
    };
  }

  @override
  FutureOr<void> run(
    ICommandEditor editor,
    FoldingArguments arguments,
    String source,
  ) => _change(editor, (context) {
    final FoldingArguments(:levels, :isUp, :lineNumbers) = arguments;
    final lines = lineNumbers ?? context.lineNumbers;
    final count = levels == null || levels == 0 ? 1 : levels;
    if (isUp ?? false) {
      context.model.setCollapsedUp(
        lines,
        isCollapsed: _isCollapsed,
        levels: count,
      );
    } else if (_isCollapsed && levels == null && isUp == null) {
      context.model.setNextCollapsed(lines, isCollapsed: true);
    } else {
      context.model.setCollapsedDown(
        isCollapsed: _isCollapsed,
        levels: count,
        lineNumbers: lines,
      );
    }
  });
}

/// The commands that fold and unfold the regions of a text.
abstract final class FoldingCommands {
  static const EditorCommand<FoldingArguments> unfold = _FoldLinesCommand(
    'editor.unfold',
    isCollapsed: false,
  );
  static const EditorCommand<FoldingArguments> fold = _FoldLinesCommand(
    'editor.fold',
    isCollapsed: true,
  );
  static const EditorCommand<void> unfoldRecursively = _FoldingCommand(
    'editor.unfoldRecursively',
    _unfoldRecursively,
  );
  static const EditorCommand<void> foldRecursively = _FoldingCommand(
    'editor.foldRecursively',
    _foldRecursively,
  );
  static const EditorCommand<void> toggle = _FoldingCommand(
    'editor.toggleFold',
    _toggle,
  );
  static const EditorCommand<void> toggleRecursively = _FoldingCommand(
    'editor.toggleFoldRecursively',
    _toggleRecursively,
  );
  static const EditorCommand<void> foldAll = _FoldingCommand(
    'editor.foldAll',
    _foldAll,
  );
  static const EditorCommand<void> unfoldAll = _FoldingCommand(
    'editor.unfoldAll',
    _unfoldAll,
  );
  static const EditorCommand<void> foldAllBlockComments = _FoldingCommand(
    'editor.foldAllBlockComments',
    _foldAllBlockComments,
  );

  /// Those such as from `#region` to `#endregion`.
  static const EditorCommand<void> foldAllMarkerRegions = _FoldingCommand(
    'editor.foldAllMarkerRegions',
    _foldAllMarkerRegions,
  );
  static const EditorCommand<void> unfoldAllMarkerRegions = _FoldingCommand(
    'editor.unfoldAllMarkerRegions',
    _unfoldAllMarkerRegions,
  );
  static const EditorCommand<void> foldAllExcept = _FoldingCommand(
    'editor.foldAllExcept',
    _foldAllExcept,
  );
  static const EditorCommand<void> unfoldAllExcept = _FoldingCommand(
    'editor.unfoldAllExcept',
    _unfoldAllExcept,
  );
  static const EditorCommand<void> goToParent = _FoldingCommand(
    'editor.gotoParentFold',
    _goToParent,
  );
  static const EditorCommand<void> goToPrevious = _FoldingCommand(
    'editor.gotoPreviousFold',
    _goToPrevious,
  );
  static const EditorCommand<void> goToNext = _FoldingCommand(
    'editor.gotoNextFold',
    _goToNext,
  );

  /// Makes a folded region of each selection.
  static const EditorCommand<void> createFromSelection = _FoldingCommand(
    'editor.createFoldingRangeFromSelection',
    _createFromSelection,
  );

  /// Takes away the regions that [createFromSelection] has made.
  static const EditorCommand<void> removeManual = _FoldingCommand(
    'editor.removeManualFoldingRanges',
    _removeManual,
  );
  static const EditorCommand<void> toggleImports = _FoldingCommand(
    'editor.toggleImportFold',
    _toggleImports,
  );

  /// "Fold Level 1" to "Fold Level 7".
  static const List<EditorCommand<void>> foldLevels = [
    _FoldLevelCommand(1),
    _FoldLevelCommand(2),
    _FoldLevelCommand(3),
    _FoldLevelCommand(4),
    _FoldLevelCommand(5),
    _FoldLevelCommand(6),
    _FoldLevelCommand(7),
  ];

  static void _unfoldRecursively(_Context context) => context.model
      .setCollapsedDown(isCollapsed: false, lineNumbers: context.lineNumbers);
  static void _foldRecursively(_Context context) => context.model
      .setCollapsedDown(isCollapsed: true, lineNumbers: context.lineNumbers);
  static void _toggle(_Context context) =>
      context.model.toggleAtLines(context.lineNumbers);
  static void _toggleRecursively(_Context context) =>
      context.model.toggleAtLines(context.lineNumbers, levels: null);
  static void _foldAll(_Context context) =>
      context.model.setCollapsedDown(isCollapsed: true);
  static void _unfoldAll(_Context context) =>
      context.model.setCollapsedDown(isCollapsed: false);
  static void _foldAllExcept(_Context context) =>
      context.model.setCollapsedForRest(context.lineNumbers, isCollapsed: true);
  static void _unfoldAllExcept(_Context context) => context.model
      .setCollapsedForRest(context.lineNumbers, isCollapsed: false);

  static void _foldAllBlockComments(_Context context) {
    final start = context.language.comments?.blockCommentStartToken;
    _setCollapsed(
      context.model,
      .comment,
      start == null ? null : RegExp('^\\s*${RegExp.escape(start)}'),
      isCollapsed: true,
    );
  }

  static void _foldAllMarkerRegions(_Context context) => _setCollapsed(
    context.model,
    .region,
    context.language.foldingRules.markers?.start,
    isCollapsed: true,
  );
  static void _unfoldAllMarkerRegions(_Context context) => _setCollapsed(
    context.model,
    .region,
    context.language.foldingRules.markers?.start,
    isCollapsed: false,
  );

  /// Goes by [kind] if who found the regions knows kinds, otherwise by the first lines.
  static void _setCollapsed(
    FoldingModel model,
    FoldingRangeKind kind,
    RegExp? firstLine, {
    required bool isCollapsed,
  }) {
    if (model.regions.hasKinds) {
      model.setCollapsedForKind(kind, isCollapsed: isCollapsed);
    } else if (firstLine != null) {
      model.setCollapsedForMatchingLines(firstLine, isCollapsed: isCollapsed);
    }
  }

  static void _goToParent(_Context context) => context.goToLine(
    context.model.getParentFoldLine(context.lineNumbers.first),
  );
  static void _goToPrevious(_Context context) => context.goToLine(
    context.model.getPreviousFoldLine(context.lineNumbers.first),
  );
  static void _goToNext(_Context context) => context.goToLine(
    context.model.getNextFoldLine(context.lineNumbers.first),
  );

  static void _createFromSelection(_Context context) {
    final ranges = [
      for (final Selection(:startLineNumber, :endLineNumber, :endColumn)
          in context.selections)
        // The last line is not selected if its first letter is not.
        if (endColumn == 1 ? endLineNumber - 1 : endLineNumber case final end
            when end > startLineNumber)
          FoldRange(
            startLineNumber,
            end,
            isCollapsed: true,
            source: .userDefined,
          ),
    ];
    if (ranges.isEmpty) return;
    context.goToLine(ranges.last.startLineNumber);
    mergeSort(
      ranges,
      compare: (a, b) => a.startLineNumber.compareTo(b.startLineNumber),
    );
    context.model.addManualRanges(ranges);
  }

  static void _removeManual(_Context context) {
    context.model.removeManualRanges(context.selections);
    context.controller.refresh();
  }

  static void _toggleImports(_Context context) {
    final regions = context.model.regions;
    context.model.toggleCollapseState([
      for (var i = 0; i < regions.length; i++)
        if (regions.getKind(i) == .imports) regions.toRegion(i),
    ]);
    context.controller.refresh();
  }

  static const all = <EditorCommand<Object?>>[
    unfold,
    unfoldRecursively,
    fold,
    foldRecursively,
    toggleRecursively,
    foldAll,
    unfoldAll,
    foldAllBlockComments,
    foldAllMarkerRegions,
    unfoldAllMarkerRegions,
    foldAllExcept,
    unfoldAllExcept,
    toggle,
    goToParent,
    goToPrevious,
    goToNext,
    createFromSelection,
    removeManual,
    toggleImports,
    ...foldLevels,
  ];

  static const keyBindings = [
    KeyBinding(
      unfold,
      [.new(.bracketRight, ctrlCmd: true, shift: true)],
      mac: [.new(.bracketRight, ctrlCmd: true, alt: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      fold,
      [.new(.bracketLeft, ctrlCmd: true, shift: true)],
      mac: [.new(.bracketLeft, ctrlCmd: true, alt: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(unfoldRecursively, [
      .new(.keyK, ctrlCmd: true),
      .new(.bracketRight, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(foldRecursively, [
      .new(.keyK, ctrlCmd: true),
      .new(.bracketLeft, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(toggle, [
      .new(.keyK, ctrlCmd: true),
      .new(.keyL, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(toggleRecursively, [
      .new(.keyK, ctrlCmd: true),
      .new(.keyL, ctrlCmd: true, shift: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(foldAllBlockComments, [
      .new(.keyK, ctrlCmd: true),
      .new(.slash, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(foldAllMarkerRegions, [
      .new(.keyK, ctrlCmd: true),
      .new(.digit8, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(unfoldAllMarkerRegions, [
      .new(.keyK, ctrlCmd: true),
      .new(.digit9, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(foldAllExcept, [
      .new(.keyK, ctrlCmd: true),
      .new(.minus, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(unfoldAllExcept, [
      .new(.keyK, ctrlCmd: true),
      .new(.equal, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(foldAll, [
      .new(.keyK, ctrlCmd: true),
      .new(.digit0, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(unfoldAll, [
      .new(.keyK, ctrlCmd: true),
      .new(.keyJ, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(createFromSelection, [
      .new(.keyK, ctrlCmd: true),
      .new(.comma, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(removeManual, [
      .new(.keyK, ctrlCmd: true),
      .new(.period, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(_FoldLevelCommand(1), [
      .new(.keyK, ctrlCmd: true),
      .new(.digit1, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(_FoldLevelCommand(2), [
      .new(.keyK, ctrlCmd: true),
      .new(.digit2, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(_FoldLevelCommand(3), [
      .new(.keyK, ctrlCmd: true),
      .new(.digit3, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(_FoldLevelCommand(4), [
      .new(.keyK, ctrlCmd: true),
      .new(.digit4, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(_FoldLevelCommand(5), [
      .new(.keyK, ctrlCmd: true),
      .new(.digit5, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(_FoldLevelCommand(6), [
      .new(.keyK, ctrlCmd: true),
      .new(.digit6, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(_FoldLevelCommand(7), [
      .new(.keyK, ctrlCmd: true),
      .new(.digit7, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
  ];
}
