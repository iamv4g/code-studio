import 'dart:math' as math;
import 'dart:typed_data';

import 'case_folding.dart';
import 'char_set.dart';
import 'next_mask.dart';
import 'program.dart';

/// Where the text of a search is part of a larger one.
class const SearchOptions({
  /// Whether `\A` matches at the start of the text.
  final bool isTextStart = true,

  /// Whether `\z` matches at the end of the text.
  final bool isTextEnd = true,

  /// Whether `\G` matches where the search begins.
  final bool isSearchStart = true,
});

enum MatchResult {
  matched,
  failed,

  /// The machine has made all the steps it may, or needs too much memory.
  gaveUp,
}

/// Runs programs over one text after another.
///
/// It keeps its choices in a list of its own and not on the stack of Dart, so
/// that no text makes it overflow, and counts what it does, so that no
/// expression runs without an end.
class Machine({
  /// The most numbers in the list of choices. A search that needs more gives up.
  final int maxStack = defaultMaxStack,
}) {
  /// The steps that are left, for all searches until somebody sets it again. Each
  /// choice that is taken back is one, and each character on the way from there.
  /// So no loop is without steps: a round that matches nothing is the last one.
  /// And each register that gets its old value back is one, as in
  /// `(?:((((a)))))*`, where they are the most of the work.
  int stepsLeft = defaultSteps;

  /// Enough for all that a line in valid use takes.
  static const defaultSteps = 50000000;

  /// 128 MB.
  static const defaultMaxStack = 1 << 25;

  /// The text and [_afterText].
  Uint16List _text = Uint16List.fromList(const [_afterText]);
  int _length = 0;

  /// Stands behind the text, so that what is next can be read there, too. It is
  /// not in ASCII.
  static const _afterText = 0xffff;

  /// Two numbers for each entry: where to go on in the program and at which
  /// position, or `~register` and what it was before.
  Int32List _stack = Int32List(_leastStack);
  static const _leastStack = 512;

  /// The most numbers in [_stack], and in [_frames], that are kept for the next
  /// text.
  static const _mostKept = 1 << 16;

  Int32List _registers = Int32List(64);

  /// The calls that run or have run. For each the outer one, where it goes on,
  /// how many are around it, and the registers of the outer one.
  Int32List _frames = Int32List(0);

  /// The most calls within each other, as in Oniguruma. A deeper one fails.
  static const _maxCalls = 20;

  static const _frameHead = 3;

  /// Stands for a position where there is none.
  static const _nowhere = -1;

  /// What [_countRun] found: where the least number was reached, or [_nowhere].
  int _least = _nowhere;

  int get length => _length;

  /// The text and one more unit, which is not in ASCII.
  Uint16List get units => _text;

  /// All characters of the text.
  NextMask get characters {
    final result = NextMask.none();
    for (var i = 0; i < _length; i++) {
      result.addUnit(_text[i]);
    }
    return result;
  }

  /// The places of all groups of the last match, which was of [program].
  Int32List places(Program program) =>
      _registers.sublist(SystemRegister.groups, program.groupsEnd);

  /// How many numbers the choices and the calls have room for, 4 bytes each.
  int get room => _stack.length + _frames.length;

  void setText(String text) {
    final length = text.length;
    if (_text.length <= length) _text = Uint16List(length * 2);
    final units = _text;
    for (var i = 0; i < length; i++) {
      units[i] = text.codeUnitAt(i);
    }
    units[length] = _afterText;
    _length = length;
    // What one line needed is not kept for all others.
    if (_stack.length > _mostKept) _stack = Int32List(_leastStack);
    if (_frames.length > _mostKept) _frames = Int32List(0);
  }

  /// Lets the text end at [end], and gives what stands there for [lengthen].
  int shorten(int end) {
    final unit = _text[end];
    _text[end] = _afterText;
    _length = end;
    return unit;
  }

  /// Lets a text that [shorten] has cut at its [length] end at [end] again.
  void lengthen(int end, int unit) {
    _text[_length] = unit;
    _length = end;
  }

  /// Where [group] of the last match starts, or -1.
  int startOf(int group) => _registers[SystemRegister.groups + group * 2];
  int endOf(int group) => _registers[SystemRegister.groups + group * 2 + 1];

  /// Looks for the first match of [program] from [start] on.
  MatchResult search(
    Program program,
    int start, [
    SearchOptions options = const SearchOptions(),
  ]) {
    final text = _text;
    final length = _length;
    final first = program.first;
    final isTriedOncePerLine = program.isTriedOncePerLine;
    for (var position = start; position <= length; position++) {
      if (isTriedOncePerLine && position > start) {
        while (position < length && text[position - 1] != 0x0a) {
          position++;
        }
        // As Oniguruma, which does not look at the end of the last line.
        if (position == length && text[position - 1] != 0x0a) return .failed;
      }
      if (first[kindAt(text, position, length)] != 0 &&
          !isInPair(position, start)) {
        final result = matchAt(program, position, start, options);
        if (result != .failed) return result;
      }
    }
    return .failed;
  }

  /// Whether [position] is in the middle of a character of two units. Where a
  /// search [start]s, there is only the half of it.
  bool isInPair(int position, int start) =>
      position > start &&
      _text[position] & 0xfc00 == 0xdc00 &&
      _text[position - 1] & 0xfc00 == 0xd800;

  /// The [NextKind] of what stands at [at].
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  static int kindAt(Uint16List text, int at, int length) {
    final unit = text[at];
    return unit < 128
        ? unit
        : (at < length ? NextKind.other : NextKind.end).value;
  }

  static int _codePointAt(Uint16List text, int at, int end) {
    final unit = text[at];
    if (unit & 0xfc00 == 0xd800 && at + 1 < end) {
      final next = text[at + 1];
      if (next & 0xfc00 == 0xdc00) {
        return 0x10000 + ((unit & 0x3ff) << 10) + (next & 0x3ff);
      }
    }
    return unit;
  }

  /// The position one code point before [at], which is after [start].
  static int _before(Uint16List text, int at, int start) =>
      at - 2 >= start &&
          text[at - 1] & 0xfc00 == 0xdc00 &&
          text[at - 2] & 0xfc00 == 0xd800
      ? at - 2
      : at - 1;

  void _growStack() {
    _stack = Int32List(_stack.length * 2)..setAll(0, _stack);
  }

  /// Whether the character at [at], which is not in ASCII, is in [set]. Gives its
  /// width, or 0.
  @pragma('vm:never-inline')
  int _otherAt(CharTable set, int at, int end) {
    final c = _codePointAt(_text, at, end);
    if (!set.hasOther(c)) return 0;
    return c < 0x10000 ? 1 : 2;
  }

  /// Whether the character before [at], which is not in ASCII, is in [set].
  @pragma('vm:never-inline')
  bool _hasOtherBefore(CharTable set, int at) =>
      set.hasOther(_codePointAt(_text, _before(_text, at, 0), at));

  /// Where a run of [set] from [at] ends that takes at most [max] of it.
  /// Afterwards [_least] is where it had [min], or [_nowhere].
  @pragma('vm:never-inline')
  int _countRun(CharTable set, int at, int end, int min, int max) {
    final text = _text;
    final ascii = set.ascii;
    var count = 0;
    _least = min == 0 ? at : _nowhere;
    while (at < end && count != max) {
      final unit = text[at];
      final width = unit < 128 ? ascii[unit] : _otherAt(set, at, end);
      if (width == 0) break;
      at += width;
      count++;
      if (count == min) _least = at;
    }
    return at;
  }

  /// Matches [program] at [position] exactly, for a search from [searchStart].
  MatchResult matchAt(
    Program program,
    int position,
    int searchStart, [
    SearchOptions options = const SearchOptions(),
  ]) {
    // The compiler takes out of the loop what does not change in it, also what
    // only one rare instruction needs. So this has the frequent ones only, and
    // the others are in [_runOther].
    final code = program.code;
    final sets = program.sets;
    final masks = program.masks;
    final text = _text;
    final length = _length;

    if (_registers.length < program.registerCount) {
      _registers = Int32List(program.registerCount * 2);
    }
    final registers = _registers;
    final groupsEnd = program.groupsEnd;
    for (var i = SystemRegister.groups; i < groupsEnd; i++) {
      registers[i] = -1;
    }
    registers[SystemRegister.groups] = position;
    registers[SystemRegister.limit] = length;
    registers[SystemRegister.frame] = _nowhere;
    registers[SystemRegister.frameEnd] = 0;

    var stack = _stack;
    var top = 0;
    var steps = stepsLeft;
    var end = length;
    var at = position;
    var pc = 1;
    // Where the way that is tried now began.
    var from = position;

    while (true) {
      // No instruction here adds more than this.
      if (top + 8 > stack.length) {
        if (stack.length >= maxStack) {
          stepsLeft = 0;
          return .gaveUp;
        }
        _growStack();
        stack = _stack;
      }
      // Plain constants only: one pattern, as `a || b`, and the compiler makes a
      // chain of comparisons of it instead of a table of jumps.
      switch (code[pc]) {
        case Op.char:
          if (at < end && text[at] == code[pc + 1]) {
            at++;
            pc += 2;
            continue;
          }

        case Op.text:
          final count = code[pc + 1];
          if (at + count <= end) {
            var i = 0;
            while (i < count && text[at + i] == code[pc + 2 + i]) {
              i++;
            }
            if (i == count) {
              at += count;
              pc += 2 + count;
              continue;
            }
          }

        case Op.textIgnoringCase:
          final after = _matchFolded(code, pc + 2, code[pc + 1], at, end);
          if (after != _nowhere) {
            at = after;
            pc += 2 + code[pc + 1];
            continue;
          }

        case Op.set:
          if (at < end) {
            final set = sets[code[pc + 1]];
            final unit = text[at];
            final width = unit < 128 ? set.ascii[unit] : _otherAt(set, at, end);
            if (width != 0) {
              at += width;
              pc += 2;
              continue;
            }
          }

        case Op.jump:
          pc = code[pc + 1];
          continue;

        case Op.fork:
          stack[top++] = code[pc + 2];
          stack[top++] = at;
          pc = code[pc + 1];
          continue;

        case Op.forkByNext:
          final kind = kindAt(text, at, length);
          final hasSecond = masks[code[pc + 4] + kind] != 0;
          if (masks[code[pc + 3] + kind] != 0) {
            if (hasSecond) {
              stack[top++] = code[pc + 2];
              stack[top++] = at;
            }
            pc = code[pc + 1];
            continue;
          }
          if (hasSecond) {
            pc = code[pc + 2];
            continue;
          }

        case Op.dispatch:
          final kind = kindAt(text, at, length);
          pc = code[pc + 2 + masks[code[pc + 1] + kind]];
          if (pc != 0) continue;

        case Op.run:
          final set = sets[code[pc + 1]];
          at = _countRun(set, at, end, code[pc + 2], code[pc + 3]);
          final least = _least;
          if (least != _nowhere) {
            final behind = code[pc + 4];
            steps -= at - least;
            var has = true;
            while (true) {
              final kind = kindAt(text, at, length);
              if (masks[behind + kind] != 0) break;
              if (at <= least) {
                has = false;
                break;
              }
              at = _before(text, at, least);
            }
            if (has) {
              if (at > least) {
                stack[top++] = ~SystemRegister.unused;
                stack[top++] = least;
                stack[top++] = pc + 5;
                stack[top++] = at;
              }
              pc += 7;
              continue;
            }
          }

        case Op.runBack:
          final behind = code[pc + 1];
          final least = stack[top - 1];
          var found = false;
          while (at > least) {
            at = _before(text, at, least);
            final kind = kindAt(text, at, length);
            if (masks[behind + kind] != 0) {
              found = true;
              break;
            }
          }
          steps -= from - at;
          from = at;
          if (at > least) {
            stack[top++] = pc;
            stack[top++] = at;
          } else {
            top -= 2;
          }
          if (found) {
            pc += 2;
            continue;
          }

        case Op.runPossessive:
          final set = sets[code[pc + 1]];
          at = _countRun(set, at, end, code[pc + 2], code[pc + 3]);
          if (_least != _nowhere) {
            pc += 4;
            continue;
          }

        case Op.save:
          final register = code[pc + 1];
          stack[top++] = ~register;
          stack[top++] = registers[register];
          registers[register] = at;
          pc += 2;
          continue;

        case Op.mark:
          final register = code[pc + 1];
          stack[top++] = ~register;
          stack[top++] = registers[register];
          registers[register] = top;
          pc += 2;
          continue;

        case Op.cut:
          final register = code[pc + 1];
          final start = registers[register];
          if (code[pc + 2] != 0) {
            steps -= (top - start) >> 1;
            top = _keepGroups(start, top, groupsEnd);
            // Such a loop may never go back.
            if (steps < 0) {
              stepsLeft = 0;
              return .gaveUp;
            }
          } else {
            top = start - 2;
          }
          pc += 3;
          continue;

        case Op.cutAndReturn:
          final register = code[pc + 1];
          final start = registers[register];
          steps -= at - registers[register + 1] + ((top - start) >> 1);
          at = registers[register + 1];
          top = _keepGroups(start, top, groupsEnd);
          if (steps < 0) {
            stepsLeft = 0;
            return .gaveUp;
          }
          pc += 2;
          continue;

        case Op.unmark:
          top -= 2;
          pc++;
          continue;

        case Op.failToMark:
          top = _undo(registers[code[pc + 1]], top);

        case Op.next:
          final bool has;
          if (at < end) {
            final set = sets[code[pc + 3]];
            final unit = text[at];
            has = (unit < 128 ? set.ascii[unit] : _otherAt(set, at, end)) != 0;
          } else {
            // A limit hides the characters behind it, but not that a line ends.
            has = code[pc + 4] != 0 && (at == length || text[at] == 0x0a);
          }
          if (has == (code[pc + 1] != 0)) {
            pc += 5;
            continue;
          }
          pc = code[pc + 2];
          if (pc != 0) continue;

        case Op.previous:
          final bool has;
          final atLineStart = code[pc + 4] != 0;
          if (at == 0) {
            has = atLineStart;
          } else {
            final unit = text[at - 1];
            final set = sets[code[pc + 3]];
            has =
                (unit < 128
                    ? set.ascii[unit] != 0
                    : _hasOtherBefore(set, at)) ||
                (unit == 0x0a && atLineStart && at < length);
          }
          if (has == (code[pc + 1] != 0)) {
            pc += 5;
            continue;
          }
          pc = code[pc + 2];
          if (pc != 0) continue;

        case Op.lineStart:
          final has = at == 0 || (at < length && text[at - 1] == 0x0a);
          if (has == (code[pc + 1] != 0)) {
            pc += 3;
            continue;
          }
          pc = code[pc + 2];
          if (pc != 0) continue;

        case Op.lineEnd:
          final has = at == length || text[at] == 0x0a;
          if (has == (code[pc + 1] != 0)) {
            pc += 3;
            continue;
          }
          pc = code[pc + 2];
          if (pc != 0) continue;

        case Op.searchStart:
          final has = at == searchStart && options.isSearchStart;
          if (has == (code[pc + 1] != 0)) {
            pc += 3;
            continue;
          }
          pc = code[pc + 2];
          if (pc != 0) continue;

        case Op.wordBoundary:
          final set = sets[code[pc + 3]];
          var isBefore = false;
          if (at > 0) {
            final unit = text[at - 1];
            isBefore = unit < 128
                ? set.ascii[unit] != 0
                : _hasOtherBefore(set, at);
          }
          var isBehind = false;
          // At the start of the text, Oniguruma sees only as far as it may go.
          if (at < (at > 0 ? length : end)) {
            final unit = text[at];
            isBehind =
                (unit < 128 ? set.ascii[unit] : _otherAt(set, at, length)) != 0;
          }
          if ((isBefore != isBehind) == (code[pc + 1] != 0)) {
            pc += 4;
            continue;
          }
          pc = code[pc + 2];
          if (pc != 0) continue;

        case Op.textNext:
          final count = code[pc + 3];
          var i = 0;
          if (at + count <= end) {
            while (i < count && text[at + i] == code[pc + 4 + i]) {
              i++;
            }
          }
          if ((i == count) == (code[pc + 1] != 0)) {
            pc += 4 + count;
            continue;
          }
          pc = code[pc + 2];
          if (pc != 0) continue;

        case Op.textPrevious:
          final count = code[pc + 3];
          final start = at - count;
          // From the end, where most of them differ already.
          var i = count - 1;
          if (start >= 0) {
            while (i >= 0 && text[start + i] == code[pc + 4 + i]) {
              i--;
            }
          }
          if ((i < 0) == (code[pc + 1] != 0)) {
            pc += 4 + count;
            continue;
          }
          pc = code[pc + 2];
          if (pc != 0) continue;

        case Op.accept:
          stepsLeft = at > from ? steps - (at - from) : steps;
          registers[SystemRegister.groups + 1] = at;
          // A `\K` in a look-ahead can be behind the end.
          registers[SystemRegister.groups] = math.min(
            registers[SystemRegister.groups],
            at,
          );
          return .matched;

        case Op.fail:
          break;

        default:
          _at = at;
          _top = top;
          _end = end;
          stepsLeft = steps;
          final before = at;
          pc = _runOther(program, pc, options);
          stack = _stack;
          steps = stepsLeft;
          top = _top;
          // Calls can double each time and neither match nor fail.
          if (pc != 0 && steps >= 0) {
            at = _at;
            end = _end;
            if (at < before) {
              // The way goes on further ahead, but what was walked counts.
              if (before > from) steps -= before - from;
              from = at;
            }
            continue;
          }
      }

      // Go back to the last choice.
      steps -= at > from ? at - from + 1 : 1;
      if (steps < 0) {
        stepsLeft = 0;
        return .gaveUp;
      }
      while (true) {
        if (top == 0) {
          stepsLeft = steps;
          return .failed;
        }
        top -= 2;
        final entry = stack[top];
        if (entry >= 0) {
          pc = entry;
          from = at = stack[top + 1];
          end = registers[SystemRegister.limit];
          break;
        }
        registers[~entry] = stack[top + 1];
        steps--;
      }
    }
  }

  // ------------------------------------------- What few expressions do

  /// The state of [matchAt] while [_runOther] runs.
  int _at = 0;
  int _top = 0;
  int _end = 0;

  /// For each register the last time that [_keepGroups] kept it.
  Int32List _keptIn = Int32List(64);
  int _keepCount = 0;

  /// Drops the choices from [from] on and keeps what the groups were before.
  /// Returns the new end of the stack.
  int _keepGroups(int from, int top, int groupsEnd) {
    final stack = _stack;
    if (_keptIn.length < groupsEnd) _keptIn = Int32List(groupsEnd * 2);
    final kept = ++_keepCount;
    var to = from - 2;
    for (var i = from; i < top; i += 2) {
      final register = ~stack[i];
      if (register < 0 ||
          register >= groupsEnd ||
          register == SystemRegister.unused ||
          // All are taken back together, so that only the oldest counts.
          _keptIn[register] == kept) {
        continue;
      }
      _keptIn[register] = kept;
      stack[to++] = ~register;
      stack[to++] = stack[i + 1];
    }
    return to;
  }

  /// Takes back everything down to [from], which it returns.
  int _undo(int from, int top) {
    final stack = _stack;
    final registers = _registers;
    while (top > from) {
      top -= 2;
      final entry = stack[top];
      if (entry < 0) registers[~entry] = stack[top + 1];
    }
    return top;
  }

  /// Runs the instruction at [pc]. Returns where to go on, or 0 if it fails.
  int _runOther(Program program, int pc, SearchOptions options) {
    final code = program.code;
    final text = _text;
    final length = _length;
    final registers = _registers;
    // It has room for what [matchAt] adds in one step. Those that add more ask
    // for it.
    var stack = _stack;
    var top = _top;
    var at = _at;
    final end = _end;
    switch (code[pc]) {
      case Op.runLazy || Op.runLazyMore:
        final isMore = code[pc] == Op.runLazyMore;
        final set = program.sets[code[pc + 1]];
        final masks = program.masks;
        final behind = code[isMore ? pc + 2 : pc + 3];
        final more = isMore ? pc : pc + 4;
        var needed = isMore ? 1 : code[pc + 2];
        while (true) {
          final unit = text[at];
          final width = at == end
              ? 0
              : (unit < 128 ? set.ascii[unit] : _otherAt(set, at, end));
          if (needed == 0) {
            final kind = kindAt(text, at, length);
            if (masks[behind + kind] != 0) {
              if (width > 0) {
                stack[top++] = more;
                stack[top++] = at;
              }
              break;
            }
          } else {
            needed--;
          }
          if (width == 0) {
            stepsLeft -= at - _at;
            return _fail(top);
          }
          at += width;
        }
        return _goOn(more + 3, at, top, end);

      case Op.closeGroup:
        final start = code[pc + 1];
        stack[top++] = ~start;
        stack[top++] = registers[start];
        stack[top++] = ~(start + 1);
        stack[top++] = registers[start + 1];
        registers[start] = registers[code[pc + 2]];
        registers[start + 1] = at;
        return _goOn(pc + 3, at, top, end);

      case Op.behindStart:
        final register = code[pc + 1];
        final min = code[pc + 2];
        final max = code[pc + 3];
        final target = code[pc + 4];
        final from = at;
        var count = 0;
        while (count < min && at > 0) {
          at = _before(text, at, 0);
          count++;
        }
        stepsLeft -= count;
        if (count < min) {
          return target < 0 ? _fail(top) : _goOn(target, from, top, end);
        }
        registers[register + 1] = from;
        registers[register + 2] = count;
        registers[register + 3] = end;
        stack[top++] = ~SystemRegister.limit;
        stack[top++] = end;
        // As in Oniguruma, where the start of the text is found by what stands
        // behind it: `(?<=\b)a` matches there, and `(?<=\ba?)a` does not.
        final limit = min == max ? end : from;
        registers[SystemRegister.limit] = limit;
        if (target >= 0 || max < 0 || max > min) {
          stack[top++] = pc + 7;
          stack[top++] = at;
        }
        return _goOn(pc + 5, at, top, limit);

      case Op.behindMore:
        final register = code[pc + 1];
        final target = code[pc + 3];
        final count = registers[register + 2];
        if (count != code[pc + 2] && at > 0) {
          at = _before(text, at, 0);
          registers[register + 2] = count + 1;
          stack[top++] = pc;
          stack[top++] = at;
          return _goOn(pc + 4, at, top, end);
        }
        if (target < 0) return _fail(top);
        final before = registers[SystemRegister.limit] =
            registers[register + 3];
        return _goOn(
          target,
          registers[register + 1],
          registers[register],
          before,
        );

      case Op.behindEnd:
        return at == registers[code[pc + 1] + 1]
            ? _goOn(pc + 2, at, top, end)
            : _fail(top);

      case Op.behindLeave:
        final before = registers[SystemRegister.limit] =
            registers[code[pc + 1] + 3];
        return _goOn(pc + 2, at, top, before);

      case Op.countStart:
        final register = code[pc + 1];
        stack[top++] = ~register;
        stack[top++] = registers[register];
        registers[register] = 0;
        return _goOn(pc + 2, at, top, end);

      case Op.countLoop:
        final count = registers[code[pc + 1]];
        final target = code[pc + 4];
        if (count < code[pc + 2]) return _goOn(pc + 6, at, top, end);
        if (count == code[pc + 3]) return _goOn(target, at, top, end);
        final isLazy = code[pc + 5] != 0;
        stack[top++] = isLazy ? pc + 6 : target;
        stack[top++] = at;
        return _goOn(isLazy ? target : pc + 6, at, top, end);

      case Op.countMore:
        final register = code[pc + 1];
        final count = registers[register];
        stack[top++] = ~register;
        stack[top++] = count;
        registers[register] = count + 1;
        return _goOn(pc + 2, at, top, end);

      case Op.emptyStart:
        final register = code[pc + 1];
        final count = code[pc + 2];
        stack = _roomFor(2 + count * 4);
        stack[top++] = ~register;
        stack[top++] = registers[register];
        registers[register] = at;
        for (var i = 0; i < count; i++) {
          final start = SystemRegister.groups + code[pc + 3 + i] * 2;
          for (var j = 0; j < 2; j++) {
            final copy = register + 1 + i * 2 + j;
            stack[top++] = ~copy;
            stack[top++] = registers[copy];
            registers[copy] = registers[start + j];
          }
        }
        return _goOn(pc + 3 + count, at, top, end);

      case Op.emptyEnd:
        final register = code[pc + 1];
        final count = code[pc + 3];
        var isSame = at == registers[register];
        for (var i = 0; i < count && isSame; i++) {
          final start = SystemRegister.groups + code[pc + 4 + i] * 2;
          final before = registers[register + 1 + i * 2];
          final beforeEnd = registers[register + 2 + i * 2];
          final now = registers[start];
          final nowEnd = registers[start + 1];
          isSame =
              before == now && beforeEnd == nowEnd ||
              beforeEnd >= 0 && before == beforeEnd && now == nowEnd;
        }
        return _goOn(isSame ? code[pc + 2] : pc + 4 + count, at, top, end);

      case Op.backreference:
        final ignoresCase = code[pc + 1] != 0;
        final count = code[pc + 2];
        var after = _nowhere;
        for (var i = count - 1; i >= 0 && after == _nowhere; i--) {
          final from = startOf(code[pc + 3 + i]);
          final to = endOf(code[pc + 3 + i]);
          if (from < 0) continue;
          stepsLeft -= to - from;
          after = ignoresCase
              ? _matchAgainIgnoringCase(from, to, at, end)
              : _matchAgain(from, to, at, end);
        }
        return after == _nowhere
            ? _fail(top)
            : _goOn(pc + 3 + count, after, top, end);

      case Op.groupCheck:
        final count = code[pc + 3];
        var has = false;
        for (var i = 0; i < count && !has; i++) {
          has = endOf(code[pc + 4 + i]) >= 0;
        }
        return _decide(has, code, pc, pc + 4 + count, at, top, end);

      case Op.textStart:
        final has = at == 0 && options.isTextStart;
        return _decide(has, code, pc, pc + 3, at, top, end);

      case Op.textEnd:
        final has = at == length && options.isTextEnd;
        return _decide(has, code, pc, pc + 3, at, top, end);

      case Op.textEndOrLastLineBreak:
        final has =
            options.isTextEnd &&
            (at == length || (at == length - 1 && text[at] == 0x0a));
        return _decide(has, code, pc, pc + 3, at, top, end);

      case Op.checkCalls:
        // Only code that a call runs has this.
        final depth = _frames[registers[SystemRegister.frame] + 2];
        return depth + code[pc + 1] <= _maxCalls
            ? _goOn(pc + 2, at, top, end)
            : _fail(top);

      case Op.call:
        final outer = registers[SystemRegister.frame];
        final depth = outer == _nowhere ? 1 : _frames[outer + 2] + 1;
        if (depth > _maxCalls) return _fail(top);
        final locals = program.groupsEnd;
        final count = program.registerCount - locals;
        final frame = registers[SystemRegister.frameEnd];
        final frameEnd = frame + _frameHead + count;
        if (frameEnd > maxStack) {
          stepsLeft = -1;
          return _fail(top);
        }
        if (frameEnd > _frames.length) {
          _frames = Int32List(frameEnd * 2)..setAll(0, _frames);
        }
        final frames = _frames;
        frames[frame] = outer;
        frames[frame + 1] = pc + 2;
        frames[frame + 2] = depth;
        // If the call fails, what it was called from goes on with its own. Most
        // instructions do not say what these registers were before.
        stack = _roomFor(4 + count * 2);
        for (var i = 0; i < count; i++) {
          final before = registers[locals + i];
          frames[frame + _frameHead + i] = before;
          stack[top++] = ~(locals + i);
          stack[top++] = before;
        }
        stack[top++] = ~SystemRegister.frame;
        stack[top++] = outer;
        stack[top++] = ~SystemRegister.frameEnd;
        stack[top++] = frame;
        registers[SystemRegister.frame] = frame;
        registers[SystemRegister.frameEnd] = frameEnd;
        stepsLeft -= count + 1;
        return _goOn(code[pc + 1], at, top, end);

      case Op.ret:
        final locals = program.groupsEnd;
        final count = program.registerCount - locals;
        final frames = _frames;
        final frame = registers[SystemRegister.frame];
        stack = _roomFor(2 + count * 2);
        for (var i = 0; i < count; i++) {
          // Also if it is the same as before: the steps depend on how many there
          // are, and an earlier text may have left anything here.
          stack[top++] = ~(locals + i);
          stack[top++] = registers[locals + i];
          registers[locals + i] = frames[frame + _frameHead + i];
        }
        stack[top++] = ~SystemRegister.frame;
        stack[top++] = frame;
        registers[SystemRegister.frame] = frames[frame];
        return _goOn(frames[frame + 1], at, top, end);

      case Op.absentStart:
        final register = code[pc + 1];
        registers[register + 1] = at;
        registers[register + 2] = at;
        stack[top++] = pc + 4;
        stack[top++] = at;
        return _goOn(pc + 2, at, top, end);

      case Op.absentMore:
        final register = code[pc + 1];
        if (at < end) {
          at += _codePointAt(text, at, end) < 0x10000 ? 1 : 2;
          registers[register + 2] = at;
          stack[top++] = pc;
          stack[top++] = at;
          return _goOn(pc + 3, at, top, end);
        }
        at = registers[register + 1];
        return _goOn(code[pc + 2], at, top - 2, end);

      case Op.absentFound:
        final register = code[pc + 1];
        top = _undo(registers[register], top) - 2;
        at = registers[register + 1];
        stack[top++] = ~SystemRegister.limit;
        stack[top++] = registers[SystemRegister.limit];
        final found = registers[SystemRegister.limit] = registers[register + 2];
        return _goOn(code[pc + 2], at, top, found);

      case Op.limitSave:
        final register = code[pc + 1];
        stack[top++] = ~register;
        stack[top++] = registers[register];
        registers[register] = end;
        return _goOn(pc + 2, at, top, end);

      case Op.limitRestore:
        final register = code[pc + 1];
        stack[top++] = ~SystemRegister.limit;
        stack[top++] = end;
        final before = registers[SystemRegister.limit] = register == _nowhere
            ? length
            : registers[register];
        return _goOn(pc + 2, at, top, before);

      case Op.keep:
        stack[top++] = ~SystemRegister.groups;
        stack[top++] = registers[SystemRegister.groups];
        registers[SystemRegister.groups] = at;
        return _goOn(pc + 1, at, top, end);

      case final other:
        throw StateError('Not an instruction: $other');
    }
  }

  /// Leaves [_runOther] to go on at [pc].
  int _goOn(int pc, int at, int top, int end) {
    _at = at;
    _top = top;
    _end = end;
    return pc;
  }

  /// Leaves [_runOther] to go back to the last choice.
  int _fail(int top) {
    _top = top;
    return 0;
  }

  /// Leaves the condition at [pc], behind which [next] stands.
  int _decide(
    bool has,
    Int32List code,
    int pc,
    int next,
    int at,
    int top,
    int end,
  ) => _goOn(has == (code[pc + 1] != 0) ? next : code[pc + 2], at, top, end);

  Int32List _roomFor(int count) {
    while (_top + count > _stack.length) {
      _growStack();
    }
    return _stack;
  }

  /// Where the text goes on behind the [count] folded code points in [code], if
  /// they stand at [at]. Otherwise [_nowhere].
  int _matchFolded(Int32List code, int from, int count, int at, int end) {
    final text = _text;
    final to = from + count;
    var i = from;
    while (i < to) {
      if (at >= end) return _nowhere;
      final unit = text[at];
      if (unit < 128) {
        if ((unit >= 0x41 && unit <= 0x5a ? unit + 32 : unit) != code[i]) {
          return _nowhere;
        }
        at++;
        i++;
        continue;
      }
      final c = _codePointAt(text, at, end);
      at += c < 0x10000 ? 1 : 2;
      final several = CaseFolding.foldToSeveral(c);
      if (several == null) {
        if (CaseFolding.fold(c) != code[i++]) return _nowhere;
      } else {
        for (var j = 0; j < several.length; j++) {
          if (i == to || several.codeUnitAt(j) != code[i++]) return _nowhere;
        }
      }
    }
    return at;
  }

  int _matchAgain(int from, int to, int at, int end) {
    if (at + to - from > end) return _nowhere;
    for (var i = from; i < to; i++) {
      if (_text[i] != _text[at++]) return _nowhere;
    }
    // A half in the group is not the first half of a pair.
    return from < to && isInPair(at, 0) ? _nowhere : at;
  }

  int _matchAgainIgnoringCase(int from, int to, int at, int end) {
    final folded = <int>[];
    for (var i = from; i < to;) {
      final c = _codePointAt(_text, i, to);
      i += c < 0x10000 ? 1 : 2;
      final several = CaseFolding.foldToSeveral(c);
      several == null
          ? folded.add(CaseFolding.fold(c))
          : folded.addAll(several.codeUnits);
    }
    return _matchFolded(Int32List.fromList(folded), 0, folded.length, at, end);
  }
}
