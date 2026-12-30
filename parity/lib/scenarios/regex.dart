import 'package:dextmate/src/regex/compiler.dart';
import 'package:dextmate/src/regex/expression.dart';
import 'package:dextmate/src/regex/machine.dart';
import 'package:dextmate/src/regex/oniguruma_reader.dart';
import 'package:dextmate/src/regex/program.dart';
import 'package:dextmate/src/regex/scanner.dart';

import '../scenario.dart';

String _pick(Rng rng, List<String> list) => list[rng.below(list.length)];

/// Compares what expressions match with the wasm of `vscode-oniguruma`.
///
/// Nearly all of the expressions are valid. Left out is what
/// `port/notes/coloring.md` names as different on purpose, and that in which the
/// wasm is wrong: in a look-behind `\b` after something else, `\R` and several
/// repeats alone that can all be empty, an absent function within another one, a
/// repeat right before `\R` or a condition, and without the case `ß` beside
/// another `s` and `ẞ` for `ß` in a reference. Of groups that call themselves,
/// those that do it in an absent function are left out, those with `(?~|…)` and
/// `(?!…)`, and loops around a call, where both sides can give up.
class RegexScenario extends Scenario {
  const RegexScenario();

  @override
  String get name => 'regex';

  @override
  Object? generate(Rng rng) {
    // The ways through such a loop are many times more with each character.
    final isLooped = rng.below(16) == 0;
    final (:pattern, :looped, :letters) = _expressionOf(
      rng,
      isLooped: isLooped,
    );
    return {
      'pattern': pattern,
      if (looped != pattern) 'upstream': looped,
      'searches': [
        for (var i = 0; i < 3; i++) _search(rng, letters, isLooped ? 6 : 12),
      ],
    };
  }

  static Map<String, Object?> _search(Rng rng, List<String> all, int length) {
    // Often of few letters, so that more of them match.
    final letters = rng.below(2) == 0 ? const ['a', 'b', 'c'] : all;
    final parts = [
      for (var i = rng.below(length); i > 0; i--) _pick(rng, letters),
    ];
    final start = rng.below(3) == 0
        ? parts.take(rng.below(parts.length + 1)).join().length
        : 0;
    return {
      'text': parts.join(),
      'start': start,
      'options': rng.below(4) == 0 ? rng.below(8) : 0,
    };
  }

  @override
  Object? run(Object? input) {
    final {
      'pattern': pattern as String,
      'searches': searches as List<Object?>,
    } = input! as Map<String, Object?>;
    final Program program;
    try {
      program = compile(readOniguruma(pattern));
    } on FormatException {
      return 'not valid';
    }
    final machine = Machine();
    return [
      for (final search in searches.cast<Map<String, Object?>>())
        _find(program, machine, search),
    ];
  }

  static Object? _find(
    Program program,
    Machine machine,
    Map<String, Object?> search,
  ) {
    final options = search['options']! as int;
    machine
      ..setText(search['text']! as String)
      ..stepsLeft = Machine.defaultSteps;
    final result = machine.search(
      program,
      search['start']! as int,
      _optionsOf(options),
    );
    final text = search['text']! as String;
    final isAscii = text.codeUnits.every((unit) => unit < 0x80);
    return switch (result) {
      .failed => null,
      .gaveUp => 'gave up',
      .matched => [
        for (var group = 0; group < program.groupCount; group++)
          _placeOf(
            group,
            (machine.startOf(group), machine.endOf(group)),
            machine.length,
            isAscii: isAscii,
          ),
      ],
    };
  }
}

/// Where [group] matched. In a text that is not all in ASCII, the wasm does not
/// tell a group without a match from an empty one at the end of the text.
List<int>? _placeOf(
  int group,
  (int, int) place,
  int length, {
  required bool isAscii,
}) {
  final (start, end) = place;
  final isUnknown = !isAscii && group > 0 && start == length && end == start;
  return start < 0 || isUnknown ? null : [start, end];
}

/// What the wasm calls the `FindOption`s.
SearchOptions _optionsOf(int options) => SearchOptions(
  isTextStart: options & 1 == 0,
  isTextEnd: options & 2 == 0,
  isSearchStart: options & 4 == 0,
);

final _severalS = RegExp(r'(?<!\\)(?:ß|s){2,}');

/// The same with the start or the end of a group between.
final _apartS = RegExp('(?<=[ßs][()?:>$_loop]+)ß|ß(?=[()?:>$_loop]+[ßs])');
final _reference = RegExp(r'\\d');

/// Stands at the end of a repeated group while an expression is made.
const _loop = '\ue000';

/// What the wasm gets there: alternatives that match in no text of [_letters].
/// With them the group is too long for copies, and the wasm makes a loop.
const _neverMatching = '|q|w|e|r|t|y';

const _letters = [
  ...['a', 'b', 'c', 'a', 'b', 'x', ' ', '\n', 'é', '日', '😀', 'ß', 's'],
  ...['S', 'K', 'k', '_', '1', '-', 'A', 'B'],
];

/// An expression, the same for the wasm, and of what a text for it can be.
///
/// The wasm writes a short body of a repeat several times, and the first copy may
/// match nothing where a loop would end. The port does the same for each length,
/// see `port/notes/coloring.md`, so the wasm gets a body for which it does too.
({String pattern, String looped, List<String> letters}) _expressionOf(
  Rng rng, {
  bool isLooped = false,
}) {
  var pattern = isLooped ? _looped(rng) : _anyExpression(rng);
  final ignoresCase = pattern.contains('(?i');
  // A number behind the `1` is a level, which is not supported.
  pattern = pattern.replaceAll(RegExp(r'\(\?\(1[-+]\d'), '(?(1');
  if (ignoresCase) {
    // `[:alpha:]` has `s` and `ß`, see `port/notes/coloring.md`.
    pattern = pattern
        .replaceAll(_severalS, 'ss')
        .replaceAll(_apartS, 'k')
        .replaceAll('[:alpha:]', '[:digit:]');
  }
  return (
    pattern: pattern.replaceAll(_loop, ''),
    looped: pattern.replaceAll(_loop, _neverMatching),
    letters: [
      ..._letters,
      if (!ignoresCase || !_reference.hasMatch(pattern)) ...['ẞ', '\u212a'],
    ],
  );
}

/// Makes an expression. With `(?i)`, the parts of a look-behind have several
/// lengths for the wasm, which then looks at a wrong place for `\b`.
String _anyExpression(Rng rng) {
  while (true) {
    final result = switch (rng.below(16)) {
      0 || 1 => _Recursion(rng).expression(),
      2 => _limited(rng),
      _ => _Expression(rng).alternation(1 + rng.below(4)),
    };
    if (!result.contains('(?i') || !_boundaryBehind.hasMatch(result)) {
      return result;
    }
  }
}

/// Makes an expression that looks ahead where the text ends for a while: behind
/// `(?~|…)`, or in a group that a look-behind calls.
String _limited(Rng rng) {
  const parts = ['a', 'b', 'ab', r'\n', '[ab]', '.', 'a?', 'b*', '[^b]+', ''];
  const wanted = ['a', 'b', r'\n', r'$', r'\z', 'ab', r'b|$', r'$|a', r'a\n?'];
  String part() => _pick(rng, parts);
  final look = '(?${_pick(rng, const ['=', '!'])}${_pick(rng, wanted)})';
  if (rng.below(2) == 0) {
    final limit = _pick(rng, const ['b', r'\n', 'ab', 'a+b', r'a\n']);
    return '(?~|$limit)${part()}$look${part()}';
  }
  // Oniguruma leaves out rounds of a repeat at the start of a look-behind.
  final before = '${_pick(rng, const ['a', 'b', '[ab]', '(?:a|bb)'])}${part()}';
  final sign = _pick(rng, const ['=', '!']);
  return '($look${rng.below(4) == 0 ? '|a' : ''}){0}'
      '(?<$sign$before\\g<1>${rng.below(4) == 0 ? part() : ''})${part()}';
}

/// Makes a loop with rounds that can match nothing but change a group, which
/// something in the loop or behind it refers to.
String _looped(Rng rng) {
  String part(int depth) {
    const parts = [
      ...['a', 'b', '[^b]', '.', r'\G', '(?=a)', '', 'a?', 'b*'],
      ...[r'\1', r'\1b', r'b\1', '(?(1)a|b)', '(?(1)b)', r'(?~|\1b)'],
    ];
    if (depth == 0 || rng.below(3) > 0) return _pick(rng, parts);
    final body = [for (var i = 1 + rng.below(3); i > 0; i--) part(depth - 1)]
        .join(rng.below(2) == 0 ? '|' : '');
    return '${_pick(rng, const ['(?:', '(?>', '(?=', '(?i:'])}$body)';
  }

  // Of a short body the wasm makes copies, which are not a loop.
  final group = '(${part(1)}|${part(0)}|${part(0)}|-a|-b|-c|-_)';
  final body = switch (rng.below(4)) {
    0 => group,
    1 => '$group|${part(1)}',
    2 => '${part(1)}|$group',
    _ => '${part(1)}$group${part(1)}',
  };
  // With `{2}`, it does not take back what the group was.
  final count = _pick(rng, const ['*', '+', '{2,}', '{1,3}']);
  return '(?:$body)$count${_pick(rng, const ['', '?'])}'
      '${_pick(rng, const ['', 'a', 'b', r'\1', r'$'])}';
}

final _boundaryBehind = RegExp(r'\(\?<[=!][^)]*\\[bB]');

/// Makes an expression.
class _Expression(final Rng rng) {
  int _groups = 0;

  /// The groups that have ended. Only those are called or referred to if the
  /// expression has calls: for a group that runs once more within itself, the
  /// wasm mixes the new start with the old end. [_Recursion] makes such calls.
  final List<int> _closed = [];
  late final bool _hasCalls = rng.below(2) == 0;

  static const _texts = [
    ...['a', 'b', 'c', 'ab', 'ba', 'abc', 'x', r'\n', ' ', 'é', '日', '😀'],
    ...['ß', 's', 'ss', 'K', 'k', '_', '1', '-'],
  ];
  static const _sets = [
    ...['.', r'\w', r'\W', r'\s', r'\S', r'\d', '[ab]', '[^a]', r'[^ab\n]'],
    ...['[a-c]', '[[:alpha:]]', r'[^\s]', r'\h', r'\O', r'\N', '[éa]', '[^é]'],
    ...[
      r'[a\x80-\xff]',
      r'[^b\x80-\xff]',
      '[日-月]',
      r'\p{L}',
      r'\p{Lu}',
      r'[\w&&[^a]]',
      '[😀a]',
      '[ß]',
    ],
  ];
  static const _assertions = [
    ...['^', r'$', r'\b', r'\B', r'\A', r'\z', r'\Z', r'\G', r'\K'],
    ...['(?=a)', '(?!a)', '(?<=a)', '(?<!a)', '(?<=^|b)', r'(?=$|b)'],
  ];
  static const _counts = [
    ...['*', '+', '?', '*?', '+?', '??', '*+', '++', '?+', '{2}', '{1,2}'],
    ...[
      '{1}',
      '{1}*',
      '{1}?',
      '{0,2}?',
      '{2,}',
      '{,2}',
      '{2,1}',
      '{1,3}',
      '{2,}?',
    ],
  ];

  String alternation(int depth) => [
    sequence(depth),
    for (var i = rng.below(3); i > 0; i--)
      rng.below(12) == 0 ? '' : sequence(depth),
  ].join('|');

  String sequence(int depth) =>
      [for (var i = 1 + rng.below(3); i > 0; i--) _node(depth)].join();

  String _node(int depth) {
    final kind = rng.below(20);
    if (depth <= 0 || kind < 5) return _pick(rng, _texts);
    final inner = depth - 1;
    switch (kind) {
      case < 8:
        return _pick(rng, const [..._sets, r'b\R']);
      case < 10:
        return _pick(rng, _assertions);
      case < 13:
        return _repeat(_node(inner));
      case < 15:
        return sequence(inner);
      case 15:
        final group = ++_groups;
        final name = rng.below(4) == 0 ? '?<n$group>' : '';
        final body = alternation(inner);
        _closed.add(group);
        return '($name$body)';
      case 16:
        return '(?:${alternation(inner)})';
      case 17:
        return switch (rng.below(4)) {
          0 => '(?=${alternation(inner)})',
          1 => '(?!${alternation(inner)})',
          2 => '(?<=${_behind(inner)})',
          _ => '(?<!${_behind(inner)})',
        };
      case 18:
        return _special(inner);
      default:
        if (_groups == 0) return _pick(rng, _texts);
        if (!_hasCalls) return '\\${1 + rng.below(_groups)}';
        if (_closed.isEmpty) return _pick(rng, _texts);
        final group = _closed[rng.below(_closed.length)];
        return rng.below(2) == 0 ? '\\g<$group>' : '\\$group';
    }
  }

  String _special(int depth) => switch (rng.below(8)) {
    0 || 1 => '(?>${alternation(depth)})',
    2 => '(?i:${alternation(depth)})',
    3 when _groups > 0 =>
      'a(?(${1 + rng.below(_groups)})${sequence(depth)}|${sequence(depth)})',
    4 => 'a(?(${alternation(depth)})${sequence(depth)}|${sequence(depth)})',
    5 => '(?~${_pick(rng, _texts)}${_pick(rng, const ['', '', 'a*', '|b'])})',
    6 => '(?i)${sequence(depth)}',
    _ => '(?m:${alternation(depth)})',
  };

  /// What can stand in a look-behind, and what the wasm matches right there.
  String _behind(int depth) {
    // Beside something of several lengths the wasm looks at a wrong place.
    if (rng.below(6) == 0) {
      final texts = [
        for (var i = 1 + rng.below(3); i > 0; i--)
          _pick(rng, const ['', '', r'\b', r'\B']) +
              _pick(rng, rng.below(2) == 0 ? _texts : _sets),
      ];
      return [
        _pick(rng, const [r'\b', r'\B', '^']),
        ...texts,
      ].join('|');
    }
    return [for (var i = 1 + rng.below(3); i > 0; i--) _sequenceBehind(depth)]
        .join('|');
  }

  String _sequenceBehind(int depth) {
    final nodes = [
      for (var i = 1 + rng.below(3); i > 0; i--) _nodeBehind(depth),
    ];
    final areRepeats = nodes.every((node) => _isRepeat.hasMatch(node));
    if (nodes.length > 1 && areRepeats) nodes.add(_pick(rng, _texts));
    return nodes.join();
  }

  static final _isRepeat = RegExp(r'[*+?}]$');

  String _nodeBehind(int depth) => switch (rng.below(8)) {
    < 3 => _pick(rng, _texts),
    3 || 4 => _pick(rng, _sets),
    5 => _pick(rng, const ['^', r'$', r'\G', '(?<=a)']),
    6 => '${_pick(rng, _sets)}${_pick(rng, _counts)}',
    _ => '(?>${_pick(rng, _texts)}|${_pick(rng, _texts)})',
  };

  /// An assertion alone cannot be repeated.
  String _repeat(String node) {
    final count = _pick(rng, _counts);
    final end = _copied.contains(count) ? _loop : '';
    final body = switch (node) {
      // With that at the start, a scanner of one expression looks only where the
      // search begins.
      r'\O' => '[^\u0001]',
      _ when _isOne(node) => node,
      _ when _assertion.hasMatch(node) => '(?:a$node)',
      _ => '(?:$node$end)',
    };
    return '$body$count';
  }

  /// The counts with copies that can do something else than a loop.
  static const _copied = {'+', '+?', '{2}', '{2,}', '{2,}?'};

  static final _assertion = RegExp(r'^(?:[\^$]|\\[bBAzZGK]|\(\?<?[=!])');

  /// Whether a count behind [node] is one for all of it.
  static bool _isOne(String node) =>
      node.runes.length == 1 || _sets.contains(node);
}

/// Compares which of several expressions a scanner finds first in a line, in
/// searches one after the other as a grammar does them.
///
/// The expressions are those of [RegexScenario]. Left out are `\K` in a long line,
/// where the wasm goes by the start of the match and not by where it was tried,
/// calls and repeats of a group or in a look-behind there, for which one of the
/// two can need more steps than it has, and repeats of an absent function, which
/// take so many steps that one of the two gives up.
class RegexScannerScenario extends Scenario {
  const RegexScannerScenario();

  static final _notInLongLines = RegExp(
    r'\\K|\\g|\)[*+{]|\(\?~\(|\(\?<[=!].*(?:[*+]|,\}|\\[zZ])|\\[zZ].*\(\?<[=!]',
  );
  static final _repeatedAbsent = RegExp(r'\(\?~.*\)[*+{]');

  /// For each character more the ways of such an expression double, and the wasm
  /// finds nothing when they are more than 10 million.
  static final _repeatedRepeat = RegExp(r'[*+}].*\)[*+{]');

  @override
  String get name => 'regexScanner';

  @override
  Object? generate(Rng rng) {
    // The wasm looks in another way for matches in a long line. An expression
    // that calls itself often takes more steps than either side makes, and is
    // then out for the rest of the line only here.
    final isLong = rng.below(20) == 0;
    final patterns = <String>[];
    final forUpstream = <String>[];
    var letters = const <String>[];
    for (var i = 1 + rng.below(6); i > 0; i--) {
      var (:pattern, :looped, letters: all) = _expressionOf(rng);
      while (isLong && _notInLongLines.hasMatch(pattern) ||
          _repeatedAbsent.hasMatch(pattern) ||
          r'\g<1>'.allMatches(pattern).length > 5) {
        (:pattern, :looped, letters: all) = _expressionOf(rng);
      }
      patterns.add(pattern);
      forUpstream.add(looped);
      if (letters.isEmpty || all.length < letters.length) letters = all;
    }
    final length = isLong
        ? 1000 + rng.below(100)
        : rng.below(patterns.any(_repeatedRepeat.hasMatch) ? 12 : 24);
    final parts = [for (var i = length; i > 0; i--) _pick(rng, letters)];
    final text = parts.join();
    final searches = <Map<String, Object?>>[];
    var at = 0;
    for (var i = 1 + rng.below(8); i > 0; i--) {
      searches.add({
        'start': parts.take(at).join().length,
        'options': rng.below(6) == 0 ? rng.below(8) : 0,
      });
      // Now and then the same place again, and seldom one before it.
      at = switch (rng.below(10)) {
        0 => rng.below(length + 1),
        _ => (at + rng.below(4)).clamp(0, length),
      };
    }
    return {
      'patterns': patterns,
      if (forUpstream.join() != patterns.join()) 'upstream': forUpstream,
      'text': text,
      'searches': searches,
    };
  }

  @override
  Object? run(Object? input) {
    final {
      'patterns': patterns as List<Object?>,
      'text': text as String,
      'searches': searches as List<Object?>,
    } = input! as Map<String, Object?>;
    final Scanner scanner;
    try {
      scanner = Scanner([
        for (final pattern in patterns.cast<String>()) Expression(pattern),
      ]);
    } on FormatException {
      return 'not valid';
    }
    final line = ScannedLine()..start(text);
    final isAscii = text.codeUnits.every((unit) => unit < 0x80);
    return [
      for (final search in searches.cast<Map<String, Object?>>())
        switch (scanner.find(
          line,
          search['start']! as int,
          _optionsOf(search['options']! as int),
        )) {
          null => line.isGivenUp ? 'gave up' : null,
          final match => [
            match.index,
            for (var group = 0; group < match.groupCount; group++)
              _placeOf(
                group,
                (match.startOf(group), match.endOf(group)),
                text.length,
                isAscii: isAscii,
              ),
          ],
        },
    ];
  }
}

/// Makes an expression with a group that calls itself, out of what takes its
/// choices back or drops them.
class _Recursion(final Rng rng) {
  bool _isInAbsent = false;

  /// Whether it has `(?~|…)` or else `(?!…)`.
  late final bool _cutsText = rng.below(2) == 0;

  static const _parts = [
    ...['a', 'b', 'c', 'a?', 'b?', '[ab]', 'b*', '(?:ab|a)'],
  ];

  String expression() {
    while (true) {
      final result = '(${_alternation(3)})${_pick(rng, const ['', 'c?', 'b'])}';
      // A longer one can take more steps than either side makes.
      if (result.length <= 200) return result;
    }
  }

  String _alternation(int depth) =>
      [for (var i = 1 + rng.below(3); i > 0; i--) _sequence(depth)].join('|');

  String _sequence(int depth) =>
      [for (var i = 1 + rng.below(3); i > 0; i--) _node(depth)].join();

  String _node(int depth) => switch (depth == 0 ? 0 : rng.below(14)) {
    < 4 => _pick(rng, _parts),
    4 || 5 => '(?>${_alternation(depth - 1)})',
    6 => '(?=${_alternation(depth - 1)})',
    7 when !_cutsText => '(?!${_alternation(depth - 1)})',
    8 => '(${_alternation(depth - 1)})',
    9 => '(?:${_alternation(depth - 1)})${_pick(rng, const ['', '?'])}',
    _ when _isInAbsent => 'b',
    10 => _absent(depth),
    11 when _cutsText =>
      '(?~|${_pick(rng, const ['c', 'ab', 'bb'])})${_sequence(depth - 1)}',
    // A letter in front, so that the group does not begin with itself.
    _ => 'a\\g<1>${_pick(rng, const ['', 'b', 'c'])}',
  };

  String _absent(int depth) {
    _isInAbsent = true;
    final body = _alternation(depth - 1);
    _isInAbsent = false;
    return '(?~$body)';
  }
}

/// Compares which expressions are valid.
///
/// Left out is what Oniguruma knows and `port/notes/coloring.md` names as not
/// supported, because no grammar has it.
class RegexSyntaxScenario extends Scenario {
  const RegexSyntaxScenario();

  @override
  String get name => 'regexSyntax';

  static const _parts = [
    ...['a', 'b', '(', ')', '[', ']', '-', '^', r'$', '|', '*', '+', '?', '{'],
    ...['}', '{2}', '{,3}', '{1,2}', '{3,1}', r'\', r'\w', r'\d', r'\1', r'\2'],
    ...[r'\b', r'\x41', r'\x{41}', r'\x{41 42-43}', r'\u0041', r'\101', r'\0'],
    ...[r'\8', r'\cA', r'\M-a', r'\p{L}', r'\p{^Lu}', r'\P{^x}', '(?:', '(?='],
    ...['(?!', '(?<=', '(?<!', '(?>', '(?<n>', r'\k<n>', r'\g<n>', r'\g<1>'],
    ...[r'\g<0>', r'\k<-1>', '(?i)', '(?i:', '(?-i)', '(?x)', '(?mx:', ' '],
    ...['#', '\n', '(?#c)', '(?(1)', '(?(<n>)', '(?(', '(?~', '(?~|', '&&'],
    ...['[:alpha:]', '[:^digit:]', '[:foo:]', '[[:', 'ß', 'é', r'\xE3\x81\x82'],
    ...[r'\R', r'\K', r'\N', r'\O', r'\h', r'\G', r'\A', r'\o{101}', 'ss', ','],
    ...['1', ':', r'\Q', '(?W)', '(?P:', '[^', '[a-', '[]', r'\-'],
    ...[r'\x80', r'\xff', '日', r'\400', r'\o{8}', '{1}', r'\x{41-42}', '[a-['],
    ...[r'\x{41-42 }', r'\99999999999', r'\x{41-42-43}', '{0}'],
  ];

  @override
  Object? generate(Rng rng) {
    final expression = StringBuffer();
    var open = 0;
    for (var i = 1 + rng.below(9); i > 0; i--) {
      final part = _pick(rng, _parts);
      expression.write(part);
      if (part.startsWith('(')) open++;
      if (part == ')') open--;
    }
    if (open > 0 && rng.below(4) > 0) expression.write(')' * open);
    // Oniguruma takes a look-behind that calls what limits the text, but only
    // where that runs itself.
    final result = '$expression';
    return result.contains(r'\g') ? result.replaceAll('(?~|', '(?~') : result;
  }

  @override
  Object? run(Object? input) {
    try {
      readOniguruma(input! as String);
      return true;
    } on FormatException {
      return false;
    }
  }
}
