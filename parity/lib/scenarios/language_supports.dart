import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/supports.dart';
import 'package:donaco/src/editor/common/languages/supports/character_pair.dart';
import 'package:donaco/src/editor/common/languages/supports/electric_character.dart';
import 'package:donaco/src/editor/common/languages/supports/indent_rules.dart';
import 'package:donaco/src/editor/common/languages/supports/language_brackets_configuration.dart';
import 'package:donaco/src/editor/common/languages/supports/on_enter.dart';
import 'package:donaco/src/editor/common/languages/supports/rich_edit_brackets.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';

import '../scenario.dart';

const _brackets = [
  '{', '}', '(', ')', '[', ']', '<', '>', r'${', '/*', '*/', '|', //
  'if', 'end if', 'END', 'end', 'begin', 'do', r'\left(', '0', 'a', 'é', '😀',
];

const _patterns = [r'^\s*$', r'\{$', r'^\s*\}', 'end', r'\w+', '[A-Z]', '^a'];

String _pick(Rng rng, List<String> values) => values[rng.below(values.length)];

/// Lists of pairs, sometimes null and sometimes with an empty text.
Object? _pairs(Rng rng) => rng.below(5) == 0
    ? null
    : [
        for (var i = rng.below(6); i > 0; i--)
          [
            for (var j = 0; j < 2; j++)
              rng.below(25) == 0 ? '' : _pick(rng, _brackets),
          ],
      ];

/// Brackets, words and blanks. Without U+FEFF, which upstream drops when it
/// reverses a text.
String _text(Rng rng) => [
  for (var i = rng.below(6); i > 0; i--)
    switch (rng.below(4)) {
      0 => ' ',
      1 => _pick(rng, const ['x', 'ab', 'Begin', '\t', '9', '_']),
      _ => _pick(rng, _brackets.sublist(0, _brackets.length - 1)),
    },
].join();

List<CharacterPair>? _toPairs(Object? pairs) => pairs == null
    ? null
    : [
        for (final pair in pairs as List<Object?>)
          if (pair case [final String open, final String close])
            (open: open, close: close),
      ];

/// Covers `languageConfiguration.ts`, `supports.ts`, `characterPair.ts`,
/// `electricCharacter.ts`, `indentRules.ts` and `onEnter.ts`.
class LanguageSupportsScenario extends Scenario {
  const LanguageSupportsScenario();

  @override
  String get name => 'languageSupports';

  @override
  Object? generate(Rng rng) {
    Object? pattern() => rng.below(2) == 0 ? null : _pick(rng, _patterns);
    Object? closingPairs() => rng.below(2) == 0
        ? null
        : [
            for (var i = rng.below(4); i > 0; i--)
              [
                _pick(rng, _brackets),
                _pick(rng, _brackets),
                [
                  for (final token in const ['string', 'comment', 'regex', 'x'])
                    if (rng.below(3) == 0) token,
                ],
                pattern(),
              ],
          ];
    final texts = [for (var i = rng.below(5); i > 0; i--) _text(rng)];
    return {
      'brackets': _pairs(rng),
      'closingPairs': closingPairs(),
      'surroundingPairs': rng.below(3) == 0 ? _pairs(rng) : null,
      'autoCloseBefore': rng.below(3) == 0 ? _text(rng) : null,
      'docComment': rng.below(3) == 0
          ? ['/**', rng.below(2) == 0 ? null : ' */']
          : null,
      'enterRules': [
        for (var i = rng.below(3); i > 0; i--)
          [_pick(rng, _patterns), pattern(), pattern(), rng.below(4), i],
      ],
      'indentRules': [
        _pick(rng, _patterns),
        _pick(rng, _patterns),
        pattern(),
        pattern(),
      ],
      'tokens': [
        for (final text in texts)
          [
            text,
            rng.below(2) |
                (rng.below(2) == 0 ? 0 : rng.below(4)) << kTokenTypeOffset,
          ],
      ],
      'character': _pick(rng, const ['}', ')', 'd', 'f', 'D', '{', ' ']),
      'before': _text(rng),
      'after': _text(rng),
      'previous': _text(rng),
      'column': 1 + rng.below(12),
    };
  }

  static List<Object?> _describePair(AutoClosingPair pair) => [
    pair.open,
    pair.close,
    if (pair is StandardAutoClosingPairConditional) ...[
      [for (final type in StandardTokenType.values) pair.isOK(type)],
      pair.neutralCharacter,
    ],
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    RegExp? pattern(Object? source) =>
        source == null ? null : RegExp(source as String);
    final brackets = _toPairs(input['brackets']);
    final before = input['before']! as String;
    final after = input['after']! as String;
    final previous = input['previous']! as String;
    final column = input['column']! as int;
    final config = LanguageConfiguration(
      brackets: brackets,
      autoClosingPairs: switch (input['closingPairs']) {
        final List<Object?> pairs => [
          for (final pair in pairs)
            if (pair case [
              final String open,
              final String close,
              final List<Object?> notIn,
              final beforeText,
            ])
              AutoClosingPairConditional(
                open: open,
                close: close,
                notIn: notIn.cast(),
                beforeText: pattern(beforeText),
              ),
        ],
        _ => null,
      },
      surroundingPairs: _toPairs(input['surroundingPairs'])
          ?.map((pair) => AutoClosingPair(open: pair.open, close: pair.close))
          .toList(),
      autoCloseBefore: input['autoCloseBefore'] as String?,
      docComment: switch (input['docComment']) {
        [final String open, final String? close] => DocComment(
          open: open,
          close: close ?? '',
        ),
        _ => null,
      },
    );
    final characterPairs = CharacterPairSupport(config);
    final byEnd = AutoClosingPairs(characterPairs.autoClosingPairs);
    List<Object?> groups(
      Map<String, List<StandardAutoClosingPairConditional>> map,
    ) => [
      for (final MapEntry(:key, :value) in map.entries)
        [key, value.map(characterPairs.autoClosingPairs.indexOf).toList()],
    ];

    final [increase, decrease, next, ignore] =
        input['indentRules']! as List<Object?>;
    final indentRules = IndentRulesSupport(
      IndentationRule(
        increaseIndentPattern: pattern(increase)!,
        decreaseIndentPattern: pattern(decrease)!,
        indentNextLinePattern: pattern(next),
        unIndentedLinePattern: pattern(ignore),
      ),
    );

    final onEnter = OnEnterSupport(
      brackets: brackets,
      onEnterRules: [
        for (final rule in input['enterRules']! as List<Object?>)
          if (rule case [
            final beforeText,
            final afterText,
            final previousLineText,
            final int action,
            final int removeText,
          ])
            OnEnterRule(
              beforeText: pattern(beforeText)!,
              afterText: pattern(afterText),
              previousLineText: pattern(previousLineText),
              action: EnterAction(
                indentAction: .values[action],
                appendText: 'x',
                removeText: removeText,
              ),
            ),
      ],
    );

    final line = LineTokens.fromTextAndMetadata([
      for (final token in input['tokens']! as List<Object?>)
        if (token case [final String text, final int metadata])
          (text: text, metadata: TokenMetadata(metadata)),
    ], const _Codec());
    final electric = BracketElectricCharacterSupport(
      brackets == null ? null : RichEditBrackets('l0', brackets),
    );

    return [
      characterPairs.autoClosingPairs.map(_describePair).toList(),
      characterPairs.surroundingPairs.map(_describePair).toList(),
      characterPairs.getAutoCloseBeforeSet(forQuotes: true),
      characterPairs.getAutoCloseBeforeSet(forQuotes: false),
      [
        for (final pair in characterPairs.autoClosingPairs)
          pair.shouldAutoCloseBefore(before),
      ],
      groups(byEnd.autoClosingPairsOpenByStart),
      groups(byEnd.autoClosingPairsOpenByEnd),
      groups(byEnd.autoClosingPairsCloseByStart),
      groups(byEnd.autoClosingPairsCloseByEnd),
      groups(byEnd.autoClosingPairsCloseSingleChar),
      for (final text in [before, after, previous])
        indentRules.getIndentMetadata(text),
      for (final strategy in EditorAutoIndentStrategy.values)
        switch (onEnter.onEnter(
          strategy,
          previousLineText: previous,
          beforeEnterText: before,
          afterEnterText: after,
        )) {
          null => null,
          final action => [
            action.indentAction.index,
            action.appendText,
            action.removeText,
          ],
        },
      electric.electricCharacters,
      for (var offset = 0; offset <= line.textLength; offset++)
        () {
          final scope = ScopedLineTokens.atOffset(line, offset);
          final word = getWordAtColumn(offset + 1, column, (offset) {
            final scope = ScopedLineTokens.atOffset(line, offset);
            return scope.getWordScope(
              RegExp(scope.languageId == 'l0' ? '[a-z]+' : '[^ ]+'),
            );
          });
          final view = scope.toIViewLineTokens();
          return [
            scope.languageId,
            scope.firstCharOffset,
            scope.lineContent,
            scope.lineLength,
            scope.tokenCount,
            scope.findTokenIndexAtOffset(offset),
            scope.getActualLineContentBefore(offset),
            view.count,
            view.lineContent,
            word == null ? null : [word.word, word.startColumn, word.endColumn],
            [
              for (final pair in characterPairs.autoClosingPairs)
                pair.shouldAutoClose(scope, column),
            ],
            electric
                .onElectricCharacter(
                  input['character']! as String,
                  scope,
                  column,
                )
                ?.matchOpenBracket,
          ];
        }(),
    ];
  }
}

/// Covers `richEditBrackets.ts` and `languageBracketsConfiguration.ts`.
class LanguageBracketsScenario extends Scenario {
  const LanguageBracketsScenario();

  @override
  String get name => 'languageBrackets';

  @override
  Object? generate(Rng rng) {
    final brackets = _pairs(rng);
    return {
      'brackets': brackets,
      'colorized': _pairs(rng),
      // When upstream reverses a text, all surrogate pairs become the same
      // characters, which matters only for a bracket that is one.
      'text': [
        _text(rng),
        if (!'$brackets'.contains('😀')) ...['😁', _text(rng)],
        // Longer than the part that the search takes first
        if (rng.below(8) == 0) ...['x ' * rng.below(300), _text(rng)],
      ].join(),
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final pairs = _toPairs(input['brackets']);
    final text = input['text']! as String;
    final config = LanguageBracketsConfiguration(
      'l0',
      LanguageConfiguration(
        brackets: pairs,
        colorizedBracketPairs: _toPairs(input['colorized']),
      ),
    );
    final brackets = RichEditBrackets('l0', pairs ?? const []);
    String? show(Range? range) => range?.toString();
    final step = 2 + text.length ~/ 16;

    return [
      brackets.maxBracketLength,
      [
        for (final bracket in brackets.brackets)
          [
            bracket.languageId,
            bracket.index,
            bracket.open,
            bracket.close,
            [for (final text in _brackets) bracket.isOpen(text)],
            [for (final text in _brackets) bracket.isClose(text)],
          ],
      ],
      for (final text in _brackets)
        [brackets.textIsBracket[text]?.index, brackets.textIsOpenBracket[text]],
      for (final (forward, reversed) in [
        (brackets.forwardRegex, brackets.reversedRegex),
        for (final bracket in brackets.brackets)
          (bracket.forwardRegex, bracket.reversedRegex),
      ])
        [
          forward.pattern,
          for (var start = 0; start <= text.length; start += step)
            for (var end = start; end <= text.length + 1; end += step + 1) ...[
              show(findNextBracketInRange(forward, 2, text, start, end)),
              show(findPrevBracketInRange(reversed, 2, text, start, end)),
            ],
        ],
      [
        for (final opening in config.openingBrackets)
          [
            opening.bracketText,
            opening.languageId,
            [for (final close in opening.openedBrackets) close.bracketText],
          ],
      ],
      [
        for (final closing in config.closingBrackets)
          [
            closing.bracketText,
            [for (final open in closing.openingBrackets) open.bracketText],
            for (final opening in config.openingBrackets)
              [closing.closes(opening), closing.closesColorized(opening)],
          ],
      ],
      for (final text in _brackets)
        switch (config.getBracketInfo(text)) {
          null => null,
          OpeningBracketKind() => 'open',
          ClosingBracketKind() => 'close',
        },
      config.bracketRegExp.pattern,
    ];
  }
}

class const _Codec() implements ILanguageIdCodec {
  @override
  LanguageId encodeLanguageId(String languageId) =>
      LanguageId(int.parse(languageId.substring(1)));

  @override
  String decodeLanguageId(LanguageId languageId) => 'l${languageId.value}';
}
