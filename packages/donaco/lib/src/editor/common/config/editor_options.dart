import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../../base/common/scrollable.dart';
import '../../../base/common/uint.dart';
import '../../../platform/accessibility/common/accessibility.dart';
import '../core/word_character_classifier.dart';
import '../core/word_helper.dart';
import 'editor_layout_info.dart';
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

/// How it is found out where lines are wrapped.
enum WrappingStrategy {
  /// Assumes that all characters are of the same width, which is fast.
  simple,

  /// Lets the view measure each line.
  advanced,
}

/// How wide a full-width character is, as those of Chinese are.
enum FullwidthCharacterWidth {
  /// As in the font.
  font,

  /// Exactly two cells. A font that is not monospace has no cells.
  twoCells,
}

/// Whether errors, warnings and the like are shown.
enum RenderValidationDecorations {
  /// Only while the text can be edited.
  editable,
  on,
  off,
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

/// Whether and where lines are wrapped.
enum EditorWordWrap {
  /// The lines will never wrap.
  off,

  /// The lines will wrap at the viewport width.
  on,

  /// The lines will wrap at the option `wordWrapColumn`.
  wordWrapColumn,

  /// The lines will wrap at the minimum of the viewport width and the option
  /// `wordWrapColumn`.
  bounded,
}

/// Takes the place of [EditorWordWrap] for a while, unless it is [inherit].
enum EditorWordWrapOverride { off, on, inherit }

/// When the controls that fold lines are shown.
enum ShowFoldingControls { always, never, mouseover }

/// The numbers in front of the lines.
@immutable
class const EditorLineNumbers._(
  final String _name, [

  /// Gives the text for a line, if the application does.
  final String Function(int lineNumber)? render,
]) {
  static const off = EditorLineNumbers._('off');
  static const on = EditorLineNumbers._('on');

  /// The distance in lines to the cursor.
  static const relative = EditorLineNumbers._('relative');

  /// Every 10 lines.
  static const interval = EditorLineNumbers._('interval');

  const new custom(String Function(int lineNumber) render)
    : this._('custom', render);

  @override
  bool operator ==(Object other) =>
      other is EditorLineNumbers &&
      _name == other._name &&
      render == other.render;

  @override
  int get hashCode => Object.hash(_name, render);

  @override
  String toString() => 'EditorLineNumbers.$_name';
}

/// The width of the space between the numbers of the lines and the text.
@immutable
class const LineDecorationsWidth._(
  final double _value, {
  required final bool _isInCharacters,
}) {
  const new pixels(int value) : this._(value + .0, isInCharacters: false);

  /// In the width of a typical character, as `1.5ch` in the settings.
  const new characters(double value) : this._(value, isInCharacters: true);

  static const _defaultPixels = 10;

  int toPixels(FontInfo fontInfo) => clampedInt(
    _isInCharacters ? _value * fontInfo.typicalHalfwidthCharacterWidth : _value,
    _defaultPixels,
    minimum: 0,
    maximum: 1000,
  );

  @override
  bool operator ==(Object other) =>
      other is LineDecorationsWidth &&
      _value == other._value &&
      _isInCharacters == other._isInCharacters;

  @override
  int get hashCode => Object.hash(_value, _isInCharacters);

  @override
  String toString() => _isInCharacters ? '${_value}ch' : '$_value';
}

/// The value of an option with several parts.
///
/// As a value it sets all of them. To change only some, read an
/// [EditorOptions.fromJson] with these.
@immutable
abstract class const _Parts() {
  /// The parts by their names in the settings.
  Map<String, Object> get _parts;

  @override
  bool operator ==(Object other) =>
      other is _Parts &&
      runtimeType == other.runtimeType &&
      const MapEquality<String, Object>().equals(_parts, other._parts);

  @override
  int get hashCode => const MapEquality<String, Object>().hash(_parts);

  @override
  String toString() => '$runtimeType$_parts';
}

/// The space above the first line and below the last one, in pixels.
class const EditorPadding({final int top = 0, final int bottom = 0})
    extends _Parts {
  factory _fromSettings(_Settings settings) => EditorPadding(
    top: settings.getInt('top', 0),
    bottom: settings.getInt('bottom', 0),
  );

  EditorPadding _limited() =>
      EditorPadding(top: top.clamp(0, 1000), bottom: bottom.clamp(0, 1000));

  @override
  Map<String, Object> get _parts => {'top': top, 'bottom': bottom};
}

/// Where the lines come from that stay at the top while their block is scrolled.
/// If one finds none, the next one is asked.
enum StickyScrollDefaultModel {
  outlineModel,
  foldingProviderModel,
  indentationModel,
}

/// The lines that stay at the top while their block is scrolled.
class const EditorStickyScrollOptions({
  final bool enabled = true,

  /// The largest number of these lines.
  final int maxLineCount = 5,
  final StickyScrollDefaultModel defaultModel = .outlineModel,

  /// Whether they scroll to the side with the editor.
  final bool scrollWithEditor = true,
}) extends _Parts {
  factory _fromSettings(_Settings settings) => EditorStickyScrollOptions(
    enabled: settings.getBool('enabled', true),
    maxLineCount: settings.getInt('maxLineCount', 5),
    defaultModel: settings.getEnum(
      'defaultModel',
      StickyScrollDefaultModel.values,
      .outlineModel,
    ),
    scrollWithEditor: settings.getBool('scrollWithEditor', true),
  );

  EditorStickyScrollOptions _limited() => EditorStickyScrollOptions(
    enabled: enabled,
    maxLineCount: maxLineCount.clamp(1, 20),
    defaultModel: defaultModel,
    scrollWithEditor: scrollWithEditor,
  );

  @override
  Map<String, Object> get _parts => {
    'enabled': enabled,
    'maxLineCount': maxLineCount,
    'defaultModel': defaultModel,
    'scrollWithEditor': scrollWithEditor,
  };
}

enum MinimapSide { left, right }

/// How high the minimap is.
enum MinimapSize {
  /// As high as its lines need, so that it may scroll.
  proportional,

  /// As high as the editor.
  fill,

  /// As high as its lines need, but never higher than the editor.
  fit,
}

/// When the slider of the minimap is shown.
enum MinimapShowSlider { always, mouseover }

/// The minimap, a small picture of the text beside it.
///
/// Only what its layout needs. The rest comes with its drawing.
class const EditorMinimapOptions({
  final bool enabled = true,
  final MinimapSide side = .right,
  final MinimapSize size = .proportional,
  final MinimapShowSlider showSlider = .mouseover,

  /// Whether it has the actual text, or blocks of color.
  final bool renderCharacters = true,

  /// How many columns of a line it shows at most.
  final int maxColumn = 120,

  /// The size of its font, from 1 to 3.
  final int scale = 1,
}) extends _Parts {
  static const _defaults = EditorMinimapOptions();

  factory _fromSettings(_Settings settings) => EditorMinimapOptions(
    enabled: settings.getBool('enabled', _defaults.enabled),
    side: settings.getEnum('side', MinimapSide.values, _defaults.side),
    size: settings.getEnum('size', MinimapSize.values, _defaults.size),
    showSlider: settings.getEnum(
      'showSlider',
      MinimapShowSlider.values,
      _defaults.showSlider,
    ),
    renderCharacters: settings.getBool(
      'renderCharacters',
      _defaults.renderCharacters,
    ),
    maxColumn: settings.getInt('maxColumn', _defaults.maxColumn),
    scale: settings.getInt('scale', _defaults.scale),
  );

  EditorMinimapOptions _limited() => EditorMinimapOptions(
    enabled: enabled,
    side: side,
    size: size,
    showSlider: showSlider,
    renderCharacters: renderCharacters,
    maxColumn: maxColumn.clamp(1, 10000),
    scale: scale.clamp(1, 3),
  );

  @override
  Map<String, Object> get _parts => {
    'enabled': enabled,
    'side': side,
    'size': size,
    'showSlider': showSlider,
    'renderCharacters': renderCharacters,
    'maxColumn': maxColumn,
    'scale': scale,
  };
}

/// The scrollbars of the editor, with their sizes in pixels.
///
/// Only what the layout needs. The rest comes with their drawing.
class const EditorScrollbarOptions({
  final ScrollbarVisibility horizontal = .auto,

  /// The size of the arrows, if there are any.
  final int arrowSize = 11,

  /// Whether the vertical scrollbar has arrows at its ends.
  final bool verticalHasArrows = false,
  final int horizontalScrollbarSize = 12,
  final int verticalScrollbarSize = 14,

  /// Whether the horizontal scrollbar takes no room behind the last line.
  final bool ignoreHorizontalScrollbarInContentHeight = false,
}) extends _Parts {
  static const _defaults = EditorScrollbarOptions();

  factory _fromSettings(_Settings settings) => EditorScrollbarOptions(
    horizontal: settings.getEnum(
      'horizontal',
      ScrollbarVisibility.values,
      _defaults.horizontal,
    ),
    arrowSize: settings.getInt('arrowSize', _defaults.arrowSize),
    verticalHasArrows: settings.getBool(
      'verticalHasArrows',
      _defaults.verticalHasArrows,
    ),
    horizontalScrollbarSize: settings.getInt(
      'horizontalScrollbarSize',
      _defaults.horizontalScrollbarSize,
    ),
    verticalScrollbarSize: settings.getInt(
      'verticalScrollbarSize',
      _defaults.verticalScrollbarSize,
    ),
    ignoreHorizontalScrollbarInContentHeight: settings.getBool(
      'ignoreHorizontalScrollbarInContentHeight',
      _defaults.ignoreHorizontalScrollbarInContentHeight,
    ),
  );

  EditorScrollbarOptions _limited() => EditorScrollbarOptions(
    horizontal: horizontal,
    arrowSize: arrowSize.clamp(0, 1000),
    verticalHasArrows: verticalHasArrows,
    horizontalScrollbarSize: horizontalScrollbarSize.clamp(0, 1000),
    verticalScrollbarSize: verticalScrollbarSize.clamp(0, 1000),
    ignoreHorizontalScrollbarInContentHeight:
        ignoreHorizontalScrollbarInContentHeight,
  );

  @override
  Map<String, Object> get _parts => {
    'horizontal': horizontal,
    'arrowSize': arrowSize,
    'verticalHasArrows': verticalHasArrows,
    'horizontalScrollbarSize': horizontalScrollbarSize,
    'verticalScrollbarSize': verticalScrollbarSize,
    'ignoreHorizontalScrollbarInContentHeight':
        ignoreHorizontalScrollbarInContentHeight,
  };
}

/// What the view knows of its surroundings, from which options are computed.
class const EnvironmentalOptions({
  required final double outerWidth,
  required final double outerHeight,
  required final FontInfo fontInfo,

  /// Whether the platform can tell that a text was copied without a selection.
  required final bool emptySelectionClipboard,

  /// How many pixels of the screen a logical pixel has.
  final double pixelRatio = 1,
  final AccessibilitySupport accessibilitySupport = .unknown,

  /// Whether most of the text is in very long lines.
  final bool isDominatedByLongLines = false,
  final int viewLineCount = 1,

  /// How many digits the number of the last line has.
  final int lineNumbersDigitCount = 1,
  final int glyphMarginDecorationLaneCount = 1,

  /// Kept from one computation to the next, or null to compute anew.
  final ComputeOptionsMemory? memory,
});

/// An option of the editor whose value is a [T].
///
/// To add one, declare it here, and unless it is computed, give the constructor
/// of [EditorOptions] a parameter for it. Its name is the one in the settings.
enum EditorOption<T> {
  accessibilitySupport<AccessibilitySupport>(_AccessibilitySupportOption()),
  allowVariableLineHeights<bool>(_BoolOption(true)),

  /// Takes the place of [allowVariableFonts] when a screen reader is attached.
  allowVariableFontsInAccessibilityMode<bool>(_BoolOption(false)),

  /// Whether decorations may change the font.
  allowVariableFonts<bool>(_AllowVariableFontsOption()),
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
  folding<bool>(_BoolOption(true)),
  fullwidthCharacterWidth<FullwidthCharacterWidth>(
    _FullwidthCharacterWidthOption(),
  ),
  glyphMargin<bool>(_BoolOption(true)),
  lineDecorationsWidth<LineDecorationsWidth>(_LineDecorationsWidthOption()),
  lineNumbers<EditorLineNumbers>(_LineNumbersOption()),

  /// The width of the numbers of the lines, in digits at the least.
  lineNumbersMinChars<int>(_IntOption(5, minimum: 1, maximum: 300)),
  minimap<EditorMinimapOptions>(
    _ObjectOption(
      EditorMinimapOptions(),
      fromSettings: EditorMinimapOptions._fromSettings,
      limit: _limitMinimap,
    ),
  ),
  stickyScroll<EditorStickyScrollOptions>(
    _ObjectOption(
      EditorStickyScrollOptions(),
      fromSettings: EditorStickyScrollOptions._fromSettings,
      limit: _limitStickyScroll,
    ),
  ),
  stickyTabStops<bool>(_BoolOption(false)),
  copyWithSyntaxHighlighting<bool>(_BoolOption(true)),

  /// How many lines stay visible above and below the cursor, below at least one.
  cursorSurroundingLines<int>(
    _IntOption(0, minimum: 0, maximum: kMaxSafeSmallInteger),
  ),
  emptySelectionClipboard<bool>(_EmptySelectionClipboard()),
  multiCursorMergeOverlapping<bool>(_BoolOption(true)),
  multiCursorPaste<MultiCursorPaste>(
    _EnumOption(.spread, MultiCursorPaste.values),
  ),
  multiCursorLimit<int>(_IntOption(10000, minimum: 1, maximum: 100000)),
  overtypeOnPaste<bool>(_BoolOption(true)),
  padding<EditorPadding>(
    _ObjectOption(
      EditorPadding(),
      fromSettings: EditorPadding._fromSettings,
      limit: _limitPadding,
    ),
  ),
  readOnly<bool>(_BoolOption(false)),
  renderValidationDecorations<RenderValidationDecorations>(
    _EnumOption(.editable, RenderValidationDecorations.values),
  ),
  scrollbar<EditorScrollbarOptions>(
    _ObjectOption(
      EditorScrollbarOptions(),
      fromSettings: EditorScrollbarOptions._fromSettings,
      limit: _limitScrollbar,
    ),
  ),

  /// Whether the last line can be scrolled up to the top.
  scrollBeyondLastLine<bool>(_BoolOption(true)),

  /// How many columns the longest line can be scrolled further.
  scrollBeyondLastColumn<int>(
    _IntOption(4, minimum: 0, maximum: kMaxSafeSmallInteger),
  ),
  showFoldingControls<ShowFoldingControls>(
    _EnumOption(.mouseover, ShowFoldingControls.values),
  ),
  smoothScrolling<bool>(_BoolOption(false)),

  /// Whether Tab goes to the next part of the application instead of being
  /// typed. Upstream also has a command for it, for all editors at once, which
  /// here is left to the application.
  tabFocusMode<bool>(_BoolOption(false)),
  trimWhitespaceOnDelete<bool>(_BoolOption(false)),
  useTabStops<bool>(_BoolOption(true)),
  wordBreak<WordBreak>(_EnumOption(.normal, WordBreak.values)),
  wordSegmenterLocales<List<String>>(_WordSegmenterLocales()),
  wordSeparators<String>(_StringOption(kUsualWordSeparators)),
  wordWrap<EditorWordWrap>(_EnumOption(.off, EditorWordWrap.values)),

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

  wordWrapColumn<int>(
    _IntOption(80, minimum: 1, maximum: kMaxSafeSmallInteger),
  ),

  /// Whether a sign is shown where a line is wrapped. It takes the last column.
  wordWrapIndicator<bool>(_BoolOption(false)),

  /// Takes the place of [wordWrap].
  wordWrapOverride1<EditorWordWrapOverride>(
    _EnumOption(.inherit, EditorWordWrapOverride.values),
  ),

  /// Takes the place of [wordWrap] and [wordWrapOverride1].
  wordWrapOverride2<EditorWordWrapOverride>(
    _EnumOption(.inherit, EditorWordWrapOverride.values),
  ),

  /// Whether a line is wrapped behind the characters `\n` inside of it, as they
  /// stand in a text between quotes.
  wrapOnEscapedLineFeeds<bool>(_BoolOption(false)),
  wrappingIndent<WrappingIndent>(_WrappingIndentOption()),
  wrappingStrategy<WrappingStrategy>(_WrappingStrategyOption()),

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
  bool validate(Object? input) => _toBool(input);
}

bool _toBool(Object? input) => switch (input) {
  final bool value => value,
  null || '' => false,
  // treat the string 'false' as false
  'false' => false,
  final num value => value != 0 && !value.isNaN,
  _ => true,
};

/// An option that is an object in the settings.
extension type const _Settings(Map<Object?, Object?> _values) {
  bool getBool(String name, bool defaultValue) =>
      _values.containsKey(name) ? _toBool(_values[name]) : defaultValue;

  /// A whole number, which still has to be brought into its limits.
  int getInt(String name, int defaultValue) => clampedInt(
    _values[name],
    defaultValue,
    minimum: -kMaxSafeSmallInteger,
    maximum: kMaxSafeSmallInteger,
  );

  T getEnum<T extends Enum>(String name, List<T> values, T defaultValue) =>
      _EnumOption(defaultValue, values).validate(_values[name]);
}

/// An option with several parts.
class const _ObjectOption<T>(
  super.defaultValue, {
  required final T Function(_Settings settings) _fromSettings,

  /// Brings the parts into their limits.
  required final T Function(T value) _limit,
}) extends _OptionDefinition<T> {
  @override
  T validate(Object? input) => switch (input) {
    final T value => _limit(value),
    final Map<Object?, Object?> settings => _limit(
      _fromSettings(_Settings(settings)),
    ),
    _ => defaultValue,
  };
}

EditorMinimapOptions _limitMinimap(EditorMinimapOptions value) =>
    value._limited();
EditorPadding _limitPadding(EditorPadding value) => value._limited();
EditorScrollbarOptions _limitScrollbar(EditorScrollbarOptions value) =>
    value._limited();
EditorStickyScrollOptions _limitStickyScroll(EditorStickyScrollOptions value) =>
    value._limited();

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

class const _AccessibilitySupportOption()
    extends _OptionDefinition<AccessibilitySupport> {
  this : super(.unknown);

  @override
  AccessibilitySupport validate(Object? input) => switch (input) {
    final AccessibilitySupport value => value,
    'off' => .disabled,
    'on' => .enabled,
    _ => .unknown,
  };

  @override
  AccessibilitySupport compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    AccessibilitySupport value,
  ) => value == .unknown ? env.accessibilitySupport : value;
}

final _characters = RegExp(r'^(\d+(?:\.\d+)?)ch$');

class const _AllowVariableFontsOption() extends _BoolOption {
  this : super(true);

  @override
  bool compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    bool value,
  ) => env.accessibilitySupport == .enabled
      ? options.get(.allowVariableFontsInAccessibilityMode)
      : value;
}

class const _FullwidthCharacterWidthOption()
    extends _EnumOption<FullwidthCharacterWidth> {
  this : super(.font, FullwidthCharacterWidth.values);

  @override
  FullwidthCharacterWidth compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    FullwidthCharacterWidth value,
  ) => env.fontInfo.isMonospace ? value : .font;
}

// With a screen reader the lines have to be wrapped as in its text field, which
// does it in its own way and indents nothing.

class const _WrappingIndentOption() extends _EnumOption<WrappingIndent> {
  this : super(.same, WrappingIndent.values);

  @override
  WrappingIndent compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    WrappingIndent value,
  ) => options.get(.accessibilitySupport) == .enabled ? .none : value;
}

class const _WrappingStrategyOption() extends _EnumOption<WrappingStrategy> {
  this : super(.simple, WrappingStrategy.values);

  @override
  WrappingStrategy compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    WrappingStrategy value,
  ) => options.get(.accessibilitySupport) == .enabled ? .advanced : value;
}

class const _LineDecorationsWidthOption()
    extends _OptionDefinition<LineDecorationsWidth> {
  this : super(const .pixels(LineDecorationsWidth._defaultPixels));

  @override
  LineDecorationsWidth validate(Object? input) {
    if (input is LineDecorationsWidth) {
      return input;
    }
    final characters = input is String ? _characters.firstMatch(input) : null;
    return characters != null
        ? .characters(double.parse(characters[1]!))
        : .pixels(
            clampedInt(
              input,
              LineDecorationsWidth._defaultPixels,
              minimum: 0,
              maximum: 1000,
            ),
          );
  }

  @override
  LineDecorationsWidth compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    LineDecorationsWidth value,
  ) => .pixels(value.toPixels(env.fontInfo));
}

class const _LineNumbersOption() extends _OptionDefinition<EditorLineNumbers> {
  this : super(.on);

  @override
  EditorLineNumbers validate(Object? input) => switch (input) {
    final EditorLineNumbers value => value,
    'on' => .on,
    'relative' => .relative,
    'interval' => .interval,
    _ => .off,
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
  ) => .compute(env, options);
}

/// Configuration options for the editor, as the application sets them.
///
/// An option without a value has its default. Values out of bounds are
/// corrected by [validate].
class const EditorOptions._(final Map<EditorOption<Object?>, Object?> _values) {
  new({
    AccessibilitySupport? accessibilitySupport,
    bool? allowVariableLineHeights,
    bool? allowVariableFontsInAccessibilityMode,
    bool? allowVariableFonts,
    EditorAutoClosingStrategy? autoClosingBrackets,
    EditorAutoClosingStrategy? autoClosingComments,
    EditorAutoClosingEditStrategy? autoClosingDelete,
    EditorAutoClosingEditStrategy? autoClosingOvertype,
    EditorAutoClosingStrategy? autoClosingQuotes,
    EditorAutoIndentStrategy? autoIndent,
    EditorAutoSurroundStrategy? autoSurround,
    bool? columnSelection,
    bool? folding,
    FullwidthCharacterWidth? fullwidthCharacterWidth,
    bool? glyphMargin,
    LineDecorationsWidth? lineDecorationsWidth,
    EditorLineNumbers? lineNumbers,
    int? lineNumbersMinChars,
    EditorMinimapOptions? minimap,
    EditorStickyScrollOptions? stickyScroll,
    bool? stickyTabStops,
    bool? copyWithSyntaxHighlighting,
    int? cursorSurroundingLines,
    bool? emptySelectionClipboard,
    bool? multiCursorMergeOverlapping,
    MultiCursorPaste? multiCursorPaste,
    int? multiCursorLimit,
    bool? overtypeOnPaste,
    EditorPadding? padding,
    bool? readOnly,
    RenderValidationDecorations? renderValidationDecorations,
    EditorScrollbarOptions? scrollbar,
    bool? scrollBeyondLastLine,
    int? scrollBeyondLastColumn,
    ShowFoldingControls? showFoldingControls,
    bool? smoothScrolling,
    bool? tabFocusMode,
    bool? trimWhitespaceOnDelete,
    bool? useTabStops,
    WordBreak? wordBreak,
    List<String>? wordSegmenterLocales,
    String? wordSeparators,
    EditorWordWrap? wordWrap,
    String? wordWrapBreakAfterCharacters,
    String? wordWrapBreakBeforeCharacters,
    int? wordWrapColumn,
    bool? wordWrapIndicator,
    EditorWordWrapOverride? wordWrapOverride1,
    EditorWordWrapOverride? wordWrapOverride2,
    bool? wrapOnEscapedLineFeeds,
    WrappingIndent? wrappingIndent,
    WrappingStrategy? wrappingStrategy,
  }) : this._({
         .accessibilitySupport: ?accessibilitySupport,
         .allowVariableLineHeights: ?allowVariableLineHeights,
         .allowVariableFontsInAccessibilityMode:
             ?allowVariableFontsInAccessibilityMode,
         .allowVariableFonts: ?allowVariableFonts,
         .autoClosingBrackets: ?autoClosingBrackets,
         .autoClosingComments: ?autoClosingComments,
         .autoClosingDelete: ?autoClosingDelete,
         .autoClosingOvertype: ?autoClosingOvertype,
         .autoClosingQuotes: ?autoClosingQuotes,
         .autoIndent: ?autoIndent,
         .autoSurround: ?autoSurround,
         .columnSelection: ?columnSelection,
         .folding: ?folding,
         .fullwidthCharacterWidth: ?fullwidthCharacterWidth,
         .glyphMargin: ?glyphMargin,
         .lineDecorationsWidth: ?lineDecorationsWidth,
         .lineNumbers: ?lineNumbers,
         .lineNumbersMinChars: ?lineNumbersMinChars,
         .minimap: ?minimap,
         .stickyScroll: ?stickyScroll,
         .stickyTabStops: ?stickyTabStops,
         .copyWithSyntaxHighlighting: ?copyWithSyntaxHighlighting,
         .cursorSurroundingLines: ?cursorSurroundingLines,
         .emptySelectionClipboard: ?emptySelectionClipboard,
         .multiCursorMergeOverlapping: ?multiCursorMergeOverlapping,
         .multiCursorPaste: ?multiCursorPaste,
         .multiCursorLimit: ?multiCursorLimit,
         .overtypeOnPaste: ?overtypeOnPaste,
         .padding: ?padding,
         .readOnly: ?readOnly,
         .renderValidationDecorations: ?renderValidationDecorations,
         .scrollbar: ?scrollbar,
         .scrollBeyondLastLine: ?scrollBeyondLastLine,
         .scrollBeyondLastColumn: ?scrollBeyondLastColumn,
         .showFoldingControls: ?showFoldingControls,
         .smoothScrolling: ?smoothScrolling,
         .tabFocusMode: ?tabFocusMode,
         .trimWhitespaceOnDelete: ?trimWhitespaceOnDelete,
         .useTabStops: ?useTabStops,
         .wordBreak: ?wordBreak,
         .wordSegmenterLocales: ?wordSegmenterLocales,
         .wordSeparators: ?wordSeparators,
         .wordWrap: ?wordWrap,
         .wordWrapBreakAfterCharacters: ?wordWrapBreakAfterCharacters,
         .wordWrapBreakBeforeCharacters: ?wordWrapBreakBeforeCharacters,
         .wordWrapColumn: ?wordWrapColumn,
         .wordWrapIndicator: ?wordWrapIndicator,
         .wordWrapOverride1: ?wordWrapOverride1,
         .wordWrapOverride2: ?wordWrapOverride2,
         .wrapOnEscapedLineFeeds: ?wrapOnEscapedLineFeeds,
         .wrappingIndent: ?wrappingIndent,
         .wrappingStrategy: ?wrappingStrategy,
       });

  /// Reads the options from settings, where they have the names of
  /// [EditorOption]. Other names are ignored.
  new fromJson(Map<String, Object?> json)
    : this._({
        for (final option in EditorOption.values)
          if (!option.isComputed && json.containsKey(option.name))
            option: json[option.name],
      });

  /// These options with those that [update] sets in their place. Of an option
  /// with several parts the settings change only those that they name.
  EditorOptions updatedWith(EditorOptions update) => ._({
    ..._values,
    for (final MapEntry(:key, :value) in update._values.entries)
      key: _merge(_values[key], value),
  });

  static Object? _merge(Object? value, Object? update) {
    final parts = value is _Parts ? value._parts : value;
    return parts is Map<Object?, Object?> && update is Map<Object?, Object?>
        ? {
            ...parts,
            for (final MapEntry(:key, :value) in update.entries)
              key: _merge(parts[key], value),
          }
        : update;
  }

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

  // The option itself has computed the value. On the web the check would be a
  // third of the time of some things that are done for each line.
  @pragma('dart2js:as:trust')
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
