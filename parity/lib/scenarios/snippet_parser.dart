import 'package:donaco/src/editor/contrib/snippet/browser/snippet_parser.dart';
import 'package:donaco/src/editor/contrib/snippet/browser/snippet_transform.dart';

import '../scenario.dart';

/// Covers what a snippet is read as, and what it makes of variables and transforms.
class SnippetParserScenario extends Scenario {
  const SnippetParserScenario();

  static const _texts = [
    ...['a', 'foo', 'Bar', ' ', '\n', '\t', '12', '(', '"', '<b>', 'ß', '😀'],
    ...[r'$', '{', '}', r'\', '/', '|', ',', ':', '+', '-', '?'],
    ...[r'\$', r'\}', r'\\', r'\,', r'\|', r'\/', r'$$', r'${', '}}'],
  ];

  static const _patterns = [
    ...['', 'a', '.', '.*', '(.*)', '^(.)|-(.)', r'(\w+)[-_ ]?', r'\s+'],
    ...['[a-z]', r'(a)|(b)', r'(.)(.*)$', r'o\/b', 'B', '(', r'\b', 'x?'],
    r'(?:o)(o)?',
  ];

  static const _flags = [
    ...['', 'g', 'i', 'gi', 'm', 'gm', 'u', 's', 'y', 'gy', 'z'],
  ];

  static const _names = [
    ...['upcase', 'downcase', 'capitalize', 'pascalcase', 'camelcase'],
    ...['kebabcase', 'snakecase', 'nothing'],
  ];

  static const _variables = ['FOO', 'Bar1', '_x', 'NONE'];

  static const _words = [
    ...['a', 'foo', 'Bar', 'HTML', 'fooBar', '-', '_', ' ', '1', '.', '/'],
    ...['\n', 'đ', 'Ế', 'ß', 'Σ', 'ς', '中', '😀', '𐐀', 'XML2', 'oo', 'b'],
    ...['#', '+', 'A'],
  ];

  static final _numbers = RegExp(r'\$\{?\d');

  @override
  String get name => 'snippetParser';

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    String text(int max) =>
        [for (var i = rng.below(max); i > 0; i--) pick(_texts)].join();
    String format() => switch (rng.below(8)) {
      0 => '\$${rng.below(4)}',
      1 => '\${${rng.below(4)}}',
      2 || 3 => '\${${rng.below(3)}:/${pick(_names)}}',
      4 => '\${${rng.below(3)}:+${text(3)}}',
      5 => '\${${rng.below(3)}:${rng.below(2) == 0 ? '-' : ''}${text(3)}}',
      6 => '\${${rng.below(3)}:?${text(3)}:${text(3)}}',
      _ => text(3),
    };
    String transform() =>
        '/${pick(_patterns)}/'
        '${[for (var i = rng.below(4); i > 0; i--) format()].join()}'
        '/${pick(_flags)}';
    String options() =>
        [for (var i = rng.below(4); i >= 0; i--) text(3)].join(',');
    String parts(int depth) {
      final result = StringBuffer();
      for (var i = rng.below(depth == 0 ? 2 : 5); i >= 0; i--) {
        final what = rng.below(depth == 0 ? 5 : 11);
        // Few numbers, so that they often are the same.
        final name = rng.below(3) == 0
            ? pick(_variables)
            : '${rng.below(rng.below(10) == 0 ? 20 : 5)}';
        result.write(switch (what) {
          0 || 1 => text(3),
          2 => '\$$name',
          3 => '\${$name}',
          4 => '\${$name|${options()}|}',
          5 || 6 || 7 || 8 => '\${$name:${parts(depth - 1)}}',
          _ => '\${$name${transform()}}',
        });
      }
      return result.toString();
    }

    var template = parts(3);
    if (rng.below(6) == 0) {
      template = template.substring(0, rng.below(template.length + 1));
    }
    // Where placeholders need each other upstream can take for ever.
    while (_numbers.allMatches(template).length > 14 ||
        SnippetParser().parse(template).placeholders.length > 30) {
      template = template.substring(0, template.length ~/ 2);
    }
    return {
      'template': template,
      'insert': rng.below(3) == 0,
      'enforce': rng.below(6) == 0,
      'values': [
        for (var i = 0; i < 3; i++)
          [for (var j = rng.below(6); j > 0; j--) pick(_words)].join(),
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final template = input['template']! as String;
    final values = (input['values']! as List).cast<String>();
    final snippet = SnippetParser().parse(
      template,
      insertFinalTabstop: input['insert']! as bool,
      enforceFinalTabstop: input['enforce']! as bool,
    );
    final copy = snippet.clone();
    final result = [
      _describe(snippet),
      snippet.text,
      _describePlaces(snippet),
      snippet.toTextmateString(),
      SnippetParser.escape(template),
      SnippetParser.asInsertText(template),
      SnippetParser.guessNeedsClipboard(template),
      _describe(snippet.rightMostDescendant),
      [
        for (final placeholder in snippet.placeholders)
          for (final value in values)
            if (placeholder.transform case final transform?)
              TransformRunner().run(transform, value),
      ],
    ];
    copy.resolveVariables(_Values(values));
    return [...result, _describe(copy), copy.text, _describePlaces(copy)];
  }

  Object _describePlaces(TextmateSnippet snippet) => [
    for (final (:placeholder, :start, :end) in snippet.placeholderPlaces)
      [
        placeholder.index,
        start,
        end,
        snippet.offsetOf(placeholder),
        [for (final outer in placeholder.enclosingPlaceholders) outer.index],
      ],
  ];

  Object _describe(Marker marker) {
    final children = [for (final child in marker.children) _describe(child)];
    return switch (marker) {
      Text(:final value) => value,
      Choice(:final options) => {'options': options, 'length': marker.length},
      Placeholder(:final index, :final transform) => [
        index,
        transform?.toTextmateString(),
        children,
      ],
      Variable(:final name, :final transform) => [
        name,
        transform?.toTextmateString(),
        children,
      ],
      TextmateSnippet() => children,
    };
  }
}

class const _Values(final List<String> _values) implements IVariableResolver {
  @override
  String? resolve(Variable variable) => switch (variable.name) {
    'FOO' => _values[0],
    'Bar1' => _values[1],
    '_x' => _values[2],
    _ => null,
  };
}
