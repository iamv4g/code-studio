import 'package:dextmate/dextmate.dart';
import 'package:donaco/donaco.dart' show EditorColor;
import 'package:meta/meta.dart';

/// The colors that a theme gives to code.
class TextMateTheme {
  /// Takes the parsed [files] of a theme of VS Code: first those that it includes, and
  /// itself last. Each has its rules in `tokenColors`, or in `settings` as the themes
  /// of TextMate.
  ///
  /// [foreground] and [background] are the colors of the editor. As in VS Code they
  /// count for all text that no rule is for, and what a file says without a scope does
  /// not.
  new(
    Iterable<Map<String, Object?>> files, {
    required EditorColor foreground,
    required EditorColor background,
  }) : tokenTheme = .parse(
         RawTheme({
           'settings': [
             {
               'settings': {
                 'foreground': foreground.formatHexA(compact: true),
                 'background': background.formatHexA(compact: true),
               },
             },
             for (final file in files) ..._rulesOf(file),
           ],
         }),
       );

  static Iterable<Object?> _rulesOf(Map<String, Object?> file) =>
      switch (file) {
        {'settings': final List<Object?> rules} ||
        {'tokenColors': final List<Object?> rules} => rules.where(_hasScope),
        _ => const [],
      };

  static bool _hasScope(Object? rule) => switch (rule) {
    {'scope': final String scope} => scope.isNotEmpty,
    {'scope': List<Object?>()} => true,
    _ => false,
  };

  @internal
  final TokenTheme tokenTheme;

  /// The colors by the numbers that tokens have for them. No token has the first one.
  @internal
  late final List<EditorColor> colorMap = [
    for (final color in tokenTheme.colorMap)
      color == null ? .transparent : .fromHex(color),
  ];
}
