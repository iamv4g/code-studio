/// Commands that the Dart VM mixed up when the base called them on `this`, see
/// `port/notes/vm.md`. A program of its own, as
/// the compiler has to see few classes.
library;

import 'package:donaco/src/editor/browser/editor_extensions.dart';
import 'package:donaco/src/editor/common/view_model.dart';

class _ViewModel() implements ICursorViewModel {
  @override
  bool get isDisposed => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Editor() implements ICommandEditor {
  @override
  final ICursorViewModel viewModel = _ViewModel();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _ran = '';

// ---- Two share the `execute` of the base, the one between has its own.

class _First() extends SimpleEditorCommand {
  this : super('first');

  @override
  @pragma('vm:never-inline')
  void run(ICommandEditor editor, void arguments, String source) =>
      _ran = 'first';
}

class _Between() extends SimpleEditorCommand {
  this : super('between');

  @override
  CommandExecution execute(
    ICommandEditor editor, [
    void arguments,
    String source = 'between',
  ]) => super.execute(editor, null, source);

  @override
  @pragma('vm:never-inline')
  void run(ICommandEditor editor, void arguments, String source) =>
      _ran = 'between';
}

class _Last() extends SimpleEditorCommand {
  this : super('last');

  @override
  @pragma('vm:never-inline')
  void run(ICommandEditor editor, void arguments, String source) =>
      _ran = 'last';
}

// ---- The same with `run`.

abstract class _Counting(super.id) extends EditorCommand<int> {
  @override
  ({int arguments}) parseArguments(Object? json) => (arguments: json! as int);

  // The fault shows when the compiler writes both of these into the caller.
  @override
  @pragma('vm:prefer-inline')
  void run(ICommandEditor editor, int arguments, String source) =>
      _start(arguments);

  @pragma('vm:prefer-inline')
  void _start(int turn) => work(turn);

  void work(int turn);
}

class _CountsFirst() extends _Counting {
  this : super('counts first');

  @override
  @pragma('vm:never-inline')
  void work(int turn) => _ran = 'counts first';
}

class _CountsBetween() extends _Counting {
  this : super('counts between');

  @override
  @pragma('vm:prefer-inline')
  void run(ICommandEditor editor, int arguments, String source) {
    if (arguments >= 0) work(arguments);
  }

  @override
  @pragma('vm:never-inline')
  void work(int turn) => _ran = 'counts between';
}

class _CountsLast() extends _Counting {
  this : super('counts last');

  @override
  @pragma('vm:never-inline')
  void work(int turn) => _ran = 'counts last';
}

/// The commands to try. The compiler has to know that there are no others: with
/// more classes than a few it does not write their methods into the caller.
const _kGroup = String.fromEnvironment('group');

/// Runs the commands in turns, often enough for the compiler while the program
/// runs, and prints which of them ran another one.
void main() {
  final commands = <EditorCommand<Object?>>[
    if (_kGroup == 'execute') ...[_First(), _Between(), _Last()],
    if (_kGroup == 'run') ...[_CountsFirst(), _CountsBetween(), _CountsLast()],
  ];
  final editor = _Editor();
  final wrong = <String>{};
  for (var i = 0; i < 150000; i++) {
    final command = commands[i % commands.length];
    command.executeJson(editor, i);
    if (_ran != command.id) wrong.add('${command.id} ran $_ran');
  }
  print('${commands.length} commands, wrong: $wrong');
}
