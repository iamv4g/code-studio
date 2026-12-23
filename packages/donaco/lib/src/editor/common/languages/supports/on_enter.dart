import '../../config/editor_options.dart';
import '../language_configuration.dart';

/// Decides what pressing Enter does beside inserting a line.
class OnEnterSupport({
  List<CharacterPair>? brackets,
  final List<OnEnterRule> _onEnterRules = const [],
}) {
  final List<({RegExp openRegExp, RegExp closeRegExp})> _brackets = [
    for (final (:open, :close) in brackets ?? defaultBrackets)
      (
        openRegExp: _createOpenBracketRegExp(open),
        closeRegExp: _createCloseBracketRegExp(close),
      ),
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
        for (final (:openRegExp, :closeRegExp) in _brackets) {
          if (openRegExp.hasMatch(beforeEnterText) &&
              closeRegExp.hasMatch(afterEnterText)) {
            return const EnterAction(indentAction: .indentOutdent);
          }
        }
      }

      // (4): Open bracket based logic
      for (final (:openRegExp, closeRegExp: _) in _brackets) {
        if (openRegExp.hasMatch(beforeEnterText)) {
          return const EnterAction(indentAction: .indent);
        }
      }
    }

    return null;
  }

  static final _notAtBoundary = RegExp(r'\B');

  static RegExp _createOpenBracketRegExp(String bracket) {
    final str = RegExp.escape(bracket);
    final startsWithWord = str.isNotEmpty && !_notAtBoundary.hasMatch(str[0]);
    return RegExp('${startsWithWord ? r'\b' : ''}$str\\s*\$');
  }

  static RegExp _createCloseBracketRegExp(String bracket) {
    final str = RegExp.escape(bracket);
    final endsWithWord =
        str.isNotEmpty && !_notAtBoundary.hasMatch(str[str.length - 1]);
    return RegExp('^\\s*$str${endsWithWord ? r'\b' : ''}');
  }
}
