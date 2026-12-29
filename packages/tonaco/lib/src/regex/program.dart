import 'dart:typed_data';

import 'char_set.dart';
import 'next_mask.dart';

/// The instructions of a [Program], with what follows each in the code.
///
/// Where a mask is named it is an offset into [Program.masks], where a set is
/// named an index into [Program.sets].
abstract final class Op {
  /// Goes back to the last choice. The first instruction of each program.
  static const fail = 0;

  /// The expression has matched.
  static const accept = 1;

  /// `unit`
  static const char = 2;

  /// `count, unit...`
  static const text = 3;

  /// `count, folded code point...`
  static const textIgnoringCase = 4;

  /// `set`
  static const set = 5;

  /// `target`
  static const jump = 6;

  /// `first, second`: goes on at the first target, and later at the second.
  static const fork = 7;

  /// `first, second, first mask, second mask`: the same, but leaves out a way that
  /// what stands next does not allow.
  static const forkByNext = 8;

  /// `mask, target...`: goes to the target of which the mask, which here has more
  /// than 0 and 1, has the index for what stands next.
  static const dispatch = 9;

  /// `set, min, max or -1, mask behind`: takes as many of the set as possible.
  static const run = 10;

  /// `mask behind`: gives back one of those that [run] took.
  static const runBack = 11;

  /// `set, min, max or -1`
  static const runPossessive = 12;

  /// `set, min, mask behind`: takes as few of the set as possible.
  static const runLazy = 13;

  /// `set, mask behind`: takes one more.
  static const runLazyMore = 14;

  /// `register`: keeps the position.
  static const save = 15;

  /// `register of the group, register`: the group goes from the position in the register to here.
  static const closeGroup = 16;

  /// `register`: keeps how many choices there are. That is always done before the
  /// register is read, so that nothing takes back what it was.
  static const mark = 17;

  /// `register, keeps groups`: drops the choices since [mark].
  static const cut = 18;

  /// Takes [mark] back, after a choice made right behind it.
  static const unmark = 19;

  /// `register`: goes back to [mark], and then fails.
  static const failToMark = 20;

  /// `register`: as [cut] with groups kept, and back to the position that the
  /// register behind has.
  static const cutAndReturn = 21;

  // Conditions. Each goes to the target if it is not as wanted. The target 0 is
  // [fail].

  /// `wanted, target, set, whether the end does it too`: what stands next.
  static const next = 22;

  /// `wanted, target, set, whether the start of a line does it too`: what stands
  /// before. A line does not start behind the last character of the text.
  static const previous = 23;

  /// `register, min, max or -1, target or -1`: goes back by the least number of
  /// code points. If there are not so many, goes to the target or fails. A [jump]
  /// and [behindMore] follow.
  static const behindStart = 24;

  /// `register, max or -1, target or -1`: goes back by one more, or to the target
  /// as if [behindStart] had never been.
  static const behindMore = 25;

  /// `register`: fails if this is not where [behindStart] was.
  static const behindEnd = 26;

  /// `register`: gives back the end of the text that [behindStart] took.
  static const behindLeave = 27;

  /// `register`: begins to count.
  static const countStart = 28;

  /// `register, min, max or -1, target, is lazy`: enters a loop once more, or
  /// goes to the target. [countMore] follows.
  static const countLoop = 29;

  /// `register`: enters the loop once more.
  static const countMore = 30;

  /// `register, count, group...`: keeps the position and the groups.
  static const emptyStart = 31;

  /// `register, target, count, group...`: goes to the target if nothing has
  /// changed since [emptyStart].
  static const emptyEnd = 32;

  /// `ignores case, count, group...`
  static const backreference = 33;

  /// `wanted, target, count, group...`: whether one of the groups has matched. A
  /// condition as [next].
  static const groupCheck = 34;

  /// `target`
  static const call = 35;
  static const ret = 36;

  /// `register`: looks from here on for where the code behind matches. A [jump]
  /// and [absentMore] follow.
  static const absentStart = 37;

  /// `register, target`: looks from the next code point on, or goes to the
  /// target at the end.
  static const absentMore = 38;

  /// `register, target`: sets the end of the text to where it matched.
  static const absentFound = 39;

  /// `register`: keeps the end of the text.
  static const limitSave = 40;

  /// `register or -1`: sets the end to what was kept, or to the real one.
  static const limitRestore = 41;

  static const keep = 42;

  // More conditions, with `wanted, target` as [next].

  static const lineStart = 43;
  static const lineEnd = 44;
  static const textStart = 45;
  static const textEnd = 46;
  static const textEndOrLastLineBreak = 47;
  static const searchStart = 48;

  /// `wanted, target, set of the characters of words`
  static const wordBoundary = 49;

  /// `wanted, target, count, unit...`: whether the text stands next.
  static const textNext = 50;

  /// `wanted, target, count, unit...`: whether the text stands before.
  static const textPrevious = 51;

  /// `count`: fails if so many more calls would be too many within each other.
  static const checkCalls = 52;
}

/// The registers that a machine uses itself. Those of the groups follow, two for
/// each, and then those of the program.
abstract final class SystemRegister {
  /// The end of the text, as an absent part or a look-behind sets it.
  static const limit = 0;

  /// The call that runs, or -1.
  static const frame = 1;

  /// How much room the calls so far take.
  static const frameEnd = 2;

  /// Takes what nobody reads.
  static const unused = 3;

  /// Where those of the groups begin.
  static const groups = 4;
}

/// A regular expression, compiled for a `Machine`.
class Program({
  required final Int32List code,

  /// How many groups there are, with the whole expression.
  required final int groupCount,
  required final int registerCount,
  required final List<CharTable> sets,

  /// For each mask one byte for each [NextKind].
  required final Uint8List masks,

  /// What can stand where the expression matches.
  required final Uint8List first,

  /// Whether to try it only where the search begins and behind line breaks.
  required final bool isTriedOncePerLine,
}) {
  /// Where the registers of the groups end.
  final int groupsEnd = SystemRegister.groups + groupCount * 2;
}
