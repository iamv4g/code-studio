import '../../config/editor_options.dart';
import '../language_configuration.dart';

/// Decides what pressing Enter does beside inserting a line.
class OnEnterSupport({
  List<CharacterPair>? brackets,
  final List<OnEnterRule> _onEnterRules = const [],
}) {
  final List<({String open, RegExp closeRegExp})> _brackets = [
    for (final (:open, :close) in brackets ?? defaultBrackets)
      (open: open, closeRegExp: _createCloseBracketRegExp(close)),
  ];

  /// The brackets of a language that has none in its configuration.
  ///
  /// Upstream writes them into the configuration, where all others that read
  /// it find them. Whoever makes this object must do that instead.
  static const List<CharacterPair> defaultBrackets = [
    (open: '(', close: ')'),
    (open: '{', close: '}'),
    (open: '[', close: ']'),
  ];

  EnterAction? onEnter(
    EditorAutoIndentStrategy autoIndent, {
    required String previousLineText,
    required String beforeEnterText,
    required String afterEnterText,
  }) {
    // (1): `regExpRules`
    if (autoIndent >= .advanced) {
      for (final rule in _onEnterRules) {
        if (rule.beforeText.hasMatch(beforeEnterText) &&
            (rule.afterText?.hasMatch(afterEnterText) ?? true) &&
            (rule.previousLineText?.hasMatch(previousLineText) ?? true)) {
          return rule.action;
        }
      }
    }

    if (autoIndent >= .brackets && beforeEnterText.isNotEmpty) {
      // (2): Special indent-outdent
      if (afterEnterText.isNotEmpty) {
        for (final (:open, :closeRegExp) in _brackets) {
          if (_endsWithBracket(beforeEnterText, open) &&
              closeRegExp.hasMatch(afterEnterText)) {
            return const EnterAction(indentAction: .indentOutdent);
          }
        }
      }

      // (4): Open bracket based logic
      for (final (:open, closeRegExp: _) in _brackets) {
        if (_endsWithBracket(beforeEnterText, open)) {
          return const EnterAction(indentAction: .indent);
        }
      }
    }

    return null;
  }

  static final _wordCharacter = RegExp(r'\w');
  static final _whitespace = RegExp(r'\s');

  /// Whether [text] ends with [bracket] as a word of its own, perhaps with
  /// white space behind it.
  ///
  /// It looks from the end, as an expression would go through the whole line.
  static bool _endsWithBracket(String text, String bracket) {
    for (var end = text.length; end >= bracket.length; end--) {
      final start = end - bracket.length;
      if (text.startsWith(bracket, start)) {
        final isInWord =
            start > 0 &&
            bracket.startsWith(_wordCharacter) &&
            text.startsWith(_wordCharacter, start - 1);
        if (!isInWord) return true;
      }
      if (!text.startsWith(_whitespace, end - 1)) return false;
    }
    return false;
  }

  static RegExp _createCloseBracketRegExp(String bracket) {
    final str = RegExp.escape(bracket);
    final endsWithWord =
        bracket.isNotEmpty &&
        bracket.startsWith(_wordCharacter, bracket.length - 1);
    return RegExp('^\\s*$str${endsWithWord ? r'\b' : ''}');
  }
}
