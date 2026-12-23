import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model/text_model_search.dart';

import '../scenario.dart';

/// Covers `textModelSearch.ts`, with a model that has only a text.
class TextModelSearchScenario extends Scenario {
  const TextModelSearchScenario();

  static const _texts = [
    ...['a', 'a', 'b', 'A', 'ab', 'foo', ' ', '.', '\n', '\n', '\n', '1'],
    ...['😀', 'é', 'É', '\u10d0', '\u1c90', '漢'],
  ];

  static const _patterns = [
    ...['a', 'b', '^', r'$', '^a', r'b$', '.*', 'a*', '()', r'\d*', r'\bab'],
    ...[r'\n', r'a\n', r'\nb', r'\W', r'\W+', r'^.*\n', r'(a)|(b)\n', r'\r'],
    ...['(a)(b)?', '(?<=a)b', '(', '[', r'\', r'\\n', r'a\\', '[^x]\n', '.'],
    ...[r'\u{1f600}', r'^$', r'\s', r'^\s*$', '(?=a)', '😀', 'é', '\u10d0'],
  ];

  static const _separators = [null, null, '', kUsualWordSeparators, 'b '];

  @override
  String get name => 'textModelSearch';

  static String _text(Rng rng, int max) => [
    for (var i = rng.below(max + 1); i > 0; i--)
      _texts[rng.below(_texts.length)],
  ].join();

  @override
  Object? generate(Rng rng) => {
    'text': _text(rng, 24),
    'crlf': rng.below(2) == 0,
    'searches': [
      for (var i = 0; i < 6; i++)
        {
          'isRegex': rng.below(3) > 0,
          'pattern': rng.below(3) > 0
              ? _patterns[rng.below(_patterns.length)]
              : _text(rng, 2),
          'matchCase': rng.below(2) == 0,
          'separators': _separators[rng.below(_separators.length)],
          'capture': rng.below(2) == 0,
          'limit': rng.below(3) == 0 ? 1 + rng.below(4) : 1000,
          'from': rng.below(1000000),
          'to': rng.below(1000000),
        },
    ],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final model = _TextModel(input['text']! as String);
    model.buffer.setEol(input['crlf']! as bool ? '\r\n' : '\n');
    return [
      for (final search in input['searches']! as List<Object?>)
        _search(model, search! as Map<String, Object?>),
    ];
  }

  static Object? _search(_TextModel model, Map<String, Object?> input) {
    final pattern = input['pattern']! as String;
    final params = SearchParams(
      pattern,
      isRegex: input['isRegex']! as bool,
      matchCase: input['matchCase']! as bool,
      wordSeparators: input['separators'] as String?,
    );
    final data = params.parseSearchRequest();
    final search = TextModelSearch(model);
    final captureMatches = input['capture']! as bool;
    final from = _position(model, input['from']! as int);
    final to = _position(model, input['to']! as int);
    List<FindMatch> find(Range range) => search.findMatches(
      params,
      range,
      captureMatches: captureMatches,
      limitResultCount: input['limit']! as int,
    );

    return [
      isMultilineRegexSource(pattern),
      data?.simpleSearch,
      data?.regex.isMultiLine,
      data?.wordSeparators != null,
      find(model.fullModelRange).map(_describe).toList(),
      find(Range.fromPositions(from, to)).map(_describe).toList(),
      _describe(
        search.findNextMatch(params, from, captureMatches: captureMatches),
      ),
      _describe(
        search.findPreviousMatch(params, from, captureMatches: captureMatches),
      ),
    ];
  }

  static Position _position(_TextModel model, int number) {
    final lineNumber = 1 + number % model.lineCount;
    return Position(
      lineNumber,
      1 + number ~/ 1000 % model.buffer.getLineMaxColumn(lineNumber),
    );
  }

  static Object? _describe(FindMatch? match) =>
      match == null ? null : ['${match.range}', match.matches];
}

class _TextModel(String text) implements ITextModel {
  final ITextBuffer buffer = createTextBufferFactory(text).create(.lf);

  @override
  int get lineCount => buffer.lineCount;

  @override
  String get eol => buffer.eol;

  @override
  Range get fullModelRange =>
      Range(1, 1, lineCount, buffer.getLineLength(lineCount) + 1);

  @override
  String getLineContent(int lineNumber) => buffer.getLineContent(lineNumber);

  @override
  String getValueInRange(
    Range range, [
    EndOfLinePreference eol = .textDefined,
  ]) => buffer.getValueInRange(range, eol);

  @override
  int getOffsetAt(Position position) =>
      buffer.getOffsetAt(position.lineNumber, position.column);

  @override
  Position getPositionAt(int offset) => buffer.getPositionAt(offset);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
