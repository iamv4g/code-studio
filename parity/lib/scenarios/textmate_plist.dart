import 'package:dextmate/src/plist.dart';

import '../scenario.dart';

/// Compares what is read from a property list.
///
/// Left out is what `port/notes/coloring.md` names as different on purpose: lists
/// that are not right, dates, and escapes that upstream does not read as XML does.
class TextmatePlistScenario extends Scenario {
  const TextmatePlistScenario();

  @override
  String get name => 'textmatePlist';

  @override
  Object? generate(Rng rng) => _Writer(rng).write();

  @override
  Object? run(Object? input) => [readPropertyList(input! as String)];
}

class _Writer(final Rng _rng) {
  T _pick<T>(List<T> list) => list[_rng.below(list.length)];

  String write() => [
    _pick(['', '', '\ufeff']),
    _pick(['', '<?xml version="1.0" encoding="UTF-8"?>', '<?a > b?>']),
    _space(),
    _pick(['', '<!DOCTYPE plist PUBLIC "a" "b">', '<!-- <dict> -->']),
    _space(),
    _pick(['', '<plist>', '<plist version="1.0">', '<plist\nversion="1.0">']),
    _space(),
    _value(3),
    _space(),
    _pick(['', '</plist>', '</plist >', '</ plist>']),
    _space(),
  ].join();

  String _space() => _pick([
    '',
    '',
    '\n',
    '\t ',
    '\r\n  ',
    ' <!-- <key>a</key> - > -- --> ',
    '<!---->',
  ]);

  String _value(int depth) => switch (_rng.below(depth == 0 ? 7 : 11)) {
    0 || 1 => _element('string', _text()),
    2 => _element(
      'integer',
      '${_pick(['', ' ', '+', '0'])}${_rng.below(999)}${_pick(['', '.7', 'x'])}',
    ),
    // None is whole: those are written in another way by the two languages.
    3 => _element(
      'real',
      '${_pick(['', '-', '\n'])}${_pick(['', '7'])}.5${_pick(['', 'e0', 'E-2', 'e', ' f'])}',
    ),
    4 => _element('data', _pick(['', 'AAEC', '\n\tAAEC\n'])),
    5 || 6 => _pick([
      '<true/>',
      '<false/>',
      '<true />',
      '<false></false>',
      '<true>x</true>',
      '<string/>',
      '<dict/>',
      '<array />',
    ]),
    7 || 8 => [
      _pick(['<dict>', '<dict >', '< dict>']),
      for (var i = _rng.below(5); i > 0; i--) ...[
        _space(),
        _element('key', _pick(['name', 'match', 'a b', '', '&lt;', 'a1'])),
        _space(),
        _value(depth - 1),
      ],
      _space(),
      _pick(['</dict>', '</dict >', '</ dict>', '</dicts>']),
    ].join(),
    _ => [
      '<array>',
      for (var i = _rng.below(5); i > 0; i--) ...[_space(), _value(depth - 1)],
      _space(),
      '</array>',
    ].join(),
  };

  String _element(String name, String text) => [
    '<$name${_pick(['', '', ' '])}>',
    text,
    '</${_pick([name, name, '$name ', 'string'])}>',
  ].join();

  String _text() => [
    for (var i = _rng.below(5); i > 0; i--)
      _pick([
        'a',
        ' ',
        '\n',
        '>',
        '/',
        '<a>',
        'é',
        '\ud83d\ude00',
        '&lt;',
        '&gt;',
        '&amp;',
        '&amp;lt;',
        '&quot;',
        '&apos;',
        '&nbsp;',
        '&',
        '&#65;',
        '&#x3c;',
        '&#x1f600;',
        '&#;',
      ]),
  ].join();
}
