import 'package:donaco/src/base/common/extpath.dart';
import 'package:donaco/src/base/common/glob.dart';

import '../scenario.dart';

/// Covers `match` and `splitGlobAware` of `glob.ts` and `isEqualOrParent` of
/// `extpath.ts`, with the conventions of Linux and macOS for paths.
///
/// Most paths are made from their pattern, so that about half of them match.
/// The cases of [_atLimit] are about the length at which upstream gives up.
///
/// Letters whose upper case the VM does not know are left out, see
/// `port/notes/base.md`, and so is a base without a value for `ignoreCase`,
/// where the result depends on the system.
class GlobScenario extends Scenario {
  const GlobScenario();

  @override
  String get name => 'glob';

  static const _names = [
    'a', 'b', 'A', 'ab', 'foo', '.js', '.', '-', '_', '1', ' ', '(', '+', //
    '!', '^', ',', r'\', 'k', 'K', '\u212a', 's', '\u017f', '\u03a3', '\u03c2',
    '\u03c3', '\u00e9', '\u00c9', '\u00b5', '\u03bc', '\u00df', '\ud83d\ude00',
    '\ude00', '\ud83d', '\n', '\u2028', '\u0130', '\u0131',
  ];

  static const _signs = [
    '*', '**', '?', '{', '}', '[', ']', '/', '/', ',', '-', '!', '^', '..', //
    '**/', '/**', '{,', '[]', '[!', '[^',
  ];

  static String _pick(Rng rng, List<String> list) =>
      list[rng.below(list.length)];

  static String _name(Rng rng) => _pick(rng, _names);

  static String _separator(Rng rng) => rng.below(5) == 0 ? r'\' : '/';

  /// A part of a pattern and a text that it should match.
  static (String, String) _part(Rng rng, [int depth = 0]) {
    switch (rng.below(16)) {
      case < 6:
        final name = _name(rng);
        return (name, name);
      case 6 || 7:
        return ('*', _pick(rng, const ['', 'a', 'foo.b', '\n', '\u03a3']));
      case 8:
        return ('?', _name(rng));
      case 9 || 10:
        return ('/', _separator(rng));
      case 11:
        final name = _name(rng);
        return _pick(rng, const ['', '!', '^']) == ''
            ? ('[$name${_name(rng)}]', name)
            : ('[!$name-${_name(rng)}]', _name(rng));
      case 12:
        return (
          _pick(rng, const ['[a-c]', '[0-9_]', '[\u00b5-\u03c0]', '[]-]']),
          _pick(rng, const ['b', 'B', '5', ']', '-', '\u00d7', '\u039c']),
        );
      case 13 when depth == 0:
        final choices = [
          for (var i = 1 + rng.below(3); i > 0; i--) _parts(rng, depth: 1),
        ];
        return (
          '{${choices.map((choice) => choice.$1).join(',')}}',
          choices[rng.below(choices.length)].$2,
        );
      case 14:
        return ('**/', _folders(rng));
      default:
        return ('/**', _pick(rng, const ['', '/', '/a', r'\a/b/', '/a/b']));
    }
  }

  static String _folders(Rng rng) =>
      [for (var i = rng.below(3); i > 0; i--) '${_name(rng)}${_separator(rng)}']
          .join();

  static (String, String) _parts(Rng rng, {int depth = 0}) {
    final parts = [
      for (var i = 1 + rng.below(4); i > 0; i--) _part(rng, depth),
    ];
    return (parts.map((p) => p.$1).join(), parts.map((p) => p.$2).join());
  }

  static (String, String) _patternAndPath(Rng rng) {
    switch (rng.below(8)) {
      case 0:
        // Anything
        return (
          [
            for (var i = rng.below(8); i > 0; i--)
              rng.below(2) == 0 ? _name(rng) : _pick(rng, _signs),
          ].join(),
          '${_folders(rng)}${_name(rng)}',
        );
      case 1 || 2:
        // The forms that upstream compares without an expression
        const words = ['a', 'foo', 'b.js', '.x', 'K-1', 'a_b'];
        final word = _pick(rng, words);
        final other = _pick(rng, words);
        final folders = _folders(rng);
        final (pattern, path) = switch (rng.below(9)) {
          0 => ('**/*.$word', '$folders$other.$word'),
          1 => ('**/$word/', '$folders$word'),
          2 => ('{**/$other,**/*.$word,**/x/}', '$folders$other.$word'),
          3 => ('{**/$other,**/$word/}', '$folders$word'),
          4 => ('**/$other/$word', '$folders$other${_separator(rng)}$word'),
          5 => ('$other/$word/', '$other${_separator(rng)}$word'),
          6 => ('**/*.{$other,$word}', '$folders$other.$word'),
          7 => ('$other/$word/ x', '$other${_separator(rng)}$word\\ x'),
          _ => ('{$other/$word,( \\$word/}', '( \\$word'),
        };
        // The Kelvin sign is a k for some of the forms.
        return (
          pattern,
          rng.below(4) == 0 ? path.replaceAll('K', '\u212a') : path,
        );
      case 3:
        return _parts(rng, depth: 1);
      default:
        final (pattern, path) = _parts(rng);
        return rng.below(2) == 0
            ? ('**/$pattern', '${_folders(rng)}$path')
            : (pattern, path);
    }
  }

  /// A pattern for which upstream makes an expression with a length around the
  /// 8192 characters that it allows.
  static (String, String) _atLimit(Rng rng) {
    // With the length of the expression and a text that matches
    const parts = [
      ('?', 6, 'x'), ('/', 5, '/'), ('.', 2, '.'), ('[a-c]', 5, 'b'), //
      ('[!a.]', 6, 'b'), ('{b,c.}', 9, 'c.'), ('**/', 24, 'x/'), ('}', 4, ''),
      ('[*-]', 5, '-'), ('{,?}', 11, ''),
    ];
    final pattern = StringBuffer('a');
    final path = StringBuffer('a');
    var length = 1;
    for (var i = rng.below(12); i > 0; i--) {
      final (part, size, text) = parts[rng.below(parts.length)];
      // `**` is only one between two slashes.
      final before = part == '**/' ? '/' : 'a';
      pattern.write('$before$part');
      path.write('$before$text');
      length += size + (part == '**/' ? 5 : 1);
    }
    final (end, size, text) = const [
      ('*', 8, ''), ('/**', 37, '/x'), ('/**/*', 5 + 24 + 8, '/'), //
    ][rng.below(3)];
    final fill = 'a' * (8190 + rng.below(5) - size - length);
    return ('$pattern$fill$end', '$path$fill$text');
  }

  @override
  Object? generate(Rng rng) {
    final (pattern, path) = rng.below(60) == 0
        ? _atLimit(rng)
        : _patternAndPath(rng);
    final base = rng.below(4) == 0
        ? '${_pick(rng, const ['', '/', 'A/', '/..'])}'
              '${_folders(rng)}${rng.below(2) == 0 ? _name(rng) : ''}'
        : null;
    return {
      'pattern': pattern,
      'base': base,
      'paths': [
        for (final changed in [path, _change(rng, path), _change(rng, path)])
          base == null || rng.below(4) == 0
              ? changed
              : '${rng.below(3) == 0 ? base.toUpperCase() : base}'
                    '${_pick(rng, const ['/', '/', '', '//'])}$changed',
      ],
    };
  }

  /// Puts a character into [path] or takes one away.
  static String _change(Rng rng, String path) {
    final at = rng.below(path.length + 1);
    return rng.below(2) == 0 || at == path.length
        ? path.replaceRange(at, at, rng.below(2) == 0 ? '/' : _name(rng))
        : path.replaceRange(at, at + 1, '');
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final text = input['pattern']! as String;
    final base = input['base'] as String?;
    final pattern = GlobPattern(text, base: base);
    return {
      'paths': [
        for (final path in (input['paths']! as List<Object?>).cast<String>())
          [
            for (final ignoreCase in [false, true]) ...[
              pattern.matches(path, ignoreCase: ignoreCase),
              if (base != null)
                isEqualOrParent(path, base, ignoreCase: ignoreCase),
            ],
            if (base == null) pattern.matches(path),
          ],
      ],
      'split': [splitGlobAware(text, '/'), splitGlobAware(text, ',')],
    };
  }
}
