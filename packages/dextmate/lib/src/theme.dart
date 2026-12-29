import 'package:meta/meta.dart';

import 'encoded_token_attributes.dart';
import 'grammar/scope.dart';
import 'utils.dart';

/// A theme as its JSON or its property list has it. Like a grammar it is only
/// read, and what has a wrong type counts as if it was not there.
extension type const RawTheme(Map<String, Object?> json) {
  /// Its rules, one for each scope that a setting names.
  List<ThemeRule> get rules {
    final settings = json['settings'];
    if (settings is! List<Object?>) return const [];
    return [
      for (final (index, setting) in settings.indexed)
        if (setting case {'settings': final Map<String, Object?> style})
          for (final scope in _scopesOf(setting['scope']))
            _ruleOf(scope.trim().split(' '), index, style),
    ];
  }

  /// Without a scope a setting is for all that no other one is for.
  static Iterable<String> _scopesOf(Object? scope) => switch (scope) {
    final String names => names.replaceAll(_outerCommas, '').split(','),
    final List<Object?> names => names.whereType<String>(),
    _ => const [''],
  };

  static final _outerCommas = RegExp(r'^,+|,+$');

  static ThemeRule _ruleOf(
    List<String> names,
    int index,
    Map<String, Object?> style,
  ) => ThemeRule(
    names.last,
    names.length == 1 ? null : names.reversed.skip(1).toList(),
    index,
    fontStyle: switch (style['fontStyle']) {
      final String words => _fontStyleOf(words),
      _ => .notSet,
    },
    foreground: _colorOf(style['foreground']),
    background: _colorOf(style['background']),
    fontFamily: switch (style['fontFamily']) {
      final String family when family.isNotEmpty => family,
      _ => null,
    },
    fontSize: _sizeOf(style['fontSize']),
    lineHeight: _sizeOf(style['lineHeight']),
  );

  /// Words that it does not know are left out, so that an empty text or
  /// `normal` turns off what the theme says of a less exact scope.
  static FontStyle _fontStyleOf(String words) => words
      .split(' ')
      .fold(
        .none,
        (style, word) =>
            style |
            switch (word) {
              'italic' => .italic,
              'bold' => .bold,
              'underline' => .underline,
              'strikethrough' => .strikethrough,
              _ => .none,
            },
      );

  /// A color that is not valid counts as none.
  static String? _colorOf(Object? color) =>
      color is String && _color.hasMatch(color) ? color : null;

  static final _color = RegExp(
    r'^#(?:[0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})$',
    caseSensitive: false,
  );

  static num? _sizeOf(Object? size) => size is num && size != 0 ? size : null;
}

/// What a theme says of one scope, before it is known what follows from others.
class const ThemeRule(
  /// Empty for the rule of all that no other one is for.
  final String scope,

  /// The scopes that have to be around it, the nearest one first, or null if it
  /// does not matter. Behind a `>` stands one with nothing in between.
  final List<String>? parentScopes,

  /// The place of the setting in the theme. Of two for the same scopes the last
  /// one counts.
  final int index, {
  final FontStyle fontStyle = .notSet,
  final String? foreground,
  final String? background,
  final String? fontFamily,
  final num? fontSize,
  final num? lineHeight,
}) implements Comparable<ThemeRule> {
  /// The order in which the rules go into a theme: a scope comes before those
  /// that are more exact.
  @override
  int compareTo(ThemeRule other) {
    final byScope = scope.compareTo(other.scope);
    if (byScope != 0) return byScope;
    final byParents = compareNames(parentScopes, other.parentScopes);
    return byParents != 0 ? byParents : index - other.index;
  }
}

/// How a scope looks. What is not set comes from the scope around it.
@immutable
class const StyleAttributes({
  final FontStyle fontStyle = .notSet,

  /// The number of the color in the color map, or 0.
  final int foreground = 0,
  final int background = 0,
  final String? fontFamily,

  /// How many times as large as others.
  final num? fontSize,
  final num? lineHeight,
}) {
  /// This with all that is set in [other].
  StyleAttributes overriddenBy(StyleAttributes other) => StyleAttributes(
    fontStyle: other.fontStyle == .notSet ? fontStyle : other.fontStyle,
    foreground: other.foreground == 0 ? foreground : other.foreground,
    background: other.background == 0 ? background : other.background,
    fontFamily: other.fontFamily ?? fontFamily,
    fontSize: other.fontSize ?? fontSize,
    lineHeight: other.lineHeight ?? lineHeight,
  );
}

/// Knows how each scope looks.
class TokenTheme._(
  final ColorMap _colors,

  /// How a text without a scope looks. All of it is set but for the fonts.
  final StyleAttributes defaults,

  /// The rules, by the parts of their scopes.
  @visibleForTesting final ThemeNode root,

  /// All that rules want around their scopes, as in [ThemeRule].
  final List<List<String>> parentScopes,
) {
  /// The colors get the numbers that they have in [colorMap]. Then it throws an
  /// [ArgumentError] for one that is not there. Without it they are counted
  /// from 1.
  factory parse(RawTheme theme, {List<String?>? colorMap}) =>
      TokenTheme.of(theme.rules, colorMap: colorMap);

  factory of(List<ThemeRule> rules, {List<String?>? colorMap}) {
    // Two that are equal in this order come from one setting and say the same.
    final sorted = [...rules]..sort();
    var fontStyle = FontStyle.none;
    var (foreground, background) = ('#000000', '#ffffff');
    var fonts = const StyleAttributes();
    for (final rule in sorted.takeWhile((rule) => rule.scope.isEmpty)) {
      if (rule.fontStyle != .notSet) fontStyle = rule.fontStyle;
      foreground = rule.foreground ?? foreground;
      background = rule.background ?? background;
      // As in upstream a later one without a font takes that of others away.
      fonts = StyleAttributes(
        fontFamily: rule.fontFamily,
        fontSize: rule.fontSize,
        lineHeight: rule.lineHeight,
      );
    }
    final colors = ColorMap(colorMap);
    final defaults = fonts.overriddenBy(
      StyleAttributes(
        fontStyle: fontStyle,
        foreground: colors.idOf(foreground),
        background: colors.idOf(background),
      ),
    );
    final root = ThemeNode(NodeRule(0, const [], fonts));
    for (final rule in sorted.skipWhile((rule) => rule.scope.isEmpty)) {
      root.insert(
        rule.scope,
        rule.parentScopes ?? const [],
        StyleAttributes(
          fontStyle: rule.fontStyle,
          foreground: colors.idOf(rule.foreground),
          background: colors.idOf(rule.background),
          fontFamily: rule.fontFamily,
          fontSize: rule.fontSize,
          lineHeight: rule.lineHeight,
        ),
      );
    }
    return TokenTheme._(colors, defaults, root, [
      for (final rule in sorted) ?rule.parentScopes,
    ]);
  }

  /// The colors in large letters, each at its number. There is none at 0.
  List<String?> get colorMap => _colors.colors;

  /// What it says of [scope] alone, without what comes from those around it.
  StyleAttributes match(Scope scope) =>
      rulesFor(scope.name)
          .firstWhere((rule) => rule.isWithin(scope.parent))
          .style;

  /// All rules for a scope with this [name], the most exact one first. The last
  /// one matches everywhere.
  List<NodeRule> rulesFor(String name) => root.rulesFor(name);
}

/// Gives each color a number.
class ColorMap {
  new([List<String?>? colors])
    : _isFixed = colors != null,
      _colors = [...?colors] {
    for (final (id, color) in _colors.indexed) {
      if (color == null) continue;
      final name = color.toUpperCase();
      // One in capitals wins, because upstream finds no others.
      if (color == name || _colors[_ids[name] ?? id] != name) _ids[name] = id;
    }
    if (_colors.isEmpty) _colors.add(null);
  }

  final bool _isFixed;
  final List<String?> _colors;
  final Map<String, int> _ids = {};

  List<String?> get colors => List.unmodifiable(_colors);

  /// The number of [color], which is 0 for none.
  int idOf(String? color) {
    if (color == null) return 0;
    final name = color.toUpperCase();
    final known = _ids[name];
    // The first one of a color map that was given means no color.
    if (known != null && known != 0) return known;
    if (_isFixed) {
      throw ArgumentError.value(color, 'color', 'is not in the color map');
    }
    _colors.add(name);
    return _ids[name] = _colors.length - 1;
  }
}

/// What a theme says of a scope, with what follows from less exact ones.
@immutable
class const NodeRule(
  /// How many parts the scope has for which this was said.
  final int scopeDepth,

  /// As in [ThemeRule], but empty when it does not matter what is around.
  final List<String> parentScopes,
  final StyleAttributes style,
) {
  /// The more exact one of two for the same scope comes first.
  int compareExactness(NodeRule other) {
    if (scopeDepth != other.scopeDepth) return other.scopeDepth - scopeDepth;
    // From the nearest scope outward the longer name is more exact, because
    // both match. That nothing may be in between does not count.
    final (own, others) = (
      parentScopes.where(_isName).iterator,
      other.parentScopes.where(_isName).iterator,
    );
    while (own.moveNext() && others.moveNext()) {
      final byLength = others.current.length - own.current.length;
      if (byLength != 0) return byLength;
    }
    return other.parentScopes.length - parentScopes.length;
  }

  static bool _isName(String text) => text != _child;

  static const _child = '>';

  /// Whether something in it must be right within the next one.
  bool get hasChild => parentScopes.contains(_child);

  /// How far out it looks for the [parentScopes]. There can be any number of
  /// scopes within each other, and each new one asks for those around it.
  static const _mostScopes = 1000;

  /// Whether the [parentScopes] are there from [scope] outward.
  bool isWithin(Scope? scope) {
    var isNext = false;
    var left = _mostScopes;
    for (final name in parentScopes) {
      if (name == _child && !isNext) {
        isNext = true;
        continue;
      }
      while (scope != null && !isKindOf(scope.name, name)) {
        if (isNext || left-- == 0) return false;
        scope = scope.parent;
      }
      if (scope == null) return false;
      scope = scope.parent;
      isNext = false;
    }
    // Nothing stands behind the last `>`.
    return !isNext;
  }
}

/// The rules for a scope, and within it those for the more exact ones.
class ThemeNode(
  /// For wherever no rule with scopes around it matches.
  var NodeRule main, [
  List<NodeRule>? rulesWithParents,
  Map<String, ThemeNode>? children,
]) {
  final List<NodeRule> rulesWithParents = [...?rulesWithParents];
  final Map<String, ThemeNode> children = {...?children};

  static List<String> _partsOf(String scope) {
    final parts = scope.split('.');
    // As in upstream, `a.` is `a`.
    if (parts.last.isEmpty) parts.removeLast();
    return parts;
  }

  List<NodeRule> rulesFor(String name) {
    var node = this;
    for (final part in _partsOf(name)) {
      final child = node.children[part];
      if (child == null) break;
      node = child;
    }
    final rules = <NodeRule>[];
    // With some `>` this is no real order, and then the way of sorting counts.
    // This is the one of VS Code, see port/notes/coloring.md.
    for (final rule in [...node.rulesWithParents, node.main]) {
      var (low, high) = (0, rules.length);
      while (low < high) {
        final middle = (low + high) ~/ 2;
        if (rule.compareExactness(rules[middle]) < 0) {
          high = middle;
        } else {
          low = middle + 1;
        }
      }
      rules.insert(low, rule);
    }
    return rules;
  }

  /// Adds what is said of [scope]. Those of less exact scopes must be there
  /// before.
  void insert(String scope, List<String> parentScopes, StyleAttributes style) {
    final parts = _partsOf(scope);
    var node = this;
    for (final part in parts) {
      final outer = node;
      node = node.children[part] ??= ThemeNode(
        outer.main,
        outer.rulesWithParents,
      );
    }
    node._add(parts.length, parentScopes, style);
  }

  void _add(int depth, List<String> parentScopes, StyleAttributes style) {
    if (parentScopes.isEmpty) {
      main = NodeRule(depth, const [], main.style.overriddenBy(style));
      return;
    }
    final same = rulesWithParents.indexWhere(
      (rule) => compareNames(rule.parentScopes, parentScopes) == 0,
    );
    if (same < 0) {
      final all = main.style.overriddenBy(style);
      rulesWithParents.add(NodeRule(depth, parentScopes, all));
    } else {
      final all = rulesWithParents[same].style.overriddenBy(style);
      rulesWithParents[same] = NodeRule(depth, parentScopes, all);
    }
  }
}
