import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model_search.dart';
import 'package:donaco/src/editor/contrib/find/browser/replace_pattern.dart';
import 'package:test/test.dart';

import '../../../../test/common/test_text_model.dart';

void main() {
  test('finds and replaces the same as in the text of an editor', () {
    final random = Random(20261231);
    T one<T>(List<T> list) => list[random.nextInt(list.length)];
    const pieces = [
      ...['a', '(b)', '.', '^', r'$', r'\s', r'\n', r'\W', '[^a]', r'(\w)'],
      ...[r'\r', '(?<=a)', r'(?=\n)', '😀', '|'],
    ];
    const replacements = ['x', r'<$1>', r'\u$&', r'$2\n', ''];
    var found = 0;
    for (var round = 0; round < 150; round++) {
      final model = createTextModel(
        [
          for (var i = random.nextInt(12); i >= 0; i--)
            [
              for (var j = random.nextInt(6); j > 0; j--)
                one(['a', 'b', ' ', 'B', '😀', '\u2028', '.']),
            ].join(),
        ].join(one(['\n', '\r\n'])),
      );
      addTearDown(model.dispose);
      for (var i = 0; i < 10; i++) {
        final pattern = [
          for (var j = 1 + random.nextInt(3); j > 0; j--)
            '${one(pieces)}${one(['', '', '*', '+', '?'])}',
        ].join();
        final params = SearchParams(
          pattern,
          isRegex: true,
          matchCase: random.nextBool(),
          wordSeparators: one([null, ' .']),
        );
        Position place() => model.validatePosition(
          model.getPositionAt(random.nextInt(model.getValueLength() + 1)),
        );
        final a = place();
        final b = place();
        final scopes = [
          one([
            model.fullModelRange,
            a.isBefore(b)
                ? Range.fromPositions(a, b)
                : Range.fromPositions(b, a),
          ]),
        ];
        final replacement = parseReplaceString(one(replacements));
        final preserveCase = random.nextBool();
        ExpressionSearch search({int? onlyAt}) => ExpressionSearch(
          params,
          text: model.getValue(),
          scopes: [
            for (final scope in scopes)
              (
                model.getOffsetAt(scope.startPosition),
                model.getOffsetAt(scope.endPosition),
              ),
          ],
          replacement: replacement,
          preserveCase: preserveCase,
          onlyAt: onlyAt,
        );
        List<String> said(FoundPlaces places) => [
          for (var i = 0; i < places.length; i++)
            '${model.getPositionAt(places.starts[i])} '
                '${model.getPositionAt(places.ends[i])} '
                '${places.replacements![i]}',
        ];
        final expected = [
          for (final FindMatch(:range, :matches)
              in TextModelSearch(model).findMatches(
                params,
                scopes.single,
                captureMatches: true,
                limitResultCount: 1 << 30,
              ))
            '${range.startPosition} ${range.endPosition} '
                '${replacement.buildReplaceString(matches, preserveCase: preserveCase)}',
        ];
        final places = search().run();
        expect(
          said(places),
          expected,
          reason: '${params.searchString} in "${model.getValue()}"',
        );
        if (expected.isEmpty) continue;
        found++;
        final index = random.nextInt(expected.length);
        expect(said(search(onlyAt: places.starts[index]).run()), [
          expected[index],
        ]);
      }
    }
    expect(found, greaterThan(300));
  });

  test('counts both signs of each line break, also of empty lines', () {
    final places = const ExpressionSearch(
      SearchParams(
        r'b|\nz',
        isRegex: true,
        matchCase: true,
        wordSeparators: null,
      ),
      text: 'a\r\n\r\n\r\nb\r\n\r\nb',
      scopes: [(0, 13)],
    ).run();
    expect([places.starts[0], places.ends[0]], [7, 8]);
    expect([places.starts[1], places.ends[1]], [12, 13]);
    expect(places.length, 2);
  });

  test('ends where the part ends', () {
    final places = const ExpressionSearch(
      SearchParams('a', isRegex: true, matchCase: true, wordSeparators: null),
      text: 'a\na\na',
      scopes: [(0, 1), (2, 3)],
    ).run();
    expect([places.starts[0], places.starts[1], places.length], [0, 2, 2]);
  });

  test('keeps the case of a match only if it is asked to', () {
    List<String>? replace({bool? preserveCase}) {
      const params = SearchParams(
        'foo',
        isRegex: true,
        matchCase: false,
        wordSeparators: null,
      );
      final replacement = parseReplaceString('bar');
      return (preserveCase == null
              ? ExpressionSearch(
                  params,
                  text: 'FOO',
                  scopes: [(0, 3)],
                  replacement: replacement,
                )
              : ExpressionSearch(
                  params,
                  text: 'FOO',
                  scopes: [(0, 3)],
                  replacement: replacement,
                  preserveCase: preserveCase,
                ))
          .run()
          .replacements;
    }

    expect(replace(), ['bar']);
    expect(replace(preserveCase: false), ['bar']);
    expect(replace(preserveCase: true), ['BAR']);
  });

  test('keeps many places', () {
    final places = const ExpressionSearch(
      SearchParams('a', isRegex: true, matchCase: true, wordSeparators: null),
      text: '',
      scopes: [],
    ).run();
    expect((places.length, places.replacements), (0, null));
    for (var i = 0; i < 40000; i++) {
      places.starts.add(3 * i);
      places.ends.add(3 * i + 2);
    }
    expect((places.length, places.starts[39999]), (40000, 119997));
    for (final place in [0, 1, 3, 49151, 49152, 49153, 119997, 200000]) {
      expect(places.countStartsBefore(place), min(40000, (place + 2) ~/ 3));
      expect(places.countEndsUpTo(place), min(40000, (place + 1) ~/ 3));
    }
  });
}
