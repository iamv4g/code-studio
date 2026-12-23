import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/supports/language_brackets_configuration.dart';
import 'package:test/test.dart';

void main() {
  List<CharacterPair>? pairs(List<String>? pairs) => pairs == null
      ? null
      : [
          for (final pair in pairs)
            if (pair.split(' ') case [final open, final close])
              (open: open, close: close),
        ];

  LanguageBracketsConfiguration create(
    List<String>? brackets, [
    List<String>? colorized,
  ]) => LanguageBracketsConfiguration(
    'test',
    LanguageConfiguration(
      brackets: pairs(brackets),
      colorizedBracketPairs: pairs(colorized),
    ),
  );

  Iterable<String> texts(Iterable<BracketKind> kinds) =>
      kinds.map((kind) => kind.bracketText);

  test('connects the brackets', () {
    final config = create(['( )', '[ )', '( ]', '{ }']);
    expect(texts(config.openingBrackets), ['(', '[', '{']);
    expect(texts(config.closingBrackets), [')', ']', '}']);

    final paren = config.getOpeningBracketInfo('(')!;
    final square = config.getOpeningBracketInfo('[')!;
    final close = config.getClosingBracketInfo(')')!;
    expect(paren.languageId, 'test');
    expect(texts(paren.openedBrackets), [')', ']']);
    expect(texts(close.openingBrackets), ['(', '[']);
    expect(close.closes(paren), isTrue);
    expect(close.closes(square), isTrue);
    expect(close.closesColorized(square), isTrue);
    expect(config.getClosingBracketInfo(']')!.closes(square), isFalse);
    // The same bracket of another configuration
    expect(close.closes(create(['( )']).getOpeningBracketInfo('(')!), isFalse);
    expect(
      close.closesColorized(create(['( )']).getOpeningBracketInfo('(')!),
      isFalse,
    );
    expect(() => close.openingBrackets.clear(), throwsUnsupportedError);
    expect(() => paren.openedBrackets.clear(), throwsUnsupportedError);
  });

  test('getBracketInfo prefers the opening one', () {
    final config = create(['| |', '( )']);
    expect(config.getBracketInfo('|'), isA<OpeningBracketKind>());
    expect(config.getBracketInfo(')'), isA<ClosingBracketKind>());
    expect(config.getBracketInfo('x'), isNull);
  });

  test('< and > are only colorized when they are configured so', () {
    bool colorized(LanguageBracketsConfiguration config) => config
        .getClosingBracketInfo('>')!
        .closesColorized(config.getOpeningBracketInfo('<')!);

    final config = create(['< >', '( )', '< )', '( >']);
    expect(colorized(config), isFalse);
    expect(
      config
          .getClosingBracketInfo('>')!
          .closes(config.getOpeningBracketInfo('<')!),
      isTrue,
    );
    expect(
      config
          .getClosingBracketInfo(')')!
          .closesColorized(config.getOpeningBracketInfo('<')!),
      isTrue,
    );
    expect(colorized(create(['< >'], ['< >'])), isTrue);
  });

  test('colorized brackets are brackets too', () {
    final config = create(['( )'], ['{ }']);
    expect(texts(config.openingBrackets), ['(', '{']);
    final paren = config.getClosingBracketInfo(')')!;
    expect(paren.closes(config.getOpeningBracketInfo('(')!), isTrue);
    expect(paren.closesColorized(config.getOpeningBracketInfo('(')!), isFalse);
    final curly = config.getClosingBracketInfo('}')!;
    expect(curly.closes(config.getOpeningBracketInfo('{')!), isTrue);
    expect(curly.closesColorized(config.getOpeningBracketInfo('{')!), isTrue);
  });

  test('leaves out brackets without a text', () {
    expect(create([' )', '( ', '{ }']).openingBrackets, hasLength(1));
    expect(create(null, [' )', '( ', '{ }']).openingBrackets, hasLength(1));
    expect(create(null).openingBrackets, isEmpty);
  });

  test('bracketRegExp', () {
    expect(
      create(['begin end', '( )']).bracketRegExp.pattern,
      r'(\bbegin\b)|(\()|(\bend\b)|(\))',
    );
  });
}
