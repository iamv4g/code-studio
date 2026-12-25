import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../core/word_character_classifier.dart';
import '../core/word_helper.dart';
import 'font_info.dart';

/// Configuration options for auto closing quotes and brackets
enum EditorAutoClosingStrategy {
  always,
  languageDefined,
  beforeWhitespace,
  never,
}

/// Configuration options for auto wrapping quotes and brackets
enum EditorAutoSurroundStrategy { languageDefined, quotes, brackets, never }

/// Configuration options for typing over closing quotes or brackets
enum EditorAutoClosingEditStrategy { always, auto, never }

/// Configuration options for auto indentation in the editor.
enum EditorAutoIndentStrategy {
  none,
  keep,
  brackets,
  advanced,
  full;

  /// Whether this does at least what [other] does.
  bool operator >=(EditorAutoIndentStrategy other) => index >= other.index;
}

/// How a text with as many lines as there are cursors is pasted.
enum MultiCursorPaste {
  /// Each cursor pastes a single line of the text.
  spread,

  /// Each cursor pastes the full text.
  full,
}

/// Describes how to indent wrapped lines.
enum WrappingIndent {
  /// No indentation => wrapped lines begin at column 1.
  none,

  /// Same => wrapped lines get the same indentation as the parent.
  same,

  /// Indent => wrapped lines get +1 indentation toward the parent.
  indent,

  /// DeepIndent => wrapped lines get +2 indentation toward the parent.
  deepIndent,
}

/// Where a line may be wrapped in a text in Chinese, Japanese or Korean.
enum WordBreak {
  /// The default line break rule.
  normal,

  /// Not inside of words in these languages. For any other text it is the same
  /// as [normal].
  keepAll,
}

/// Where white space is shown by signs.
enum RenderWhitespace {
  none,

  /// Everywhere except for single spaces between words.
  boundary,

  /// Only in the selected text.
  selection,

  /// Only at the end of a line.
  trailing,
  all,
}

/// The place and the size of the parts of an editor.
@immutable
class const EditorLayoutInfo({
  /// Full editor width.
  required final int width,

  /// Full editor height.
  required final int height,
}) {
  @override
  bool operator ==(Object other) =>
      other is EditorLayoutInfo &&
      width == other.width &&
      height == other.height;

  @override
  int get hashCode => Object.hash(width, height);
}

/// What the view knows of its surroundings, from which options are computed.
class const EnvironmentalOptions({
  required final double outerWidth,
  required final double outerHeight,
  required final FontInfo fontInfo,

  /// Whether the platform can tell that a text was copied without a selection.
  required final bool emptySelectionClipboard,
});

/// An option of the editor whose value is a [T].
///
/// To add one, declare it here, and unless it is computed, give the constructor
/// of [EditorOptions] a parameter for it. Its name is the one in the settings.
enum EditorOption<T> {
  autoClosingBrackets<EditorAutoClosingStrategy>(
    _EnumOption(.languageDefined, EditorAutoClosingStrategy.values),
  ),
  autoClosingComments<EditorAutoClosingStrategy>(
    _EnumOption(.languageDefined, EditorAutoClosingStrategy.values),
  ),
  autoClosingDelete<EditorAutoClosingEditStrategy>(
    _EnumOption(.auto, EditorAutoClosingEditStrategy.values),
  ),
  autoClosingOvertype<EditorAutoClosingEditStrategy>(
    _EnumOption(.auto, EditorAutoClosingEditStrategy.values),
  ),
  autoClosingQuotes<EditorAutoClosingStrategy>(
    _EnumOption(.languageDefined, EditorAutoClosingStrategy.values),
  ),
  autoIndent<EditorAutoIndentStrategy>(
    _EnumOption(.full, EditorAutoIndentStrategy.values),
  ),
  autoSurround<EditorAutoSurroundStrategy>(
    _EnumOption(.languageDefined, EditorAutoSurroundStrategy.values),
  ),
  columnSelection<bool>(_BoolOption(false)),
  stickyTabStops<bool>(_BoolOption(false)),
  copyWithSyntaxHighlighting<bool>(_BoolOption(true)),
  emptySelectionClipboard<bool>(_EmptySelectionClipboard()),
  multiCursorMergeOverlapping<bool>(_BoolOption(true)),
  multiCursorPaste<MultiCursorPaste>(
    _EnumOption(.spread, MultiCursorPaste.values),
  ),
  multiCursorLimit<int>(_IntOption(10000, minimum: 1, maximum: 100000)),
  overtypeOnPaste<bool>(_BoolOption(true)),
  readOnly<bool>(_BoolOption(false)),

  /// Whether Tab goes to the next part of the application instead of being
  /// typed. Upstream also has a command for it, for all editors at once, which
  /// here is left to the application.
  tabFocusMode<bool>(_BoolOption(false)),
  trimWhitespaceOnDelete<bool>(_BoolOption(false)),
  useTabStops<bool>(_BoolOption(true)),
  wordBreak<WordBreak>(_EnumOption(.normal, WordBreak.values)),
  wordSegmenterLocales<List<String>>(_WordSegmenterLocales()),
  wordSeparators<String>(_StringOption(kUsualWordSeparators)),

  /// A line may be wrapped behind these characters.
  wordWrapBreakAfterCharacters<String>(
    _StringOption(
      ' \t})]?|/&.,;¢°′″‰℃、。｡､￠，．：；？！％・･ゝゞヽヾーァィゥェォッャュョヮヵヶぁぃぅぇぉっゃゅょゎゕゖ'
      'ㇰㇱㇲㇳㇴㇵㇶㇷㇸㇹㇺㇻㇼㇽㇾㇿ々〻ｧｨｩｪｫｬｭｮｯｰ”〉》」』】〕）］｝｣',
    ),
  ),

  /// A line may be wrapped before these characters.
  wordWrapBreakBeforeCharacters<String>(
    _StringOption('([{‘“〈《「『【〔（［｛｢£¥＄￡￥+＋'),
  ),

  /// Whether a line is wrapped behind the characters `\n` inside of it, as they
  /// stand in a text between quotes.
  wrapOnEscapedLineFeeds<bool>(_BoolOption(false)),

  // They come from the environment. One that also reads other options has to be
  // declared after them.
  fontInfo<FontInfo>(_FontInfoOption()),
  layoutInfo<EditorLayoutInfo>(_LayoutInfoOption());

  const new(this._definition);

  final _OptionDefinition<T> _definition;

  T get defaultValue => _definition.defaultValue;

  /// Whether the value follows from the environment and from other options, so
  /// that nobody can set it.
  bool get isComputed => _definition is _ComputedOption<T>;

  /// The value that [input] stands for: a [T], or what the settings have for
  /// it. Anything else gives the default, except that a switch takes every
  /// value for on or off, as JavaScript does.
  T validate(Object? input) => _definition.validate(input);

  // In the methods below T is known, so that no caller has to cast.

  T _validateIn(EditorOptions options) => options._values.containsKey(this)
      ? _definition.validate(options._values[this])
      : _definition.defaultValue;

  T _computeFrom(
    ValidatedEditorOptions validated,
    EnvironmentalOptions env,
    ComputedEditorOptions options,
  ) => _definition.compute(env, options, validated.get(this));

  bool _isEqualIn(ComputedEditorOptions a, ComputedEditorOptions b) =>
      _definition.areEqual(a.get(this), b.get(this));
}

/// The default of an option, and what turns the input into its value.
abstract class const _OptionDefinition<T>(final T defaultValue) {
  T validate(Object? input);

  /// The value to use in [env]. [options] has the values of the options that
  /// are declared before this one.
  T compute(EnvironmentalOptions env, ComputedEditorOptions options, T value) =>
      value;

  /// Whether a change from [a] to [b] changes nothing. An object needs `==` by
  /// its content.
  bool areEqual(T a, T b) => a == b;
}

abstract class const _ComputedOption<T>(super.defaultValue)
    extends _OptionDefinition<T> {
  @override
  T validate(Object? input) => defaultValue;
}

class const _BoolOption(super.defaultValue) extends _OptionDefinition<bool> {
  @override
  bool validate(Object? input) => switch (input) {
    final bool value => value,
    null || '' => false,
    // treat the string 'false' as false
    'false' => false,
    final num value => value != 0 && !value.isNaN,
    _ => true,
  };
}

final _integerPrefix = RegExp(r'^\s*([+-]?\d+)');

/// Reads a whole number from the settings, also from the start of a text, and
/// brings it between [minimum] and [maximum].
int clampedInt(
  Object? value,
  int defaultValue, {
  required int minimum,
  required int maximum,
}) {
  if (value is String) {
    final digits = _integerPrefix.firstMatch(value)?[1];
    value = digits == null ? null : double.parse(digits);
  }
  if (value is! num || value.isNaN) {
    return defaultValue;
  }
  return math.min(maximum, math.max(minimum, value)).toInt();
}

class const _IntOption(
  super.defaultValue, {
  required final int minimum,
  required final int maximum,
}) extends _OptionDefinition<int> {
  @override
  int validate(Object? input) =>
      clampedInt(input, defaultValue, minimum: minimum, maximum: maximum);
}

class const _StringOption(super.defaultValue)
    extends _OptionDefinition<String> {
  @override
  String validate(Object? input) => input is String ? input : defaultValue;
}

/// An option with some possible values, which the settings call by their names.
class const _EnumOption<T extends Enum>(
  super.defaultValue,
  final List<T> values,
) extends _OptionDefinition<T> {
  @override
  T validate(Object? input) => switch (input) {
    final T value => value,
    final String name =>
      values.firstWhereOrNull((value) => value.name == name) ?? defaultValue,
    _ => defaultValue,
  };
}

class const _EmptySelectionClipboard() extends _BoolOption {
  this : super(true);

  @override
  bool compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    bool value,
  ) => value && env.emptySelectionClipboard;
}

/// Locales used for segmenting lines into words when doing word related
/// navigations or operations.
///
/// Specify the BCP 47 language tag of the word you wish to recognize (e.g., ja,
/// zh-CN, zh-Hant-TW, etc.).
class const _WordSegmenterLocales() extends _OptionDefinition<List<String>> {
  this : super(const []);

  @override
  List<String> validate(Object? input) => switch (input) {
    final String locale => _supported([locale]),
    final List<Object?> locales => _supported(locales.whereType()),
    _ => defaultValue,
  };

  /// Upstream asks `Intl.Segmenter`. Here the application knows.
  static List<String> _supported(Iterable<String> locales) {
    final createSegmenter = WordCharacterClassifier.createSegmenter;
    if (createSegmenter == null) return const [];
    return [
      for (final locale in locales)
        if (createSegmenter([locale]) != null) locale,
    ];
  }

  @override
  bool areEqual(List<String> a, List<String> b) =>
      const ListEquality<String>().equals(a, b);
}

class const _FontInfoOption() extends _ComputedOption<FontInfo> {
  this : super(const FontInfo.unknown());

  @override
  FontInfo compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    FontInfo value,
  ) => env.fontInfo;
}

class const _LayoutInfoOption() extends _ComputedOption<EditorLayoutInfo> {
  this : super(const EditorLayoutInfo(width: 0, height: 0));

  @override
  EditorLayoutInfo compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    EditorLayoutInfo value,
  ) => EditorLayoutInfo(
    width: _wholePixels(env.outerWidth),
    height: _wholePixels(env.outerHeight),
  );

  /// A size without a limit, as a parent in Flutter can give it, counts as 0.
  static int _wholePixels(double size) => size.isFinite ? size.toInt() : 0;
}

/// Configuration options for the editor, as the application sets them.
///
/// An option without a value has its default. Values out of bounds are
/// corrected by [validate].
class const EditorOptions._(final Map<EditorOption<Object?>, Object?> _values) {
  new({
    EditorAutoClosingStrategy? autoClosingBrackets,
    EditorAutoClosingStrategy? autoClosingComments,
    EditorAutoClosingEditStrategy? autoClosingDelete,
    EditorAutoClosingEditStrategy? autoClosingOvertype,
    EditorAutoClosingStrategy? autoClosingQuotes,
    EditorAutoIndentStrategy? autoIndent,
    EditorAutoSurroundStrategy? autoSurround,
    bool? columnSelection,
    bool? stickyTabStops,
    bool? copyWithSyntaxHighlighting,
    bool? emptySelectionClipboard,
    bool? multiCursorMergeOverlapping,
    MultiCursorPaste? multiCursorPaste,
    int? multiCursorLimit,
    bool? overtypeOnPaste,
    bool? readOnly,
    bool? tabFocusMode,
    bool? trimWhitespaceOnDelete,
    bool? useTabStops,
    WordBreak? wordBreak,
    List<String>? wordSegmenterLocales,
    String? wordSeparators,
    String? wordWrapBreakAfterCharacters,
    String? wordWrapBreakBeforeCharacters,
    bool? wrapOnEscapedLineFeeds,
  }) : this._({
         .autoClosingBrackets: ?autoClosingBrackets,
         .autoClosingComments: ?autoClosingComments,
         .autoClosingDelete: ?autoClosingDelete,
         .autoClosingOvertype: ?autoClosingOvertype,
         .autoClosingQuotes: ?autoClosingQuotes,
         .autoIndent: ?autoIndent,
         .autoSurround: ?autoSurround,
         .columnSelection: ?columnSelection,
         .stickyTabStops: ?stickyTabStops,
         .copyWithSyntaxHighlighting: ?copyWithSyntaxHighlighting,
         .emptySelectionClipboard: ?emptySelectionClipboard,
         .multiCursorMergeOverlapping: ?multiCursorMergeOverlapping,
         .multiCursorPaste: ?multiCursorPaste,
         .multiCursorLimit: ?multiCursorLimit,
         .overtypeOnPaste: ?overtypeOnPaste,
         .readOnly: ?readOnly,
         .tabFocusMode: ?tabFocusMode,
         .trimWhitespaceOnDelete: ?trimWhitespaceOnDelete,
         .useTabStops: ?useTabStops,
         .wordBreak: ?wordBreak,
         .wordSegmenterLocales: ?wordSegmenterLocales,
         .wordSeparators: ?wordSeparators,
         .wordWrapBreakAfterCharacters: ?wordWrapBreakAfterCharacters,
         .wordWrapBreakBeforeCharacters: ?wordWrapBreakBeforeCharacters,
         .wrapOnEscapedLineFeeds: ?wrapOnEscapedLineFeeds,
       });

  /// Reads the options from settings, where they have the names of
  /// [EditorOption]. Other names are ignored.
  new fromJson(Map<String, Object?> json)
    : this._({
        for (final option in EditorOption.values)
          if (!option.isComputed && json.containsKey(option.name))
            option: json[option.name],
      });

  /// These options with those that [update] sets in their place.
  EditorOptions updatedWith(EditorOptions update) =>
      ._({..._values, ...update._values});

  /// These options with the default for each of [options].
  EditorOptions without(Set<EditorOption<Object?>> options) => ._({
    for (final MapEntry(:key, :value) in _values.entries)
      if (!options.contains(key)) key: value,
  });

  ValidatedEditorOptions validate() => ValidatedEditorOptions(this);
}

/// The values of all options, before the environment is known.
class ValidatedEditorOptions(EditorOptions options) {
  final List<Object?> _values = [
    for (final option in EditorOption.values) option._validateIn(options),
  ];

  T get<T>(EditorOption<T> option) => _values[option.index] as T;

  ComputedEditorOptions compute(EnvironmentalOptions env) =>
      ComputedEditorOptions(this, env);
}

/// All computed editor options.
class ComputedEditorOptions(
  ValidatedEditorOptions validated,
  EnvironmentalOptions env,
) {
  final List<Object?> _values = [];

  this {
    for (final option in EditorOption.values) {
      _values.add(option._computeFrom(validated, env, this));
    }
  }

  T get<T>(EditorOption<T> option) => _values[option.index] as T;

  /// What is different from [previous], or null if nothing is.
  ConfigurationChangedEvent? changesFrom(ComputedEditorOptions previous) {
    final changed = {
      for (final option in EditorOption.values)
        if (!option._isEqualIn(previous, this)) option,
    };
    return changed.isEmpty ? null : ConfigurationChangedEvent(changed);
  }
}

/// An event describing that the configuration of the editor has changed.
class const ConfigurationChangedEvent(
  final Set<EditorOption<Object?>> _changed,
) {
  bool hasChanged(EditorOption<Object?> option) => _changed.contains(option);
}
