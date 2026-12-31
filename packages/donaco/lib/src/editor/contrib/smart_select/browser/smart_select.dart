import 'dart:async';

import 'package:collection/collection.dart';

import '../../../../base/common/cancellation.dart';
import '../../../../base/common/errors.dart';
import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/cursor_common.dart';
import '../../../common/editor_common.dart';
import '../../../common/language_feature_registry.dart';
import '../../../common/languages.dart';
import '../../../common/model.dart';
import '../../../common/view_model.dart';
import 'bracket_selections.dart';
import 'word_selections.dart';

/// The ranges around each of [positions] to which the selection can grow, the
/// smallest first and each inside of the next one.
///
/// The [registry] has the providers of the language. Without one the brackets take
/// their place. The word and the whole text are always there. It is a future only if
/// a provider answers with one.
FutureOr<List<List<Range>>> provideSelectionRanges(
  LanguageFeatureRegistry<ISelectionRangeProvider> registry,
  ITextModel model,
  List<Position> positions,
  EditorSmartSelectOptions options,
  CancellationToken token,
) {
  final providers = registry.all(model);
  final brackets = providers.isEmpty
      ? bracketSelections(model, positions)
      : null;
  final ranges = [
    for (final (i, position) in positions.indexed)
      [
        ...?brackets?[i],
        ...wordSelections(
          model,
          position,
          selectSubwords: options.selectSubwords,
        ),
      ],
  ];

  void add(List<List<Range>>? answer) {
    if (answer == null || answer.length != positions.length) return;
    for (final (i, position) in positions.indexed) {
      ranges[i].addAll(
        answer[i].where((range) => range.containsPosition(position)),
      );
    }
  }

  final pending = <Future<void>>[];
  for (final provider in providers) {
    try {
      final answer = provider.provideSelectionRanges(model, positions, token);
      if (answer is Future<List<List<Range>>?>) {
        pending.add(answer.then(add, onError: onUnexpectedExternalError));
      } else {
        add(answer);
      }
    } catch (error, stackTrace) {
      onUnexpectedExternalError(error, stackTrace);
    }
  }

  List<List<Range>> finish() => [
    for (final around in ranges) _nest(model, around, options),
  ];
  return pending.isEmpty
      ? finish()
      : Future.wait(pending).then((_) => finish());
}

/// Those of [ranges] that contain each other, the smallest first.
List<Range> _nest(
  ITextModel model,
  List<Range> ranges,
  EditorSmartSelectOptions options,
) {
  ranges.sort(
    (a, b) => switch (b.startPosition.compareTo(a.startPosition)) {
      0 => a.endPosition.compareTo(b.endPosition),
      final order => order,
    },
  );

  final result = <Range>[];
  for (final range in ranges) {
    final last = result.lastOrNull;
    if (last == null) {
      result.add(range);
    } else if (range.containsRange(last) && !range.equalsRange(last)) {
      if (options.selectLeadingAndTrailingWhitespace) {
        result.addAll(_linesBetween(model, last, range));
      }
      result.add(range);
    }
  }
  return result;
}

/// The lines of [inner], without the white space around them and with it, if they are
/// between it and [outer].
Iterable<Range> _linesBetween(
  ITextModel model,
  Range inner,
  Range outer,
) sync* {
  final Range(:startLineNumber, :endLineNumber) = inner;
  if (startLineNumber == outer.startLineNumber &&
      endLineNumber == outer.endLineNumber) {
    return;
  }
  bool isBetween(Range range) =>
      range.containsRange(inner) &&
      outer.containsRange(range) &&
      !range.equalsRange(outer);

  final trimmed = Range(
    startLineNumber,
    model.getLineFirstNonWhitespaceColumn(startLineNumber),
    endLineNumber,
    model.getLineLastNonWhitespaceColumn(endLineNumber),
  );
  if (isBetween(trimmed) && !trimmed.equalsRange(inner)) yield trimmed;
  final full = Range(
    startLineNumber,
    1,
    endLineNumber,
    model.getLineMaxColumn(endLineNumber),
  );
  if (isBetween(full) && full != trimmed) yield full;
}

/// The ranges around a cursor, and which of them is selected.
class const _Steps(final List<Range> _ranges, [final int _index = 0]) {
  Selection get selection => .fromRange(_ranges[_index], .ltr);

  /// The next range that differs from this one, or this one if there is none.
  _Steps move({required bool grows}) {
    final step = grows ? 1 : -1;
    for (var i = _index + step; i >= 0 && i < _ranges.length; i += step) {
      if (!_ranges[i].equalsRange(_ranges[_index])) {
        return _Steps(_ranges, i);
      }
    }
    return this;
  }
}

/// What a command has selected in a view, for the one after it.
class _Expansion(
  final int _version,
  final List<_Steps> steps,
  final List<Selection> _selections,
) {
  static final _ofViews = Expando<_Expansion>();

  /// That of [viewModel], unless something else has moved the cursors since then or
  /// has changed the text.
  static _Expansion? of(ICursorViewModel viewModel) =>
      switch (_ofViews[viewModel]) {
        final last?
            when last._version == viewModel.model.versionId &&
                last._selections.equals(viewModel.selections) =>
          last,
        _ => null,
      };

  /// Selects what [steps] say, and keeps them for the next command.
  static void select(ICursorViewModel viewModel, List<_Steps> steps) {
    viewModel.setCursorStates(
      kProgramSource,
      .notSet,
      PartialModelCursorState.fromSelections([
        for (final step in steps) step.selection,
      ]),
    );
    if (viewModel.isDisposed) return; // By who has heard of it.
    _ofViews[viewModel] = _Expansion(
      viewModel.model.versionId,
      steps,
      viewModel.selections,
    );
  }
}

/// Selects the next larger range around each cursor, or goes back to the one before.
class const SmartSelectCommand._(super.id, {required final bool _grows})
    extends SimpleEditorCommand {
  @override
  FutureOr<void> run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    if (_Expansion.of(viewModel) case final last?) {
      _move(viewModel, last.steps);
      return null;
    }
    final ICursorViewModel(:model, :selections) = viewModel;
    final version = model.versionId;
    final ranges = provideSelectionRanges(
      editor.languageFeatures.selectionRange,
      model,
      [for (final selection in selections) selection.position],
      viewModel.getEditorOption(.smartSelect),
      .none,
    );
    if (ranges is! Future<List<List<Range>>>) {
      _start(viewModel, selections, ranges);
      return null;
    }
    return ranges.then((ranges) {
      if (viewModel.isDisposed) return;
      if (_Expansion.of(viewModel) case final last?) {
        // Another call of these commands has had its answer.
        _move(viewModel, last.steps);
      } else if (model.versionId == version &&
          viewModel.selections.equals(selections)) {
        _start(viewModel, selections, ranges);
      } // Else the user has gone on in the meantime.
    });
  }

  void _start(
    ICursorViewModel viewModel,
    List<Selection> selections,
    List<List<Range>> ranges,
  ) => _move(viewModel, [
    for (final (i, selection) in selections.indexed)
      _Steps([
        selection,
        ...ranges[i].where((range) => range.containsRange(selection)),
      ]),
  ]);

  void _move(ICursorViewModel viewModel, List<_Steps> steps) =>
      _Expansion.select(viewModel, [
        for (final step in steps) step.move(grows: _grows),
      ]);
}

/// The commands that expand the selection and shrink it again.
abstract final class SmartSelectCommands {
  static const expand = SmartSelectCommand._(
    'editor.action.smartSelect.expand',
    grows: true,
  );
  static const shrink = SmartSelectCommand._(
    'editor.action.smartSelect.shrink',
    grows: false,
  );

  static const all = <EditorCommand<Object?>>[
    expand,
    shrink,
    // Its name in older versions, which settings can still have.
    SmartSelectCommand._('editor.action.smartSelect.grow', grows: true),
  ];

  static const keyBindings = [
    KeyBinding(
      expand,
      [.new(.rightArrow, shift: true, alt: true)],
      mac: [
        .new(.rightArrow, ctrlCmd: true, winCtrl: true, shift: true),
        .new(.rightArrow, winCtrl: true, shift: true),
      ],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      shrink,
      [.new(.leftArrow, shift: true, alt: true)],
      mac: [
        .new(.leftArrow, ctrlCmd: true, winCtrl: true, shift: true),
        .new(.leftArrow, winCtrl: true, shift: true),
      ],
      weight: KeyBindingWeight.editorContrib,
    ),
  ];
}
