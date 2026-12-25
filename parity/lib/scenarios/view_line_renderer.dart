import 'dart:typed_data';

import 'package:donaco/src/base/common/strings.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/core/ranges/offset_range.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:donaco/src/editor/common/view_layout/line_decorations.dart';
import 'package:donaco/src/editor/common/view_layout/view_line_html.dart';
import 'package:donaco/src/editor/common/view_layout/view_line_renderer.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';

import '../scenario.dart';

/// Covers `viewLineRenderer.ts`: the HTML of a line, the place of each
/// character in it and the way back.
class ViewLineRendererScenario extends Scenario {
  const ViewLineRendererScenario();

  static const _plain = ['a', 'b', 'foo', ' ', ' ', '  ', '\t', '<', '&', '>'];

  static const _any = [
    ..._plain,
    ...['ế', 'e\u0323\u0302', '😀', '\ud83d', '\ude00', '漢', '。', 'あ\u0301'],
    ...['\u0000', '\u0001', '\u001b', '\u007f', '\ufeff', '\u2028', '\u2029'],
    ...['\u0085', '\u061c', '\u200e', '\u202a', '\u202e', '\u2066', '\u2069'],
  ];

  static const _rtl = ['א', 'שלום', 'العربية', '\u200f', ' ', '\t', 'a', '漢'];

  static const _indents = ['', '', '  ', '    ', '\t', '\t\t', ' \t', '      '];

  @override
  String get name => 'viewLineRenderer';

  @override
  Object? generate(Rng rng) {
    final kind = rng.below(6);
    final parts = switch (kind) {
      0 || 1 => _plain,
      2 => [..._any, ..._rtl],
      _ => _any,
    };
    final text = rng.below(20) == 0
        ? ''
        : [
            _indents[rng.below(_indents.length)],
            for (var i = rng.below(rng.below(5) == 0 ? 120 : 20); i > 0; i--)
              parts[rng.below(parts.length)],
            _indents[rng.below(_indents.length)],
          ].join();
    final ends = {
      for (var i = rng.below(6); i > 0; i--) 1 + rng.below(text.length + 1),
    }.where((end) => end < text.length).toList()..sort();
    final whitespace = rng.below(5);
    final whitespaceEnd = firstNonWhitespaceIndex(text);
    // The indentation that a wrapped line has in front has only white space.
    final indent = rng.below(3) == 0
        ? rng.below((whitespaceEnd == -1 ? text.length : whitespaceEnd) + 1)
        : 0;
    // A wrapped line can start at a quarter of a column. Its indentation has
    // only spaces then; with tabs upstream counts one character more than it
    // writes.
    final hasQuarters = !text.substring(0, indent).contains('\t');
    return {
      'text': text,
      'monospace': rng.below(2) == 0,
      'arrow': rng.below(2) == 0,
      'continues': rng.below(2) == 0,
      'indent': indent,
      'tokens': [
        for (final end in ends) [end, rng.below(40)],
        [text.length, rng.below(40)],
      ],
      'decorations': [
        if (rng.below(2) == 0)
          for (var i = 1 + rng.below(4); i > 0; i--)
            [
              1 + rng.below(text.length + 1),
              rng.below(3) == 0 ? 0 : rng.below(8),
              'd$i',
              rng.below(5),
            ],
      ],
      'tabSize': 1 + rng.below(8),
      'startColumn': rng.below(3) == 0
          ? rng.below(40) / (hasQuarters ? 4 : 1)
          : 0,
      'space': rng.below(2) == 0 ? 7 : 7.21875,
      'middot': const [7, 7.21875, 7.5, 6][rng.below(4)],
      'wsmiddot': const [7, 7.21875, 7.25, 6.5][rng.below(4)],
      'stopAfter': switch (rng.below(8)) {
        // With 0 upstream may throw, or say that a character is in part -1.
        0 => 1 + rng.below(text.length + 1),
        1 => 10000,
        _ => -1,
      },
      'whitespace': whitespace,
      'controls': rng.below(2) == 0,
      'ligatures': rng.below(3) == 0,
      'selections': whitespace == 2 && rng.below(4) > 0
          ? _selections(rng, indent, text.length)
          : null,
      'newLine': rng.below(3) == 0,
      'twoCells': rng.below(3) == 0,
      'partLength': 1 + rng.below(8),
    };
  }

  /// Selections as the view gives them: with characters, and not in the
  /// indentation of a wrapped line.
  static List<List<int>> _selections(Rng rng, int indent, int length) {
    final result = <List<int>>[];
    for (var start = indent + rng.below(4); start < length;) {
      final end = start + 1 + rng.below(6);
      result.add([start, end]);
      start = end + rng.below(6);
    }
    return rng.below(3) == 0 ? result.reversed.toList() : result;
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final text = input['text']! as String;
    double number(String name) => (input[name]! as num).toDouble();
    bool flag(String name) => input[name]! as bool;
    final line = RenderLineInput(
      useMonospaceOptimizations: flag('monospace'),
      canUseHalfwidthRightwardsArrow: flag('arrow'),
      lineContent: text,
      continuesWithWrappedLine: flag('continues'),
      isBasicAscii: isBasicAscii(text),
      containsRtl: containsRtl(text),
      fauxIndentLength: input['indent']! as int,
      lineTokens: LineTokens(
        Uint32List.fromList([
          for (final token
              in (input['tokens']! as List<Object?>).cast<List<Object?>>()) ...[
            token[0]! as int,
            (token[1]! as int) << kForegroundOffset,
          ],
        ]),
        text,
        const _Codec(),
      ),
      lineDecorations: [
        for (final decoration
            in (input['decorations']! as List<Object?>).cast<List<Object?>>())
          LineDecoration(
            decoration[0]! as int,
            (decoration[0]! as int) + (decoration[1]! as int),
            decoration[2]! as String,
            InlineDecorationType.values[decoration[3]! as int],
          ),
      ],
      tabSize: input['tabSize']! as int,
      startVisibleColumn: number('startColumn'),
      spaceWidth: number('space'),
      middotWidth: number('middot'),
      wsmiddotWidth: number('wsmiddot'),
      stopRenderingLineAfter: input['stopAfter']! as int,
      renderWhitespace: RenderWhitespace.values[input['whitespace']! as int],
      renderControlCharacters: flag('controls'),
      fontLigatures: flag('ligatures'),
      selectionsOnLine: (input['selections'] as List<Object?>?)
          ?.cast<List<Object?>>()
          .map((range) => OffsetRange(range[0]! as int, range[1]! as int))
          .toList(),
      textDirection: null,
      verticalScrollbarSize: 14,
      renderNewLineWhenEmpty: flag('newLine'),
      useTwoCellFullwidthCharacters: flag('twoCells'),
    );
    final rendered = line.render();
    final mapping = rendered.characterMapping;
    return [
      rendered.toHtml(),
      [
        for (final (part, char, offset) in mapping.inflate())
          [part, char, offset],
      ],
      (rendered.hasForeignElementsBefore ? 1 : 0) +
          (rendered.hasForeignElementsAfter ? 2 : 0),
      line.isLtr,
      for (var column = 0; column <= mapping.length + 1; column++)
        '${mapping.getPartPosition(column)}',
      for (var part = 0; part < 4; part++)
        [
          for (var char = 0; char < 10; char++)
            mapping.getColumn(
              PartPosition(part, char),
              input['partLength']! as int,
            ),
        ],
    ];
  }
}

class const _Codec() implements ILanguageIdCodec {
  @override
  LanguageId encodeLanguageId(String languageId) => const LanguageId(1);

  @override
  String decodeLanguageId(LanguageId languageId) => 'plaintext';
}
