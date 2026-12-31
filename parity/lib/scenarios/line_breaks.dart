import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/config/font_info.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_model/monospace_line_breaks_computer.dart';

import '../scenario.dart';

/// Covers `monospaceLineBreaksComputer.ts`, each time without the breaks of
/// before.
class LineBreaksScenario extends Scenario {
  const LineBreaksScenario();

  /// Texts that are nearly always wrapped in the same way as code.
  static const _narrow = [
    ...['a', 'b', 'cd', 'foo', ' ', ' ', ' ', '  ', '(', ')', '((', ').'],
    ...['.', ',', '=', '"', '£', 'ế', 'tổng', '…', '’', '“', '-', '+', r'\n'],
  ];

  static const _any = [
    ..._narrow,
    ...['\t', '\t', '\u0001', '\u001f', '漢', '漢字', 'あ', 'ァ', '、', '「'],
    ...['😀', '😀', '\ud83d', '\ude00', '\uff21', '\ua500', '\u0301', '가'],
    ...[r'\n', r'\n', r'\\n', r'\', 'n', '⺀', '⹿'],
    // At the borders of Han and Kana
    ...['\u303f', '\u3040', '\u30ff', '\u3100', '\u33ff', '\u3400', '\u4dbf'],
    ...['\u4dc0', '\u4e00', '\u9fff', '\ua000'],
  ];

  static const _indents = ['', '', '\t', '\t\t', '  ', '    ', ' \t', '\t '];

  @override
  String get name => 'lineBreaks';

  static String _text(Rng rng) {
    final parts = rng.below(2) == 0 ? _narrow : _any;
    final text = [
      _indents[rng.below(_indents.length)],
      for (var i = rng.below(rng.below(4) == 0 ? 60 : 16); i > 0; i--)
        parts[rng.below(parts.length)],
    ].join();
    // Upstream gives half of a pair at the start of a line the kind of the
    // character behind it, and in all other places none.
    return text.startsWith('\ud83d') && !text.startsWith('😀')
        ? 'a$text'
        : text;
  }

  /// An offset for injected text, but none that divides a pair at the start.
  ///
  /// It can be one behind the end, as between `\r` and `\n`.
  static int _offset(Rng rng, String text) {
    final offset = rng.below(text.length + 2);
    return offset == 1 && text.startsWith('😀') ? 0 : offset;
  }

  @override
  Object? generate(Rng rng) {
    // Widths of which each sum is exact, as browsers measure them.
    // One is 0, as in a font that was not measured. There upstream has no number
    // for the columns of a control character, nor for those of a wide one without
    // two cells.
    final half = const [
      ...[7.0, 7.0, 7.224609375, 7.224609375, 8.4375, 8.4375, 0.0],
    ][rng.below(7)];
    final isMeasured = half > 0;
    // Upstream computes a tab behind a character that is no exact number of
    // columns wide so that the last digit decides whether it fits. With such
    // widths there are no tabs; see port/notes/view_model.md.
    final hasTabs = !isMeasured || rng.below(3) > 0;
    final full = hasTabs
        ? half * const [2, 2, 1.5, 1.25, 2.0625][rng.below(5)]
        : const [12.0, 8.25, 13.10546875][rng.below(3)];
    String fit(String text) => !isMeasured
        ? text.replaceAll(RegExp('[\u0001\u001f]'), 'a')
        : hasTabs
        ? text
        : text.replaceAll('\t', ' ');
    return {
      'before': rng.below(3) == 0 ? '(' : null,
      // With only one of the two an indentation can be broken inside.
      'after': const [null, null, null, ' .\t', ' ', '\t'][rng.below(6)],
      'half': half,
      'full': full,
      'tabSize': 1 + rng.below(8),
      'indent': rng.below(4),
      'keepAll': rng.below(3) == 0,
      'lineFeeds': rng.below(3) == 0,
      'twoCells': !isMeasured || rng.below(3) == 0,
      'columns': [
        for (var i = 0; i < 2; i++)
          rng.below(20) == 0 ? -1 : 1 + rng.below(rng.below(2) == 0 ? 12 : 40),
      ],
      'lines': [
        for (var i = 0; i < 3; i++)
          if (fit(_text(rng)) case final text)
            {
              'text': text,
              'injected': [
                if (rng.below(3) == 0)
                  for (var i = rng.below(4); i > 0; i--)
                    [
                      _offset(rng, text),
                      fit(
                        const [
                          ...['', 'x', 'ab c', ' ', '\u00a0', '漢', '\t'],
                          'a\tb',
                        ][rng.below(8)],
                      ),
                      const [null, 0, 0.5, 0.75, 1, 3][rng.below(6)],
                    ],
              ],
            },
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final lines = _Lines([
      for (final line
          in (input['lines']! as List<Object?>).cast<Map<String, Object?>>())
        (
          text: line['text']! as String,
          injected: _injected(
            line['text']! as String,
            (line['injected']! as List<Object?>).cast(),
          ),
        ),
    ]);
    final factory = MonospaceLineBreaksComputerFactory(
      breakBeforeCharacters:
          input['before'] as String? ??
          EditorOption.wordWrapBreakBeforeCharacters.defaultValue,
      breakAfterCharacters:
          input['after'] as String? ??
          EditorOption.wordWrapBreakAfterCharacters.defaultValue,
    );
    final half = (input['half']! as num).toDouble();
    return [
      for (final column in (input['columns']! as List<Object?>).cast<int>())
        [
          for (final data
              in (factory.createLineBreaksComputer(
                      lines,
                      fontInfo: _createFontInfo(
                        half,
                        (input['full']! as num).toDouble(),
                      ),
                      tabSize: input['tabSize']! as int,
                      wrappingColumn: column,
                      wrappingIndent:
                          WrappingIndent.values[input['indent']! as int],
                      wordBreak: input['keepAll']! as bool ? .keepAll : .normal,
                      wrapOnEscapedLineFeeds: input['lineFeeds']! as bool,
                      useTwoCellFullwidthCharacters: input['twoCells']! as bool,
                    )
                    ..addRequest(1, null)
                    ..addRequest(2, null)
                    ..addRequest(3, null))
                  .finalize())
            data == null
                ? null
                : [
                    data.breakOffsets,
                    // Upstream takes a width off again that it has added.
                    for (final column in data.breakOffsetsVisibleColumn)
                      (column * 1e9).round(),
                    data.wrappedTextIndentLength,
                    for (final LineInjection(:offset, :options)
                        in data.injections)
                      [offset, options.content],
                  ],
        ],
    ];
  }

  static List<LineInjectedText> _injected(
    String text,
    List<List<Object?>> injected,
  ) => [
    for (final [offset, content, widthInEm] in injected)
      LineInjectedText(
        ownerId: 0,
        lineNumber: 1,
        column: 1 + (offset! as int),
        options: InjectedTextOptions(
          content: content! as String,
          widthInEm: (widthInEm as num?)?.toDouble(),
        ),
        order: 0,
      ),
  ]..sort((a, b) => a.column - b.column);

  static FontInfo _createFontInfo(double half, double full) => FontInfo(
    pixelRatio: 1,
    fontFamily: 'font',
    fontWeight: 'normal',
    fontSize: half > 0 ? 14 : 0,
    fontFeatureSettings: '',
    fontVariationSettings: '',
    lineHeight: 19,
    letterSpacing: 0,
    isMonospace: true,
    typicalHalfwidthCharacterWidth: half,
    typicalFullwidthCharacterWidth: full,
    canUseHalfwidthRightwardsArrow: true,
    spaceWidth: half,
    middotWidth: half,
    wsmiddotWidth: half,
    maxDigitWidth: half,
    isTrusted: true,
  );
}

class const _Lines(
  final List<({String text, List<LineInjectedText> injected})> _lines,
) implements ILineBreaksComputerContext {
  @override
  String getLineContent(int lineNumber) => _lines[lineNumber - 1].text;

  @override
  Map<int, List<LineInjectedText>> getInjectedTexts(List<int> lineNumbers) => {
    for (final lineNumber in lineNumbers)
      if (_lines[lineNumber - 1].injected case final texts
          when texts.isNotEmpty)
        lineNumber: texts,
  };
}
