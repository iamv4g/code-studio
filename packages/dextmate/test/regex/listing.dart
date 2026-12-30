import 'package:dextmate/src/regex/char_set.dart';
import 'package:dextmate/src/regex/next_mask.dart';
import 'package:dextmate/src/regex/program.dart';

/// The name of each instruction and what its operands are: `u` a unit of the
/// text, `s` a set, `m` a mask, `t` a target, `r` a register, `n` a number, `U`
/// and `N` as many units or numbers as the first one says, and `D` a table with
/// its targets.
const _kInstructions = {
  Op.fail: ('fail', ''),
  Op.accept: ('accept', ''),
  Op.char: ('char', 'u'),
  Op.text: ('text', 'U'),
  Op.textIgnoringCase: ('textIgnoringCase', 'U'),
  Op.set: ('set', 's'),
  Op.jump: ('jump', 't'),
  Op.fork: ('fork', 'tt'),
  Op.forkByNext: ('forkByNext', 'ttmm'),
  Op.dispatch: ('dispatch', 'D'),
  Op.run: ('run', 'snnm'),
  Op.runBack: ('runBack', 'm'),
  Op.runPossessive: ('runPossessive', 'snn'),
  Op.runLazy: ('runLazy', 'snm'),
  Op.runLazyMore: ('runLazyMore', 'sm'),
  Op.save: ('save', 'r'),
  Op.closeGroup: ('closeGroup', 'rr'),
  Op.mark: ('mark', 'r'),
  Op.cut: ('cut', 'rn'),
  Op.unmark: ('unmark', ''),
  Op.failToMark: ('failToMark', 'r'),
  Op.cutAndReturn: ('cutAndReturn', 'r'),
  Op.next: ('next', 'ntsn'),
  Op.previous: ('previous', 'ntsn'),
  Op.behindStart: ('behindStart', 'rnnt'),
  Op.behindMore: ('behindMore', 'rnt'),
  Op.behindEnd: ('behindEnd', 'r'),
  Op.behindLeave: ('behindLeave', 'r'),
  Op.countStart: ('countStart', 'r'),
  Op.countLoop: ('countLoop', 'rnntn'),
  Op.countMore: ('countMore', 'r'),
  Op.emptyStart: ('emptyStart', 'rN'),
  Op.emptyEnd: ('emptyEnd', 'rtN'),
  Op.backreference: ('backreference', 'nN'),
  Op.groupCheck: ('groupCheck', 'ntN'),
  Op.call: ('call', 't'),
  Op.ret: ('ret', ''),
  Op.absentStart: ('absentStart', 'r'),
  Op.absentMore: ('absentMore', 'rt'),
  Op.absentFound: ('absentFound', 'rt'),
  Op.limitSave: ('limitSave', 'r'),
  Op.limitRestore: ('limitRestore', 'r'),
  Op.keep: ('keep', ''),
  Op.lineStart: ('lineStart', 'nt'),
  Op.lineEnd: ('lineEnd', 'nt'),
  Op.textStart: ('textStart', 'nt'),
  Op.textEnd: ('textEnd', 'nt'),
  Op.textEndOrLastLineBreak: ('textEndOrLastLineBreak', 'nt'),
  Op.searchStart: ('searchStart', 'nt'),
  Op.wordBoundary: ('wordBoundary', 'nts'),
  Op.textNext: ('textNext', 'ntU'),
  Op.textPrevious: ('textPrevious', 'ntU'),
  Op.checkCalls: ('checkCalls', 'n'),
};

/// The names of all instructions.
final Set<String> kInstructionNames = {
  for (final (name, _) in _kInstructions.values) name,
};

/// The names of those that [program] has.
Set<String> instructionsOf(Program program) => {
  for (final line in listingOf(program).split('\n'))
    if (line.split(' ') case [_, final name, ...])
      if (kInstructionNames.contains(name)) name,
  'fail',
};

/// The instructions of [program], one in each line, for a reader.
///
/// A target is `@` and the number of an instruction. A register is `r` and its
/// number among those of the program, and `start 1` or `end 1` is one of a group.
/// How many registers there are stands in the last line, if any.
String listingOf(Program program) {
  final code = program.code;
  final starts = <int, int>{};
  final lines = <List<String Function()>>[];

  String masked(bool Function(int kind) has) {
    final parts = <String>[];
    for (var kind = 0; kind < NextKind.count; kind++) {
      if (!has(kind)) continue;
      final from = kind;
      while (kind < 127 && has(kind + 1)) {
        kind++;
      }
      final last = _nameOf(kind);
      parts.add(from == kind ? last : '${_nameOf(from)}-$last');
    }
    return parts.join(' ') == '00-7f other end' ? '*' : '[${parts.join(' ')}]';
  }

  String setOf(CharTable set) =>
      masked((kind) => kind < 128 ? set.ascii[kind] != 0 : false) +
      (set.hasOther(0xe9) ? '+' : '');
  String register(int index) {
    final group = index - SystemRegister.groups;
    return index < 0
        ? '$index'
        : index >= program.groupsEnd
        ? 'r${index - program.groupsEnd}'
        : '${group.isEven ? 'start' : 'end'} ${group >> 1}';
  }

  var at = 0;
  while (at < code.length) {
    starts[at] = lines.length;
    final (name, kinds) = _kInstructions[code[at++]]!;
    final parts = <String Function()>[() => name];
    void add(String text) => parts.add(() => text);
    void addTarget(int target) =>
        parts.add(() => target < 0 ? '-' : '@${starts[target]!}');
    for (final kind in kinds.split('')) {
      final operand = code[at++];
      switch (kind) {
        case 'u':
          add(_nameOf(operand));
        case 's':
          add(setOf(program.sets[operand]));
        case 'm':
          add(masked((kind) => program.masks[operand + kind] != 0));
        case 't':
          addTarget(operand);
        case 'r':
          add(register(operand));
        case 'n':
          add('$operand');
        case 'U' || 'N':
          final operands = code.sublist(at, at += operand);
          if (kind == 'U') add('"${String.fromCharCodes(operands)}"');
          if (kind == 'N') add('$operands');
        case 'D':
          final table = program.masks.sublist(
            operand,
            operand + NextKind.count,
          );
          final count = table.reduce((a, b) => a > b ? a : b) + 1;
          for (var i = 0; i < count; i++) {
            add(masked((kind) => table[kind] == i));
            addTarget(code[at++]);
          }
      }
    }
    lines.add(parts);
  }
  final registers = program.registerCount - program.groupsEnd;
  return [
    for (final (index, parts) in lines.indexed)
      '$index ${parts.map((part) => part()).join(' ')}',
    if (registers > 0) '$registers registers',
  ].skip(1).join('\n');
}

String _nameOf(int kind) => switch (kind) {
  128 => 'other',
  129 => 'end',
  > 0x20 && < 0x7f => String.fromCharCode(kind),
  _ => kind.toRadixString(16).padLeft(2, '0'),
};
