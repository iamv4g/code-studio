import 'dart:async';

import '../../base/common/uint.dart';
import '../../nls.dart';
import '../common/core/position.dart';
import '../common/core/range.dart';
import '../common/core/selection.dart';
import '../common/cursor/cursor_column_selection.dart';
import '../common/cursor/cursor_delete_operations.dart';
import '../common/cursor/cursor_move_commands.dart';
import '../common/cursor/cursor_type_edit_operations.dart';
import '../common/cursor/cursor_type_operations.dart';
import '../common/cursor_common.dart';
import '../common/editor_common.dart';
import '../common/model.dart';
import '../common/view_events.dart';
import '../common/view_model.dart';
import 'editor_extensions.dart';
import 'key_binding.dart';

const _kNls = Nls('vs/editor/browser/coreCommands');

extension on ICursorViewModel {
  /// Moves the cursors as one step of its own. Returns whether something
  /// changed.
  bool moveCursors(String source, List<PartialCursorState> states) {
    model.pushStackElement();
    return setCursorStates(source, .explicit, states);
  }

  void moveAndRevealCursors(String source, List<PartialCursorState> states) {
    moveCursors(source, states);
    revealAllCursors(source, horizontally: true);
  }
}

// What comes from outside. Everything else in the settings is ignored.

/// A number that is missing counts as 1, as for the model.
Position? _parsePosition(Object? json) {
  int parse(Object? number) =>
      number is num && number.isFinite ? number.toInt() : 1;
  return json is Map<String, Object?>
      ? Position(parse(json['lineNumber']), parse(json['column']))
      : null;
}

// The moves of the keys.

typedef _MoveCursor = PartialCursorState Function(
  CursorMoveCommands commands,
  CursorState cursor, {
  required bool inSelectionMode,
});

/// Moves each cursor on its own.
class const MoveEachCursorCommand._(
  super.id,
  final _MoveCursor _move, {
  final bool _inSelectionMode = false,
}) extends SimpleEditorCommand {
  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    final commands = CursorMoveCommands(viewModel);
    viewModel.moveAndRevealCursors(source, [
      for (final cursor in viewModel.cursorStates)
        _move(commands, cursor, inSelectionMode: _inSelectionMode),
    ]);
  }

  static PartialCursorState _home(
    CursorMoveCommands commands,
    CursorState cursor, {
    required bool inSelectionMode,
  }) =>
      commands.moveToBeginningOfLine(cursor, inSelectionMode: inSelectionMode);

  static PartialCursorState _lineStart(
    CursorMoveCommands commands,
    CursorState cursor, {
    required bool inSelectionMode,
  }) => PartialModelCursorState(
    cursor.modelState.move(
      cursor.modelState.position.lineNumber,
      1,
      0,
      inSelectionMode: inSelectionMode,
    ),
  );

  static PartialCursorState _lineEnd(
    CursorMoveCommands commands,
    CursorState cursor, {
    required bool inSelectionMode,
  }) {
    final lineNumber = cursor.modelState.position.lineNumber;
    return PartialModelCursorState(
      cursor.modelState.move(
        lineNumber,
        commands.viewModel.model.getLineMaxColumn(lineNumber),
        0,
        inSelectionMode: inSelectionMode,
      ),
    );
  }

  static PartialCursorState _top(
    CursorMoveCommands commands,
    CursorState cursor, {
    required bool inSelectionMode,
  }) => commands.moveToBeginningOfBuffer(
    cursor,
    inSelectionMode: inSelectionMode,
  );

  static PartialCursorState _bottom(
    CursorMoveCommands commands,
    CursorState cursor, {
    required bool inSelectionMode,
  }) => commands.moveToEndOfBuffer(cursor, inSelectionMode: inSelectionMode);
}

/// Moves to the end of the line. The argument says whether the cursor stays at
/// the end of longer lines when it moves up or down later; the settings write
/// it as `{"sticky": true}`.
class const MoveToEndCommand._(super.id, {final bool _inSelectionMode = false})
    extends EditorCommand<bool> {
  @override
  ({bool arguments}) parseArguments(Object? json) => (
    arguments: switch (json) {
      {'sticky': final value} => isTruthy(value),
      _ => false,
    },
  );

  @override
  void run(ICommandEditor editor, bool arguments, String source) {
    final viewModel = editor.viewModel;
    final commands = CursorMoveCommands(viewModel);
    viewModel.moveAndRevealCursors(source, [
      for (final cursor in viewModel.cursorStates)
        commands.moveToEndOfLine(
          cursor,
          inSelectionMode: _inSelectionMode,
          sticky: arguments,
        ),
    ]);
  }
}

/// Moves by one character or by one line of the view.
class const MoveByOneCommand._(super.id, final CursorMoveArguments _arguments)
    extends SimpleEditorCommand {
  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    viewModel.moveAndRevealCursors(
      source,
      CursorMoveCommands(viewModel).move(viewModel.cursorStates, _arguments),
    );
  }
}

/// Moves by a page. The argument is the number of lines of the view that it
/// has; null is that of the configuration. The settings write it as
/// `{"pageSize": 10}`.
class const MoveByPageCommand._(
  super.id,
  final CursorMoveDirection _direction, {
  final bool _inSelectionMode = false,
}) extends EditorCommand<int?> {
  @override
  ({int? arguments})? parseArguments(Object? json) => switch (json) {
    {'pageSize': final num pageSize} when pageSize.isFinite && pageSize != 0 =>
      (arguments: pageSize.toInt()),
    _ => (arguments: null),
  };

  @override
  void run(ICommandEditor editor, int? arguments, String source) {
    final viewModel = editor.viewModel;
    viewModel.moveAndRevealCursors(
      source,
      CursorMoveCommands(viewModel).move(
        viewModel.cursorStates,
        CursorMoveArguments(
          to: _direction,
          by: .wrappedLine,
          value: arguments ?? viewModel.cursorConfig.pageSize,
          select: _inSelectionMode,
        ),
      ),
    );
  }
}

/// Moves as the arguments say, for the settings of the user and for programs
/// such as an emulation of Vim.
class const CursorMoveCommand._(super.id)
    extends EditorCommand<CursorMoveArguments> {
  static final _directions = CursorMoveDirection.values.asNameMap();
  static final _units = CursorMoveUnit.values.asNameMap();

  /// Upstream does nothing for a direction that it does not know, and throws
  /// for a wrong type. A unit that it does not know counts as none, also here.
  @override
  ({CursorMoveArguments arguments})? parseArguments(Object? json) {
    if (json is! Map<Object?, Object?>) return null;
    final to = _directions[json['to']];
    final by = json['by'];
    final value = json['value'];
    final select = json['select'];
    final noHistory = json['noHistory'];
    if (to == null ||
        by is! String? ||
        value is! num? ||
        value != null && !value.isFinite ||
        select is! bool? ||
        noHistory is! bool?) {
      return null;
    }
    return (
      arguments: CursorMoveArguments(
        to: to,
        by: _units[by],
        value: value == null || value == 0 ? 1 : value.toInt(),
        select: select ?? false,
        noHistory: noHistory ?? false,
      ),
    );
  }

  @override
  void run(
    ICommandEditor editor,
    CursorMoveArguments arguments,
    String source,
  ) {
    final viewModel = editor.viewModel;
    viewModel.moveAndRevealCursors(
      // The history of the navigation leaves out what a program does.
      arguments.noHistory ? kProgramSource : source,
      CursorMoveCommands(viewModel).move(viewModel.cursorStates, arguments),
    );
  }
}

// The selection of columns.

extension on ICursorViewModel {
  void selectColumns(String source, ColumnSelectResult result) {
    moveCursors(source, [
      for (final state in result.viewStates) PartialViewCursorState(state),
    ]);
    cursorColumnSelectData = ColumnSelectData(
      isReal: true,
      fromViewLineNumber: result.fromLineNumber,
      fromViewVisualColumn: result.fromVisualColumn,
      toViewLineNumber: result.toLineNumber,
      toViewVisualColumn: result.toVisualColumn,
    );
    if (result.reversed) {
      revealTopMostCursor(source);
    } else {
      revealBottomMostCursor(source);
    }
  }
}

/// Moves the end of the selection of columns.
class const MoveColumnSelectionCommand._(
  super.id,
  final CursorMoveDirection _direction, {
  final bool _isPaged = false,
}) extends SimpleEditorCommand {
  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    final columns = ColumnSelection(viewModel.cursorConfig, viewModel);
    final previous = viewModel.cursorColumnSelectData;
    viewModel.selectColumns(source, switch (_direction) {
      .left => columns.columnSelectLeft(previous),
      .right => columns.columnSelectRight(previous),
      .up => columns.columnSelectUp(previous, isPaged: _isPaged),
      _ => columns.columnSelectDown(previous, isPaged: _isPaged),
    });
  }
}

/// Where the mouse is while it selects columns.
class const ColumnSelectArguments({
  required final Position position,

  /// [position] in the view.
  required final Position viewPosition,

  /// The column in the view under the mouse, which can be behind the end of
  /// the line. The first is 1.
  required final int mouseColumn,

  /// Whether it goes on with the selection that is there. A new one starts at
  /// the mouse.
  final bool continues = false,
});

/// Selects columns with the mouse.
class const ColumnSelectCommand._(super.id)
    extends EditorCommand<ColumnSelectArguments> {
  @override
  ({ColumnSelectArguments arguments})? parseArguments(Object? json) {
    if (json
        case {
          'position': final Object position,
          'viewPosition': final Object viewPosition,
          'mouseColumn': final num mouseColumn,
        }
        when mouseColumn.isFinite) {
      final parsed = _parsePosition(position);
      final parsedView = _parsePosition(viewPosition);
      if (parsed != null && parsedView != null) {
        return (
          arguments: ColumnSelectArguments(
            position: parsed,
            viewPosition: parsedView,
            mouseColumn: mouseColumn.toInt(),
            continues: isTruthy(json['doColumnSelect']),
          ),
        );
      }
    }
    return null;
  }

  @override
  void run(
    ICommandEditor editor,
    ColumnSelectArguments arguments,
    String source,
  ) {
    final viewModel = editor.viewModel;
    final lineNumber = viewModel.coordinatesConverter
        .validateViewPosition(
          arguments.viewPosition,
          viewModel.model.validatePosition(arguments.position),
        )
        .lineNumber;
    final visibleColumn = arguments.mouseColumn - 1;
    final previous = arguments.continues
        ? viewModel.cursorColumnSelectData
        : null;
    viewModel.selectColumns(
      source,
      ColumnSelection(viewModel.cursorConfig, viewModel).columnSelect(
        fromLineNumber: previous?.fromViewLineNumber ?? lineNumber,
        fromVisibleColumn: previous?.fromViewVisualColumn ?? visibleColumn,
        toLineNumber: lineNumber,
        toVisibleColumn: visibleColumn,
      ),
    );
  }
}

// The commands of the mouse.

/// A place in the text.
class const MoveToArguments({
  required final Position position,

  /// [position] in the view, where more than one place can stand for it. Null
  /// lets the view choose.
  final Position? viewPosition,

  /// Whether to scroll to the cursor afterwards.
  final bool reveals = true,
}) {
  static MoveToArguments? _parse(Object? json) => switch (json) {
    {'position': final Object position} => switch (_parsePosition(position)) {
      null => null,
      final parsed => MoveToArguments(
        position: parsed,
        viewPosition: _parsePosition(json['viewPosition']),
        reveals: json['revealType'] != _revealNone,
      ),
    },
    _ => null,
  };

  /// `NavigationCommandRevealType.None` upstream.
  static const _revealNone = 2;

  /// Finds the state of [cursor] after a move to this place.
  PartialCursorState _apply(
    CursorMoveCommands commands,
    CursorState cursor,
    SelectionStartKind kind, {
    required bool inSelectionMode,
  }) => switch (kind) {
    .simple => commands.moveTo(
      cursor,
      position,
      inSelectionMode: inSelectionMode,
      viewPosition: viewPosition,
    ),
    .word => commands.word(cursor, position, inSelectionMode: inSelectionMode),
    .line => commands.line(
      cursor,
      position,
      inSelectionMode: inSelectionMode,
      viewPosition: viewPosition,
    ),
  };
}

/// Puts the primary cursor at a place, or selects the word or the line there.
/// The other cursors are gone.
class const MoveToCommand._(
  super.id,
  final SelectionStartKind _kind, {
  final bool _inSelectionMode = false,
}) extends EditorCommand<MoveToArguments> {
  @override
  ({MoveToArguments arguments})? parseArguments(Object? json) =>
      switch (MoveToArguments._parse(json)) {
        null => null,
        final arguments => (arguments: arguments),
      };

  @override
  void run(ICommandEditor editor, MoveToArguments arguments, String source) {
    final viewModel = editor.viewModel;
    final hasChanged = viewModel.moveCursors(source, [
      arguments._apply(
        CursorMoveCommands(viewModel),
        viewModel.primaryCursorState,
        _kind,
        inSelectionMode: _inSelectionMode,
      ),
    ]);
    // A click on a word or a line shows it also when it was selected before.
    if (arguments.reveals && (hasChanged || _kind != .simple)) {
      viewModel.revealAllCursors(
        source,
        // The end of a line can be far away.
        horizontally: _kind != .line,
        minimally: true,
      );
    }
  }
}

/// Like [MoveToCommand] for the cursor that was added last. The others stay.
class const MoveLastCursorToCommand._(
  super.id,
  final SelectionStartKind _kind, {

  /// Null is whether the cursor has a selection.
  final bool? _inSelectionMode,
}) extends EditorCommand<MoveToArguments> {
  @override
  ({MoveToArguments arguments})? parseArguments(Object? json) =>
      switch (MoveToArguments._parse(json)) {
        null => null,
        final arguments => (arguments: arguments),
      };

  @override
  void run(ICommandEditor editor, MoveToArguments arguments, String source) {
    final viewModel = editor.viewModel;
    final index = viewModel.lastAddedCursorIndex;
    final states = <PartialCursorState>[...viewModel.cursorStates];
    final last = viewModel.cursorStates[index];
    states[index] = arguments._apply(
      CursorMoveCommands(viewModel),
      last,
      _kind,
      inSelectionMode: _inSelectionMode ?? last.modelState.hasSelection,
    );
    viewModel.moveCursors(source, states);
  }
}

/// Where to add a cursor.
class const CreateCursorArguments({
  required super.position,
  super.viewPosition,

  /// Whether the cursor selects the line.
  final bool wholeLine = false,
}) extends MoveToArguments;

/// Adds a cursor, or takes away the one that is there.
class const CreateCursorCommand._(super.id)
    extends EditorCommand<CreateCursorArguments> {
  @override
  ({CreateCursorArguments arguments})? parseArguments(Object? json) =>
      switch (MoveToArguments._parse(json)) {
        null => null,
        MoveToArguments(:final position, :final viewPosition) => (
          arguments: CreateCursorArguments(
            position: position,
            viewPosition: viewPosition,
            wholeLine: json is Map && isTruthy(json['wholeLine']),
          ),
        ),
      };

  @override
  void run(
    ICommandEditor editor,
    CreateCursorArguments arguments,
    String source,
  ) {
    final viewModel = editor.viewModel;
    final added = arguments._apply(
      CursorMoveCommands(viewModel),
      viewModel.primaryCursorState,
      arguments.wholeLine ? .line : .simple,
      inSelectionMode: false,
    );
    final states = <PartialCursorState>[...viewModel.cursorStates];
    final existing = states.length > 1
        ? viewModel.cursorStates.indexWhere(
            (state) => switch (added) {
              PartialModelCursorState(:final modelState) =>
                state.modelState.selection.containsPosition(
                  modelState.position,
                ),
              CursorState(:final viewState) ||
              PartialViewCursorState(:final viewState) =>
                state.viewState.selection.containsPosition(viewState.position),
            },
          )
        : -1;
    if (existing == -1) {
      states.add(added);
    } else {
      states.removeAt(existing);
    }
    viewModel.moveCursors(source, states);
  }
}

/// Puts one selection in the place of all cursors.
class const SetSelectionCommand._(super.id) extends EditorCommand<Selection> {
  @override
  ({Selection arguments})? parseArguments(Object? json) => switch (json) {
    {
      'selection': {
        'selectionStartLineNumber': final num selectionStartLineNumber,
        'selectionStartColumn': final num selectionStartColumn,
        'positionLineNumber': final num positionLineNumber,
        'positionColumn': final num positionColumn,
      },
    }
        when [
          selectionStartLineNumber,
          selectionStartColumn,
          positionLineNumber,
          positionColumn,
        ].every((value) => value.isFinite) =>
      (
        arguments: Selection(
          selectionStartLineNumber.toInt(),
          selectionStartColumn.toInt(),
          positionLineNumber.toInt(),
          positionColumn.toInt(),
        ),
      ),
    _ => null,
  };

  @override
  void run(ICommandEditor editor, Selection arguments, String source) => editor
      .viewModel
      .moveCursors(source, [PartialModelCursorState.fromSelection(arguments)]);
}

// The rest.

/// Leaves only the primary cursor, without its selection.
class const CancelSelectionCommand._(super.id) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      editor.viewModel.selections.any((selection) => !selection.isEmpty);

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    viewModel.moveAndRevealCursors(source, [
      CursorMoveCommands(viewModel)
          .cancelSelection(viewModel.primaryCursorState),
    ]);
  }
}

/// Leaves only the primary cursor, with its selection.
class const RemoveSecondaryCursorsCommand._(super.id)
    extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      editor.viewModel.selections.length > 1;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    viewModel.moveAndRevealCursors(source, [viewModel.primaryCursorState]);
    editor.announce(
      _kNls.localize('removedCursor', 'Removed secondary cursors'),
    );
  }
}

/// Selects the whole text. It does not scroll.
class const SelectAllCommand._(super.id) extends SimpleEditorCommand {
  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    viewModel.moveCursors(kKeyboardSource, [
      CursorMoveCommands(viewModel).selectAll(),
    ]);
  }
}

// The commands that scroll.

/// How far to scroll up or down.
enum EditorScrollUnit {
  /// Lines of the text, each with all that is wrapped of it.
  line,

  /// Lines of the view.
  wrappedLine,
  page,
  halfPage,
}

/// Which way to scroll, and how far.
sealed class const EditorScrollArguments() {
  /// Down, or up if [count] is negative. With [revealsCursor] the primary cursor
  /// comes along when it would go out of sight, and with [select] it selects.
  const factory vertically(
    int count, {
    EditorScrollUnit by,
    bool revealsCursor,
    bool select,
  }) = _ScrollByLines;

  /// To the first line, with the cursor as in [EditorScrollArguments.vertically].
  const factory toStart({bool revealsCursor, bool select}) =
      _ScrollToEdge.start;

  /// To the last page of the view.
  const factory toEnd({bool revealsCursor, bool select}) = _ScrollToEdge.end;

  /// To the right, or to the left if [columns] is negative.
  const factory horizontally(int columns) = _ScrollHorizontally;
}

sealed class const _ScrollVertically({
  final bool revealsCursor = false,
  final bool select = false,
}) extends EditorScrollArguments;

class const _ScrollByLines(
  final int count, {
  final EditorScrollUnit by = .wrappedLine,
  super.revealsCursor,
  super.select,
}) extends _ScrollVertically;

class _ScrollToEdge extends _ScrollVertically {
  const new start({super.revealsCursor, super.select}) : isEnd = false;
  const new end({super.revealsCursor, super.select}) : isEnd = true;

  final bool isEnd;
}

class const _ScrollHorizontally(final int columns)
    extends EditorScrollArguments;

extension on ICursorViewModel {
  void scroll(EditorScrollArguments arguments, String source) {
    switch (arguments) {
      case _ScrollHorizontally(:final columns):
        viewLayout.setScrollPosition(
          .smooth,
          scrollLeft:
              viewLayout.currentScrollLeft +
              columns * cursorConfig.typicalHalfwidthCharacterWidth,
        );
      case _ScrollVertically(:final revealsCursor, :final select):
        final scrollTop = _scrollTopAfter(arguments);
        if (revealsCursor) {
          setCursorStates(source, .explicit, [
            CursorMoveCommands(this).findPositionInViewportIfOutside(
              primaryCursorState,
              getViewRangeWithCursorPadding(
                getCompletelyVisibleViewRangeAtScrollTop(scrollTop),
              ),
              inSelectionMode: select,
            ),
          ]);
        }
        viewLayout.setScrollPosition(.smooth, scrollTop: scrollTop);
    }
  }

  double _scrollTopAfter(_ScrollVertically arguments) {
    final pageSize = cursorConfig.pageSize;
    final int count;
    final EditorScrollUnit by;
    switch (arguments) {
      case _ScrollToEdge(isEnd: false):
        // Above the view zones over the first line, as line 0.
        return viewLayout.getVerticalOffsetForLineNumber(0).toDouble();
      case _ScrollToEdge():
        return viewLayout
            .getVerticalOffsetForLineNumber(lineCount - pageSize)
            .toDouble();
      case final _ScrollByLines lines:
        _ScrollByLines(:count, :by) = lines;
    }
    final int lines;
    switch (by) {
      case .line:
        final first = coordinatesConverter
            .convertViewRangeToModelRange(
              // While the view still scrolls, from where it will be.
              getCompletelyVisibleViewRangeAtScrollTop(
                viewLayout.futureViewport.top,
              ),
            )
            .startLineNumber;
        return viewLayout
            .getVerticalOffsetForLineNumber(
              coordinatesConverter
                  .convertModelPositionToViewPosition(
                    Position((first + count).clamp(1, model.lineCount), 1),
                  )
                  .lineNumber,
            )
            .toDouble();
      case .page:
        lines = pageSize * count;
      case .halfPage:
        lines = (pageSize + 1) ~/ 2 * count;
      case .wrappedLine:
        lines = count;
    }
    return viewLayout.currentScrollTop +
        lines.toDouble() * cursorConfig.lineHeight;
  }
}

/// Scrolls always in the same way.
class const ScrollCommand._(super.id, final EditorScrollArguments _arguments)
    extends SimpleEditorCommand {
  @override
  void run(ICommandEditor editor, void arguments, String source) =>
      editor.viewModel.scroll(_arguments, source);
}

/// Scrolls as the arguments say, for the settings of the user and for programs
/// such as an emulation of Vim. The settings write them as
/// `{"to": "down", "by": "page", "value": 2, "revealCursor": true}`.
class const EditorScrollCommand._(super.id)
    extends EditorCommand<EditorScrollArguments> {
  static final _units = EditorScrollUnit.values.asNameMap();

  /// Upstream does nothing for a direction that it does not know or that does
  /// not go with the unit, and throws for a wrong type. A unit that it does not
  /// know is a line of the view, also here.
  @override
  ({EditorScrollArguments arguments})? parseArguments(Object? json) {
    if (json is! Map<Object?, Object?>) return null;
    final by = json['by'];
    final value = json['value'];
    final revealsCursor = json['revealCursor'];
    if (by is! String? ||
        value is! num? ||
        value != null && !value.isFinite ||
        revealsCursor is! bool?) {
      return null;
    }
    final count = value == null || value == 0
        ? 1
        : value.clamp(-kMaxSafeSmallInteger, kMaxSafeSmallInteger).floor();
    final inColumns = by == 'column';
    switch (json['to']) {
      case 'left' || 'right' when inColumns:
        return (
          arguments: .horizontally(json['to'] == 'left' ? -count : count),
        );
      case 'up' || 'down' when !inColumns:
        final isUp = json['to'] == 'up';
        final reveals = revealsCursor ?? false;
        final select = isTruthy(json['select']);
        return (
          arguments: switch (by) {
            // The number means nothing for these.
            'editor' when isUp => .toStart(
              revealsCursor: reveals,
              select: select,
            ),
            'editor' => .toEnd(revealsCursor: reveals, select: select),
            _ => .vertically(
              isUp ? -count : count,
              by: _units[by] ?? .wrappedLine,
              revealsCursor: reveals,
              select: select,
            ),
          },
        );
      default:
        return null;
    }
  }

  @override
  void run(
    ICommandEditor editor,
    EditorScrollArguments arguments,
    String source,
  ) => editor.viewModel.scroll(arguments, source);
}

/// A line of the text and where in the view it comes to stand.
typedef RevealLineArguments = ({int lineNumber, VerticalRevealType at});

/// Scrolls to a line. The settings count from 0, as in
/// `{"lineNumber": 41, "at": "center"}`.
class const RevealLineCommand._(super.id)
    extends EditorCommand<RevealLineArguments> {
  static final _number = RegExp(r'^\s*[+-]?\d+');

  /// Upstream throws for a number or a place of a wrong type, and takes a place
  /// that it does not know for none, also here.
  @override
  ({RevealLineArguments arguments})? parseArguments(Object? json) {
    if (json is! Map<Object?, Object?>) return null;
    final at = json['at'];
    final lineNumber = switch (json['lineNumber']) {
      final num number when number.isFinite => number,
      // It may have something behind it.
      final String text => num.tryParse(_number.stringMatch(text) ?? ''),
      _ => null,
    };
    if (lineNumber == null || at is! String?) return null;
    return (
      arguments: (
        lineNumber:
            lineNumber
                .clamp(-kMaxSafeSmallInteger, kMaxSafeSmallInteger)
                .toInt() +
            1,
        at: switch (at) {
          'top' => .top,
          'center' => .center,
          'bottom' => .bottom,
          _ => .simple,
        },
      ),
    );
  }

  /// A line that is not there stands for the first or the last one.
  @override
  void run(
    ICommandEditor editor,
    RevealLineArguments arguments,
    String source,
  ) {
    final ICursorViewModel(:model, :coordinatesConverter) = editor.viewModel;
    final lineNumber = arguments.lineNumber.clamp(1, model.lineCount);
    editor.viewModel.revealRange(
      source,
      coordinatesConverter.convertModelRangeToViewRange(
        Range(lineNumber, 1, lineNumber, model.getLineMaxColumn(lineNumber)),
      ),
      verticalType: arguments.at,
      horizontally: false,
    );
  }
}

/// The commands that move the cursors, select and scroll.
abstract final class CoreNavigationCommands {
  static const moveTo = MoveToCommand._('_moveTo', .simple);
  static const moveToSelect = MoveToCommand._(
    '_moveToSelect',
    .simple,
    inSelectionMode: true,
  );
  static const columnSelect = ColumnSelectCommand._('columnSelect');
  static const cursorColumnSelectLeft = MoveColumnSelectionCommand._(
    'cursorColumnSelectLeft',
    .left,
  );
  static const cursorColumnSelectRight = MoveColumnSelectionCommand._(
    'cursorColumnSelectRight',
    .right,
  );
  static const cursorColumnSelectUp = MoveColumnSelectionCommand._(
    'cursorColumnSelectUp',
    .up,
  );
  static const cursorColumnSelectPageUp = MoveColumnSelectionCommand._(
    'cursorColumnSelectPageUp',
    .up,
    isPaged: true,
  );
  static const cursorColumnSelectDown = MoveColumnSelectionCommand._(
    'cursorColumnSelectDown',
    .down,
  );
  static const cursorColumnSelectPageDown = MoveColumnSelectionCommand._(
    'cursorColumnSelectPageDown',
    .down,
    isPaged: true,
  );
  static const cursorMove = CursorMoveCommand._('cursorMove');
  static const cursorLeft = MoveByOneCommand._('cursorLeft', .new(to: .left));
  static const cursorLeftSelect = MoveByOneCommand._(
    'cursorLeftSelect',
    .new(to: .left, select: true),
  );
  static const cursorRight = MoveByOneCommand._(
    'cursorRight',
    .new(to: .right),
  );
  static const cursorRightSelect = MoveByOneCommand._(
    'cursorRightSelect',
    .new(to: .right, select: true),
  );
  static const cursorUp = MoveByOneCommand._(
    'cursorUp',
    .new(to: .up, by: .wrappedLine),
  );
  static const cursorUpSelect = MoveByOneCommand._(
    'cursorUpSelect',
    .new(to: .up, by: .wrappedLine, select: true),
  );
  static const cursorPageUp = MoveByPageCommand._('cursorPageUp', .up);
  static const cursorPageUpSelect = MoveByPageCommand._(
    'cursorPageUpSelect',
    .up,
    inSelectionMode: true,
  );
  static const cursorDown = MoveByOneCommand._(
    'cursorDown',
    .new(to: .down, by: .wrappedLine),
  );
  static const cursorDownSelect = MoveByOneCommand._(
    'cursorDownSelect',
    .new(to: .down, by: .wrappedLine, select: true),
  );
  static const cursorPageDown = MoveByPageCommand._('cursorPageDown', .down);
  static const cursorPageDownSelect = MoveByPageCommand._(
    'cursorPageDownSelect',
    .down,
    inSelectionMode: true,
  );
  static const createCursor = CreateCursorCommand._('createCursor');
  static const lastCursorMoveToSelect = MoveLastCursorToCommand._(
    '_lastCursorMoveToSelect',
    .simple,
    inSelectionMode: true,
  );
  static const cursorHome = MoveEachCursorCommand._(
    'cursorHome',
    MoveEachCursorCommand._home,
  );
  static const cursorHomeSelect = MoveEachCursorCommand._(
    'cursorHomeSelect',
    MoveEachCursorCommand._home,
    inSelectionMode: true,
  );
  static const cursorLineStart = MoveEachCursorCommand._(
    'cursorLineStart',
    MoveEachCursorCommand._lineStart,
  );
  static const cursorLineStartSelect = MoveEachCursorCommand._(
    'cursorLineStartSelect',
    MoveEachCursorCommand._lineStart,
    inSelectionMode: true,
  );
  static const cursorEnd = MoveToEndCommand._('cursorEnd');
  static const cursorEndSelect = MoveToEndCommand._(
    'cursorEndSelect',
    inSelectionMode: true,
  );
  static const cursorLineEnd = MoveEachCursorCommand._(
    'cursorLineEnd',
    MoveEachCursorCommand._lineEnd,
  );
  static const cursorLineEndSelect = MoveEachCursorCommand._(
    'cursorLineEndSelect',
    MoveEachCursorCommand._lineEnd,
    inSelectionMode: true,
  );
  static const cursorTop = MoveEachCursorCommand._(
    'cursorTop',
    MoveEachCursorCommand._top,
  );
  static const cursorTopSelect = MoveEachCursorCommand._(
    'cursorTopSelect',
    MoveEachCursorCommand._top,
    inSelectionMode: true,
  );
  static const cursorBottom = MoveEachCursorCommand._(
    'cursorBottom',
    MoveEachCursorCommand._bottom,
  );
  static const cursorBottomSelect = MoveEachCursorCommand._(
    'cursorBottomSelect',
    MoveEachCursorCommand._bottom,
    inSelectionMode: true,
  );
  static const wordSelect = MoveToCommand._('_wordSelect', .word);
  static const wordSelectDrag = MoveToCommand._(
    '_wordSelectDrag',
    .word,
    inSelectionMode: true,
  );
  static const lastCursorWordSelect = MoveLastCursorToCommand._(
    'lastCursorWordSelect',
    .word,
  );
  static const lineSelect = MoveToCommand._('_lineSelect', .line);
  static const lineSelectDrag = MoveToCommand._(
    '_lineSelectDrag',
    .line,
    inSelectionMode: true,
  );
  static const lastCursorLineSelect = MoveLastCursorToCommand._(
    'lastCursorLineSelect',
    .line,
    inSelectionMode: false,
  );
  static const lastCursorLineSelectDrag = MoveLastCursorToCommand._(
    'lastCursorLineSelectDrag',
    .line,
    inSelectionMode: true,
  );
  static const editorScroll = EditorScrollCommand._('editorScroll');
  static const scrollLineUp = ScrollCommand._('scrollLineUp', .vertically(-1));
  static const scrollPageUp = ScrollCommand._(
    'scrollPageUp',
    .vertically(-1, by: .page),
  );
  static const scrollEditorTop = ScrollCommand._('scrollEditorTop', .toStart());
  static const scrollLineDown = ScrollCommand._(
    'scrollLineDown',
    .vertically(1),
  );
  static const scrollPageDown = ScrollCommand._(
    'scrollPageDown',
    .vertically(1, by: .page),
  );
  static const scrollEditorBottom = ScrollCommand._(
    'scrollEditorBottom',
    .toEnd(),
  );
  static const scrollLeft = ScrollCommand._('scrollLeft', .horizontally(-2));
  static const scrollRight = ScrollCommand._('scrollRight', .horizontally(2));
  static const revealLine = RevealLineCommand._('revealLine');
  static const cancelSelection = CancelSelectionCommand._('cancelSelection');
  static const removeSecondaryCursors = RemoveSecondaryCursorsCommand._(
    'removeSecondaryCursors',
  );
  static const selectAll = SelectAllCommand._('editor.action.selectAll');
  static const setSelection = SetSelectionCommand._('setSelection');

  static const List<EditorCommand<Object?>> all = [
    moveTo,
    moveToSelect,
    columnSelect,
    cursorColumnSelectLeft,
    cursorColumnSelectRight,
    cursorColumnSelectUp,
    cursorColumnSelectPageUp,
    cursorColumnSelectDown,
    cursorColumnSelectPageDown,
    cursorMove,
    cursorLeft,
    cursorLeftSelect,
    cursorRight,
    cursorRightSelect,
    cursorUp,
    cursorUpSelect,
    cursorPageUp,
    cursorPageUpSelect,
    cursorDown,
    cursorDownSelect,
    cursorPageDown,
    cursorPageDownSelect,
    createCursor,
    lastCursorMoveToSelect,
    cursorHome,
    cursorHomeSelect,
    cursorLineStart,
    cursorLineStartSelect,
    cursorEnd,
    cursorEndSelect,
    cursorLineEnd,
    cursorLineEndSelect,
    cursorTop,
    cursorTopSelect,
    cursorBottom,
    cursorBottomSelect,
    editorScroll,
    scrollLineUp,
    scrollPageUp,
    scrollEditorTop,
    scrollLineDown,
    scrollPageDown,
    scrollEditorBottom,
    scrollLeft,
    scrollRight,
    wordSelect,
    wordSelectDrag,
    lastCursorWordSelect,
    lineSelect,
    lineSelectDrag,
    lastCursorLineSelect,
    lastCursorLineSelectDrag,
    cancelSelection,
    removeSecondaryCursors,
    revealLine,
    selectAll,
    setSelection,
  ];

  static bool _selectsColumns(ICommandEditor editor) =>
      editor.viewModel.getEditorOption(.columnSelection);

  static const keyBindings = [
    KeyBinding(
      cursorColumnSelectLeft,
      [.new(.leftArrow, ctrlCmd: true, shift: true, alt: true)],
      linux: [],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorColumnSelectRight,
      [.new(.rightArrow, ctrlCmd: true, shift: true, alt: true)],
      linux: [],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorColumnSelectUp,
      [.new(.upArrow, ctrlCmd: true, shift: true, alt: true)],
      linux: [],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorColumnSelectPageUp,
      [.new(.pageUp, ctrlCmd: true, shift: true, alt: true)],
      linux: [],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorColumnSelectDown,
      [.new(.downArrow, ctrlCmd: true, shift: true, alt: true)],
      linux: [],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorColumnSelectPageDown,
      [.new(.pageDown, ctrlCmd: true, shift: true, alt: true)],
      linux: [],
      weight: KeyBindingWeight.editorCore,
    ),
    // With the option columnSelection these come before the usual selection.
    KeyBinding(
      cursorColumnSelectLeft,
      [.new(.leftArrow, shift: true)],
      weight: KeyBindingWeight.editorCore + 1,
      when: _selectsColumns,
    ),
    KeyBinding(
      cursorColumnSelectRight,
      [.new(.rightArrow, shift: true)],
      weight: KeyBindingWeight.editorCore + 1,
      when: _selectsColumns,
    ),
    KeyBinding(
      cursorColumnSelectUp,
      [.new(.upArrow, shift: true)],
      weight: KeyBindingWeight.editorCore + 1,
      when: _selectsColumns,
    ),
    KeyBinding(
      cursorColumnSelectPageUp,
      [.new(.pageUp, shift: true)],
      weight: KeyBindingWeight.editorCore + 1,
      when: _selectsColumns,
    ),
    KeyBinding(
      cursorColumnSelectDown,
      [.new(.downArrow, shift: true)],
      weight: KeyBindingWeight.editorCore + 1,
      when: _selectsColumns,
    ),
    KeyBinding(
      cursorColumnSelectPageDown,
      [.new(.pageDown, shift: true)],
      weight: KeyBindingWeight.editorCore + 1,
      when: _selectsColumns,
    ),
    KeyBinding(
      cursorLeft,
      [.new(.leftArrow)],
      mac: [.new(.leftArrow), .new(.keyB, winCtrl: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(cursorLeftSelect, [
      .new(.leftArrow, shift: true),
    ], weight: KeyBindingWeight.editorCore),
    KeyBinding(
      cursorRight,
      [.new(.rightArrow)],
      mac: [.new(.rightArrow), .new(.keyF, winCtrl: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(cursorRightSelect, [
      .new(.rightArrow, shift: true),
    ], weight: KeyBindingWeight.editorCore),
    KeyBinding(
      cursorUp,
      [.new(.upArrow)],
      mac: [.new(.upArrow), .new(.keyP, winCtrl: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorUpSelect,
      [.new(.upArrow, shift: true), .new(.upArrow, ctrlCmd: true, shift: true)],
      mac: [.new(.upArrow, shift: true)],
      linux: [.new(.upArrow, shift: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(cursorPageUp, [
      .new(.pageUp),
    ], weight: KeyBindingWeight.editorCore),
    KeyBinding(cursorPageUpSelect, [
      .new(.pageUp, shift: true),
    ], weight: KeyBindingWeight.editorCore),
    KeyBinding(
      cursorDown,
      [.new(.downArrow)],
      mac: [.new(.downArrow), .new(.keyN, winCtrl: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorDownSelect,
      [
        .new(.downArrow, shift: true),
        .new(.downArrow, ctrlCmd: true, shift: true),
      ],
      mac: [.new(.downArrow, shift: true)],
      linux: [.new(.downArrow, shift: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(cursorPageDown, [
      .new(.pageDown),
    ], weight: KeyBindingWeight.editorCore),
    KeyBinding(cursorPageDownSelect, [
      .new(.pageDown, shift: true),
    ], weight: KeyBindingWeight.editorCore),
    KeyBinding(
      cursorHome,
      [.new(.home)],
      mac: [.new(.home), .new(.leftArrow, ctrlCmd: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorHomeSelect,
      [.new(.home, shift: true)],
      mac: [
        .new(.home, shift: true),
        .new(.leftArrow, ctrlCmd: true, shift: true),
      ],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorLineStart,
      [],
      mac: [.new(.keyA, winCtrl: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorLineStartSelect,
      [],
      mac: [.new(.keyA, winCtrl: true, shift: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorEnd,
      [.new(.end)],
      mac: [.new(.end), .new(.rightArrow, ctrlCmd: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorEndSelect,
      [.new(.end, shift: true)],
      mac: [
        .new(.end, shift: true),
        .new(.rightArrow, ctrlCmd: true, shift: true),
      ],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorLineEnd,
      [],
      mac: [.new(.keyE, winCtrl: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorLineEndSelect,
      [],
      mac: [.new(.keyE, winCtrl: true, shift: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorTop,
      [.new(.home, ctrlCmd: true)],
      mac: [.new(.upArrow, ctrlCmd: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorTopSelect,
      [.new(.home, ctrlCmd: true, shift: true)],
      mac: [.new(.upArrow, ctrlCmd: true, shift: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorBottom,
      [.new(.end, ctrlCmd: true)],
      mac: [.new(.downArrow, ctrlCmd: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      cursorBottomSelect,
      [.new(.end, ctrlCmd: true, shift: true)],
      mac: [.new(.downArrow, ctrlCmd: true, shift: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      scrollLineUp,
      [.new(.upArrow, ctrlCmd: true)],
      mac: [.new(.pageUp, winCtrl: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      scrollPageUp,
      [.new(.pageUp, alt: true)],
      mac: [.new(.pageUp, ctrlCmd: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      scrollLineDown,
      [.new(.downArrow, ctrlCmd: true)],
      mac: [.new(.pageDown, winCtrl: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      scrollPageDown,
      [.new(.pageDown, alt: true)],
      mac: [.new(.pageDown, ctrlCmd: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(cancelSelection, [
      .new(.escape),
      .new(.escape, shift: true),
    ], weight: KeyBindingWeight.editorCore),
    // First the other cursors, with the next Escape the selection.
    KeyBinding(removeSecondaryCursors, [
      .new(.escape),
      .new(.escape, shift: true),
    ], weight: KeyBindingWeight.editorCore + 1),
    KeyBinding(selectAll, [
      .new(.keyA, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorCore),
  ];
}

// Edits.

/// Runs one command for each cursor, which types something.
class const TypeCommand._(
  super.id,
  final List<ICommand> Function(
    CursorConfiguration config,
    ITextModel model,
    List<Selection> selections,
  )
  _getCommands, {

  /// Whether what is typed afterwards is a step of its own to undo.
  final bool _endsUndoStep = false,
}) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !editor.viewModel.cursorConfig.readOnly;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    editor
      ..pushUndoStop()
      ..executeCommands(
        id,
        _getCommands(
          viewModel.cursorConfig,
          viewModel.model,
          viewModel.selections,
        ),
      );
    if (_endsUndoStep) editor.pushUndoStop();
  }
}

/// Deletes what is before or after each cursor, or what it selects.
class const DeleteCommand._(super.id, {required final bool _isLeft})
    extends SimpleEditorCommand {
  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    final operations = DeleteOperations(
      viewModel.cursorConfig,
      viewModel.model,
    );
    final (:shouldPushStackElementBefore, :commands) = _isLeft
        ? operations.deleteLeft(
            viewModel.prevEditOperationType,
            viewModel.selections,
            viewModel.cursorAutoClosedCharacters,
          )
        : operations.deleteRight(
            viewModel.prevEditOperationType,
            viewModel.selections,
          );
    if (shouldPushStackElementBefore) editor.pushUndoStop();
    editor.executeCommands(id, commands);
    viewModel.prevEditOperationType = _isLeft ? .deletingLeft : .deletingRight;
  }
}

/// Takes back the last step, or makes it again. It does nothing if the editor
/// is read-only.
class const UndoCommand._(super.id, {required final bool _isRedo})
    extends SimpleEditorCommand {
  @override
  FutureOr<void> run(ICommandEditor editor, void arguments, String source) {
    final ICursorViewModel(:cursorConfig, :model) = editor.viewModel;
    if (cursorConfig.readOnly) return null;
    return _isRedo ? model.redo() : model.undo();
  }
}

/// The commands that change the text and are part of every editor.
abstract final class CoreEditingCommands {
  static const lineBreakInsert = TypeCommand._(
    'lineBreakInsert',
    _insertLineBreak,
  );
  static const outdent = TypeCommand._('outdent', _outdent, endsUndoStep: true);
  static const tab = TypeCommand._('tab', _tab, endsUndoStep: true);
  static const deleteLeft = DeleteCommand._('deleteLeft', isLeft: true);
  static const deleteRight = DeleteCommand._('deleteRight', isLeft: false);
  static const undo = UndoCommand._('undo', isRedo: false);
  static const redo = UndoCommand._('redo', isRedo: true);

  static const List<EditorCommand<Object?>> all = [
    lineBreakInsert,
    outdent,
    tab,
    deleteLeft,
    deleteRight,
    undo,
    redo,
  ];

  static List<ICommand> _insertLineBreak(
    CursorConfiguration config,
    ITextModel model,
    List<Selection> selections,
  ) => EnterOperation(config, model).insertLineBreak(selections);

  static List<ICommand> _outdent(
    CursorConfiguration config,
    ITextModel model,
    List<Selection> selections,
  ) => TypeOperations(config, model).outdent(selections);

  static List<ICommand> _tab(
    CursorConfiguration config,
    ITextModel model,
    List<Selection> selections,
  ) => TypeOperations(config, model).tab(selections);

  static bool _typesTab(ICommandEditor editor) =>
      !editor.viewModel.getEditorOption(.tabFocusMode);

  static const keyBindings = [
    KeyBinding(
      lineBreakInsert,
      [],
      mac: [.new(.keyO, winCtrl: true)],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      outdent,
      [.new(.tab, shift: true)],
      weight: KeyBindingWeight.editorCore,
      when: _typesTab,
    ),
    KeyBinding(
      tab,
      [.new(.tab)],
      weight: KeyBindingWeight.editorCore,
      when: _typesTab,
    ),
    KeyBinding(
      deleteLeft,
      [.new(.backspace), .new(.backspace, shift: true)],
      mac: [
        .new(.backspace),
        .new(.backspace, shift: true),
        .new(.keyH, winCtrl: true),
        .new(.backspace, winCtrl: true),
      ],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(
      deleteRight,
      [.new(.delete)],
      mac: [
        .new(.delete),
        .new(.keyD, winCtrl: true),
        .new(.delete, winCtrl: true),
      ],
      weight: KeyBindingWeight.editorCore,
    ),
    KeyBinding(undo, [
      .new(.keyZ, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorCore),
    KeyBinding(
      redo,
      [.new(.keyY, ctrlCmd: true), .new(.keyZ, ctrlCmd: true, shift: true)],
      mac: [.new(.keyZ, ctrlCmd: true, shift: true)],
      weight: KeyBindingWeight.editorCore,
    ),
  ];
}
