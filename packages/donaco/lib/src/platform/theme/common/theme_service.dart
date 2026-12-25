import 'dart:collection';

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../../base/common/color.dart';
import '../../../base/common/event.dart';
import '../../../base/common/lifecycle.dart';
import '../../../base/common/themables.dart';
import 'theme.dart';

/// The colors of the editor, which the application gives.
abstract interface class IColorTheme {
  EditorColorScheme get type;

  /// Resolves the color of the given color identifier.
  ///
  /// If the theme does not specify the color, the default color is returned
  /// unless [useDefault] is set to false. It is true without a value.
  /// `ColorRegistry.resolveDefaultColor` gives the default color.
  EditorColor? getColor(ThemeColor color, {bool useDefault});

  /// Returns whether the theme defines a value for the color. If not, that
  /// means the default color will be used.
  bool defines(ThemeColor color);
}

/// The theme that all editors have.
abstract interface class IThemeService {
  IColorTheme get colorTheme;
  Event<IColorTheme> get onDidColorThemeChange;
}

/// How to draw what has a class name. Null leaves it as it is.
@immutable
class const ClassStyle({
  /// The color of the text.
  final EditorColor? color,
  final EditorColor? backgroundColor,
}) {
  /// This style with what [other] sets in place of its own.
  ClassStyle merge(ClassStyle other) => ClassStyle(
    color: other.color ?? color,
    backgroundColor: other.backgroundColor ?? backgroundColor,
  );

  @override
  bool operator ==(Object other) =>
      other is ClassStyle &&
      color == other.color &&
      backgroundColor == other.backgroundColor;

  @override
  int get hashCode => Object.hash(color, backgroundColor);

  @override
  String toString() =>
      'ClassStyle(color: $color, backgroundColor: $backgroundColor)';
}

/// Adds a rule: [style] for what has the class name [className].
///
/// A rule with a higher [priority] counts before the others, whatever the order.
/// It is 0 without a value. A rule that upstream writes with `!important`, or
/// with a selector that is more specific than `.monaco-editor .name`, needs a
/// higher one.
typedef AddStyle = void Function(
  String className,
  ClassStyle style, {
  int priority,
});

/// Gives the styles of some class names for [theme], one call of [addStyle] for
/// each rule that upstream writes in CSS.
typedef ThemingParticipant = void Function(
  IColorTheme theme,
  AddStyle addStyle,
);

/// Who gives styles to the class names of decorations.
///
/// Importing a file runs nothing in Dart, unlike upstream. So the participants
/// that are always there are given to the constructor, and a contribution calls
/// [register] when the application adds it.
class ThemingRegistry([Iterable<ThemingParticipant> participants = const []]) {
  final List<ThemingParticipant> _participants = [...participants];

  /// Adds [participant] until the result is disposed.
  IDisposable register(ThemingParticipant participant) {
    _participants.add(participant);
    return toDisposable(() => _participants.remove(participant));
  }

  /// Asks all participants for their styles in [theme].
  ///
  /// The view keeps the result, and asks again when the theme changes or when a
  /// contribution was added.
  ClassStyles createStyles(IColorTheme theme) {
    final rulesByPriority = SplayTreeMap<int, List<(String, ClassStyle)>>();
    for (final participant in _participants) {
      participant(
        theme,
        (className, style, {priority = 0}) =>
            (rulesByPriority[priority] ??= []).add((className, style)),
      );
    }
    return ._(List.unmodifiable(rulesByPriority.values.flattened));
  }
}

/// The styles that the participants give to class names in one theme.
///
/// It does not have the class names of tokens and of their fonts.
///
/// It remembers every text that it was asked for, also one without a style,
/// because a view asks for the same few again each time it paints. So a view
/// lets go of it when the theme changes.
class ClassStyles._(
  /// All rules, for a view that writes CSS. A later one counts before an earlier
  /// one. A class name can have several.
  final List<(String, ClassStyle)> rules,
) {
  late final Map<String, List<int>> _rulesByClassName = () {
    final result = <String, List<int>>{};
    for (final (index, (className, _)) in rules.indexed) {
      (result[className] ??= []).add(index);
    }
    return result;
  }();

  final Map<String, ClassStyle?> _styles = {};

  /// Gives the style of [classNames], which are separated by spaces, or null if
  /// none of them has one.
  ///
  /// Of two rules for the same property the later one of [rules] counts,
  /// whatever the order of the names.
  ClassStyle? operator [](String classNames) =>
      _styles.putIfAbsent(classNames, () => _compute(classNames));

  ClassStyle? _compute(String classNames) {
    final indexes = [
      for (final className in classNames.split(' ').toSet())
        ...?_rulesByClassName[className],
    ]..sort();
    return indexes.isEmpty
        ? null
        : indexes.map((index) => rules[index].$2).reduce((a, b) => a.merge(b));
  }
}
