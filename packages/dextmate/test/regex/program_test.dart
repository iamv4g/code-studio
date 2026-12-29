import 'package:dextmate/src/regex/program.dart';
import 'package:test/test.dart';

void main() {
  // Without a gap the compiler makes a table of jumps of the switch over them.
  test('each instruction has a number of its own, without a gap', () {
    const all = [
      Op.fail,
      Op.accept,
      Op.char,
      Op.text,
      Op.textIgnoringCase,
      Op.set,
      Op.jump,
      Op.fork,
      Op.forkByNext,
      Op.dispatch,
      Op.run,
      Op.runBack,
      Op.runPossessive,
      Op.runLazy,
      Op.runLazyMore,
      Op.save,
      Op.closeGroup,
      Op.mark,
      Op.cut,
      Op.unmark,
      Op.failToMark,
      Op.cutAndReturn,
      Op.next,
      Op.previous,
      Op.behindStart,
      Op.behindMore,
      Op.behindEnd,
      Op.behindLeave,
      Op.countStart,
      Op.countLoop,
      Op.countMore,
      Op.emptyStart,
      Op.emptyEnd,
      Op.backreference,
      Op.groupCheck,
      Op.call,
      Op.ret,
      Op.absentStart,
      Op.absentMore,
      Op.absentFound,
      Op.limitSave,
      Op.limitRestore,
      Op.keep,
      Op.lineStart,
      Op.lineEnd,
      Op.textStart,
      Op.textEnd,
      Op.textEndOrLastLineBreak,
      Op.searchStart,
      Op.wordBoundary,
      Op.textNext,
      Op.textPrevious,
      Op.checkCalls,
    ];
    expect(all, [for (var i = 0; i < all.length; i++) i]);
  });

  test('the registers of the machine stand before those of the groups', () {
    const all = [
      ...[SystemRegister.limit, SystemRegister.frame, SystemRegister.frameEnd],
      ...[SystemRegister.unused, SystemRegister.groups],
    ];
    expect(all, [0, 1, 2, 3, 4]);
  });
}
