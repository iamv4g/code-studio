import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../encoded_token_attributes.dart';
import '../matcher.dart';
import '../theme.dart';
import '../utils.dart';
import 'grammar.dart';
import 'scope.dart';
import 'scope_attributes.dart';

/// What an editor says of a language, beside its grammar.
class const GrammarConfiguration({
  /// The number of the language. 0 says nothing.
  final int languageId = 0,

  /// The numbers of the languages within it, by their scopes.
  final Map<String, int> embeddedLanguages = const {},

  /// What tokens are that match a selector. The last one that matches counts.
  final Map<String, StandardTokenType> tokenTypes = const {},

  /// The selectors of the tokens in which brackets belong together, where `*` is
  /// for all of them.
  final List<String> balancedBracketSelectors = const [],

  /// And those of the tokens in which they do not.
  final List<String> unbalancedBracketSelectors = const [],
});

/// The tokens of a line as an editor takes them.
class const EncodedLine(
  /// Two numbers for each token: where it starts, and its [EncodedTokenAttributes].
  /// Two behind each other have different ones, but in a line that has letters
  /// written from right to left.
  final Uint32List tokens,

  /// The parts of the line that have a font of their own.
  final List<FontRange> fonts,
);

/// A part of a line with the same font.
typedef FontRange = ({int start, int end, FontAttributes font});

/// Makes the numbers of tokens from their scopes, for one theme and one language.
///
/// The grammar and its states know nothing of both. So with another theme each
/// line can have its colors at once, from the state that was kept for it.
class TokenEncoder {
  new(TokenTheme theme, GrammarConfiguration language)
    : _theme = theme,
      _languages = language.embeddedLanguages,
      _hasBracketsEverywhere = language.balancedBracketSelectors.contains('*') {
    final StyleAttributes(
      :fontStyle,
      :foreground,
      :background,
      :fontFamily,
      :fontSize,
      :lineHeight,
    ) = theme.defaults;
    _attributes = const EncodedTokenAttributes(0).copyWith(
      languageId: language.languageId,
      fontStyle: fontStyle,
      foreground: foreground,
      background: background,
    );
    _font = FontAttributes(fontFamily, fontSize, lineHeight);
    for (final names in theme.parentScopes) {
      _sequences.addParents(names);
    }
    language.tokenTypes.forEach((selectors, type) {
      _tokenTypes.addAll([
        for (final selector in _parse(selectors)) (selector, type),
      ]);
    });
    _balanced = [
      for (final selectors in language.balancedBracketSelectors)
        if (selectors != '*') ..._parse(selectors),
    ];
    _unbalanced = [
      for (final selectors in language.unbalancedBracketSelectors)
        ..._parse(selectors),
    ];
  }

  final TokenTheme _theme;
  final Map<String, int> _languages;

  /// Those of what is around all scopes.
  late final EncodedTokenAttributes _attributes;
  late final FontAttributes _font;

  final List<(ScopeSelector, StandardTokenType)> _tokenTypes = [];
  final bool _hasBracketsEverywhere;
  late final List<ScopeSelector> _balanced;
  late final List<ScopeSelector> _unbalanced;

  final _sequences = _Sequences();

  List<ScopeSelector> _parse(String selectors) {
    final result = ScopeSelector.parseAll(selectors);
    for (final selector in result) {
      for (final names in selector.sequences) {
        _sequences.add(names, names);
      }
    }
    return result;
  }

  /// The tokens of [line].
  EncodedLine encode(TokenizedLine line) {
    final TokenizedLine(:text, tokens: found) = line;
    final tokens = Uint32List(found.length * 2);
    var length = 0;
    bool? isMerging;
    final fonts = <FontRange>[];
    for (final (index, token) in found.indexed) {
      final ScopeAttributes(:attributes, :font) = attributesOf(token.scope);
      if (length == 0 ||
          tokens[length - 1] != attributes ||
          // An editor has to know where tokens end in such a line.
          !(isMerging ??= !containsRtl(text))) {
        tokens[length++] = token.start;
        tokens[length++] = attributes;
      }
      if (font == _noFont) continue;
      final end = index + 1 < found.length
          ? found[index + 1].start
          : text.length;
      if (end == token.start) continue;
      if (fonts.lastOrNull case final last?
          when last.end == token.start && last.font == font) {
        fonts.last = (start: last.start, end: end, font: font);
      } else {
        fonts.add((start: token.start, end: end, font: font));
      }
    }
    return EncodedLine(
      length == tokens.length ? tokens : tokens.sublist(0, length),
      fonts,
    );
  }

  static const _noFont = FontAttributes(null, null, null);

  /// What a token with [scope] has. It is worked out once.
  @visibleForTesting
  ScopeAttributes attributesOf(Scope scope) {
    if (_known(scope) case final known?) return known;
    // Not by a function that calls itself: there can be any number of them.
    final open = <Scope>[];
    ScopeAttributes? result;
    for (
      Scope? outer = scope;
      outer != null && result == null;
      outer = outer.parent
    ) {
      result = _known(outer);
      if (result == null) open.add(outer);
    }
    for (final scope in open.reversed) {
      result = scope.attributes = _within(result, scope);
    }
    return result!;
  }

  ScopeAttributes? _known(Scope scope) {
    final attributes = scope.attributes;
    return attributes != null && identical(attributes.owner, this)
        ? attributes
        : null;
  }

  ScopeAttributes _within(ScopeAttributes? outer, Scope scope) {
    final name = _nameOf(scope.name);
    final around = outer?.progress ?? _sequences.start;
    final style = name.rules
        .firstWhere(
          (rule) => rule.hasChild
              ? rule.isWithin(scope.parent)
              : _sequences.isComplete(around, rule.parentScopes),
        )
        .style;
    final inherited = (outer?.inherited ?? _attributes).copyWith(
      languageId: name.languageId,
      tokenType: name.tokenType,
      fontStyle: style.fontStyle,
      foreground: style.foreground,
      background: style.background,
    );
    final font = (outer?.font ?? _font).overriddenBy(style);
    final progress = _sequences.advance(around, scope.name, name.sequences);
    var (ownType, hasBrackets) = (outer?.ownType, outer?.hasBrackets);
    // Most names stand in no selector, and then all is as around it.
    if (hasBrackets == null || !identical(progress, around)) {
      bool matches(ScopeSelector selector) => selector.matchesWhere(
        (names) => _sequences.isComplete(progress, names),
      );
      ownType = null;
      for (final (selector, type) in _tokenTypes) {
        if (matches(selector)) ownType = type;
      }
      hasBrackets =
          !_unbalanced.any(matches) &&
          (_hasBracketsEverywhere || _balanced.any(matches));
    }
    return ScopeAttributes(
      this,
      attributes: inherited.copyWith(
        tokenType: ownType,
        containsBalancedBrackets: hasBrackets,
      ),
      inherited: inherited,
      font: font,
      progress: progress,
      ownType: ownType,
      hasBrackets: hasBrackets,
    );
  }

  final Map<String, _Name> _names = {};

  /// The most names that are kept. A grammar can take a part of the text into a
  /// name, so that there is no end of them.
  static const _mostNames = 5000;

  _Name _nameOf(String name) {
    if (_names[name] case final known?) return known;
    if (_names.length == _mostNames) _names.clear();
    return _names[name] = _Name(
      _languageOf(name),
      switch (_typeWord.firstMatch(name)?[0]) {
        'comment' => .comment,
        'string' => .string,
        'regex' => .regEx,
        'meta.embedded' => .other,
        _ => null,
      },
      _theme.rulesFor(name),
      _sequences.concernedBy(name),
    );
  }

  static final _typeWord = RegExp(
    r'\b(?:comment|string|regex|meta\.embedded)\b',
  );

  /// The language of the longest scope that [name] is a kind of, or 0.
  int _languageOf(String name) {
    if (_languages.isEmpty) return 0;
    var scope = name;
    while (true) {
      if (_languages[scope] case final language?) return language;
      final dot = scope.lastIndexOf('.');
      if (dot < 0) return 0;
      scope = scope.substring(0, dot);
    }
  }
}

/// What is the same for all scopes with one name.
class const _Name(
  final int languageId,
  final StandardTokenType? tokenType,

  /// What the theme says of it, the most exact one first.
  final List<NodeRule> rules,

  /// The places of the sequences that have it.
  final List<int> sequences,
);

/// Lists of names that a theme or a selector wants within each other, with others in
/// between or not.
///
/// A scope has as much of each as the one around it, or one name more. So nothing
/// has to look at all scopes again, however many there are.
class _Sequences {
  final List<List<String>> _all = [];
  final Map<String, int> _places = {};
  final Map<List<String>, int> _placeOf = Map.identity();

  /// Adds [names], of which the outermost one comes first. It is then known as
  /// [key].
  void add(List<String> key, List<String> names) =>
      _placeOf[key] = _places[names.join(' ')] ??= () {
        _all.add(names);
        return _all.length - 1;
      }();

  /// Adds those of a rule of a theme, which have the nearest one first.
  void addParents(List<String> names) => add(names, names.reversed.toList());

  /// Without any scope. After this nothing can be added.
  late final start = Uint16List(_all.length);

  /// The places of those in which something with the [name] can stand.
  List<int> concernedBy(String name) => [
    for (final (place, names) in _all.indexed)
      if (names.any((other) => isKindOf(name, other))) place,
  ];

  /// How much is there within a scope with the [name], when it was [progress]
  /// around it. It is the same object if that is no more.
  Uint16List advance(Uint16List progress, String name, List<int> concerned) {
    var result = progress;
    for (final place in concerned) {
      final names = _all[place];
      final count = progress[place];
      if (count == names.length || !isKindOf(name, names[count])) continue;
      if (identical(result, progress)) result = .fromList(progress);
      result[place] = count + 1;
    }
    return result;
  }

  bool isComplete(Uint16List progress, List<String> key) {
    if (key.isEmpty) return true;
    final place = _placeOf[key]!;
    return progress[place] == _all[place].length;
  }
}
