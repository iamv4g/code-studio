import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../../base/common/color.dart';
import '../../../base/common/platform.dart';
import '../../../base/common/scrollable.dart';
import '../../../base/common/uint.dart';
import '../../../platform/accessibility/common/accessibility.dart';
import '../../browser/config/migrate_options.dart';
import '../core/word_character_classifier.dart';
import '../core/word_helper.dart';
import '../input_mode.dart';
import '../languages.dart' show CompletionItemKind;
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

/// The key that adds a cursor when it is held during a click.
enum MultiCursorModifier {
  /// Command on macOS, Control on the other systems.
  ctrlCmd,

  /// Alt, which is Option on macOS.
  alt,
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

/// How the number of the last line is shown when that line is empty, which is so
/// when the text ends with a line break.
enum RenderFinalNewline { off, on, dimmed }

/// Where the other places with the symbol at the cursor are marked.
enum OccurrencesHighlight {
  off,

  /// In the file of the editor.
  singleFile,

  /// In all files that are open.
  multiFile,
}

/// How the other places with the selected text are looked for.
enum SelectedTextMatchMode {
  /// As the find box looks for its text.
  findOptions,

  /// Whatever the find box is set to, also within words.
  caseSensitive,
  caseInsensitive,
}

/// Which brackets have a frame.
enum MatchBrackets {
  never,

  /// Those of the pair of which one is at the cursor.
  near,

  /// Also those of the pair around the cursor.
  always,
}

/// Where the line of the cursor is highlighted.
enum RenderLineHighlight {
  none,

  /// Only in the margin.
  gutter,

  /// Only behind the text.
  line,
  all,
}

/// Where a line may be wrapped in a text in Chinese, Japanese or Korean.
enum WordBreak {
  /// The default line break rule.
  normal,

  /// Not inside of words in these languages. For any other text it is the same
  /// as [normal].
  keepAll,
}

/// When lines around the cursor have to stay visible.
enum CursorSurroundingLinesStyle {
  /// Not when the mouse has moved it. In the settings this is `default`.
  exceptMouse,
  all,
}

/// How the cursor is animated while the editor has the focus.
enum CursorBlinking {
  /// It is there and gone in turns.
  blink,
  smooth,
  phase,

  /// It gets lower and higher in turns.
  expand,

  /// Not at all.
  solid,
}

/// When the cursor glides to where it goes.
enum CursorSmoothCaretAnimation {
  off,

  /// Only when the user moves it.
  explicit,
  on,
}

/// The shape of the cursor.
enum CursorStyle(
  /// What it is called in the settings.
  final String id,
) {
  /// A vertical line between two characters.
  line('line'),

  /// A box over a character.
  block('block'),

  /// A line under a character.
  underline('underline'),
  lineThin('line-thin'),
  blockOutline('block-outline'),
  underlineThin('underline-thin'),
}

/// The pointer of the mouse over the text.
enum MouseStyle(
  /// What it is called in the settings.
  final String id,
) {
  /// The one with which text is selected.
  text('text'),

  /// The usual one of the system, for text that cannot be dropped here.
  arrow('default'),

  /// The one that says that something is copied when the button is let go.
  copy('copy'),
}

/// How the signs for white space are drawn.
enum ExperimentalWhitespaceRendering {
  /// As shapes above the text.
  svg,

  /// As characters above the text.
  font,

  /// As characters of the text itself.
  off,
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

/// Who says which lines can be folded.
enum FoldingStrategy {
  /// The language if it can, otherwise the indentation.
  auto,
  indentation,
}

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

/// The features of the font that are used.
@immutable
class const EditorFontLigatures(
  /// As `font-feature-settings` in CSS.
  final String settings,
) {
  static const off = EditorFontLigatures('"liga" off, "calt" off');
  static const on = EditorFontLigatures('"liga" on, "calt" on');

  @override
  bool operator ==(Object other) =>
      other is EditorFontLigatures && settings == other.settings;

  @override
  int get hashCode => settings.hashCode;

  @override
  String toString() => settings;
}

/// The axes of a variable font.
@immutable
class const EditorFontVariations(
  /// As `font-variation-settings` in CSS, but for [translate].
  final String settings,
) {
  static const off = EditorFontVariations('normal');

  /// Uses the axis `wght` for [EditorOption.fontWeight].
  static const translate = EditorFontVariations('translate');

  @override
  bool operator ==(Object other) =>
      other is EditorFontVariations && settings == other.settings;

  @override
  int get hashCode => settings.hashCode;

  @override
  String toString() => settings;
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
      _equality.equals(_parts, other._parts);

  @override
  int get hashCode => _equality.hash(_parts);

  static const _equality = DeepCollectionEquality();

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

/// Of which pairs of brackets something is shown.
enum BracketPairGuides {
  none(false),

  /// Of the pair around the cursor.
  active('active'),
  all(true);

  new(this._setting);

  /// As it is written in the settings.
  final Object _setting;
}

/// Whether the guide of the block with the cursor is highlighted.
enum ActiveIndentationHighlight {
  /// Not in a line that has a guide of brackets.
  on(true),
  always('always'),
  off(false);

  new(this._setting);

  /// As it is written in the settings.
  final Object _setting;
}

/// The thin lines that show the indentation and the pairs of brackets.
class const EditorGuidesOptions({
  final BracketPairGuides bracketPairs = .none,

  /// The pairs that have horizontal lines too, among those of [bracketPairs].
  final BracketPairGuides bracketPairsHorizontal = .active,
  final bool highlightActiveBracketPair = true,
  final bool indentation = true,
  final ActiveIndentationHighlight highlightActiveIndentation = .on,
}) extends _Parts {
  factory _fromSettings(_Settings settings) => EditorGuidesOptions(
    bracketPairs: _readPairs(settings, 'bracketPairs', .none),
    bracketPairsHorizontal: _readPairs(
      settings,
      'bracketPairsHorizontal',
      .active,
    ),
    highlightActiveBracketPair: settings.getBool(
      'highlightActiveBracketPair',
      true,
    ),
    indentation: settings.getBool('indentation', true),
    highlightActiveIndentation:
        switch (settings._values['highlightActiveIndentation']) {
          final value => ActiveIndentationHighlight.values.firstWhere(
            (it) => value == it || value == it._setting,
            orElse: () => .on,
          ),
        },
  );

  static BracketPairGuides _readPairs(
    _Settings settings,
    String name,
    BracketPairGuides defaultValue,
  ) {
    final value = settings._values[name];
    return BracketPairGuides.values.firstWhere(
      (it) => value == it || value == it._setting,
      orElse: () => defaultValue,
    );
  }

  @override
  Map<String, Object> get _parts => {
    'bracketPairs': bracketPairs,
    'bracketPairsHorizontal': bracketPairsHorizontal,
    'highlightActiveBracketPair': highlightActiveBracketPair,
    'indentation': indentation,
    'highlightActiveIndentation': highlightActiveIndentation,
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

  /// Whether its scale and its width depend on how many lines the view has. If not,
  /// no option has to be computed for a new line.
  bool get followsLineCount => enabled && size != .proportional;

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

/// A line from the top to the bottom, behind [column] characters of the usual width.
@immutable
class const EditorRuler(
  final int column, {

  /// Without it that of the theme.
  final EditorColor? color,
}) {
  @override
  bool operator ==(Object other) =>
      other is EditorRuler && column == other.column && color == other.color;

  @override
  int get hashCode => Object.hash(column, color);

  @override
  String toString() => 'EditorRuler($column, color: $color)';
}

/// The scrollbars of the editor, with their sizes in pixels.
class const EditorScrollbarOptions({
  final ScrollbarVisibility vertical = .auto,
  final ScrollbarVisibility horizontal = .auto,

  /// Whether a shadow lies above the lines when they are scrolled down.
  final bool useShadows = true,

  /// The size of the arrows, if there are any.
  final int arrowSize = 11,

  /// Whether the vertical scrollbar has arrows at its ends.
  final bool verticalHasArrows = false,

  /// Whether the horizontal scrollbar has arrows at its ends.
  final bool horizontalHasArrows = false,
  final int horizontalScrollbarSize = 12,
  final int verticalScrollbarSize = 14,

  /// The height of the slider in the horizontal scrollbar. Without it that of
  /// the scrollbar.
  final int? _horizontalSliderSize,

  /// The width of the slider in the vertical scrollbar. Without it that of the
  /// scrollbar.
  final int? _verticalSliderSize,

  /// Whether the wheel of the mouse scrolls the editor.
  final bool handleMouseWheel = true,

  /// Whether the editor keeps a turn of the wheel for itself also when it
  /// cannot be scrolled further. Otherwise what is around it is scrolled then.
  final bool alwaysConsumeMouseWheel = true,

  /// Whether a click beside the slider scrolls by a page, and not to the place
  /// of the click.
  final bool scrollByPage = false,

  /// Whether the horizontal scrollbar takes no room behind the last line.
  final bool ignoreHorizontalScrollbarInContentHeight = false,
}) extends _Parts {
  static const _defaults = EditorScrollbarOptions();

  int get horizontalSliderSize =>
      _horizontalSliderSize ?? horizontalScrollbarSize;
  int get verticalSliderSize => _verticalSliderSize ?? verticalScrollbarSize;

  factory _fromSettings(_Settings settings) => EditorScrollbarOptions(
    vertical: settings.getEnum(
      'vertical',
      ScrollbarVisibility.values,
      _defaults.vertical,
    ),
    horizontal: settings.getEnum(
      'horizontal',
      ScrollbarVisibility.values,
      _defaults.horizontal,
    ),
    useShadows: settings.getBool('useShadows', _defaults.useShadows),
    arrowSize: settings.getInt('arrowSize', _defaults.arrowSize),
    verticalHasArrows: settings.getBool(
      'verticalHasArrows',
      _defaults.verticalHasArrows,
    ),
    horizontalHasArrows: settings.getBool(
      'horizontalHasArrows',
      _defaults.horizontalHasArrows,
    ),
    horizontalScrollbarSize: settings.getInt(
      'horizontalScrollbarSize',
      _defaults.horizontalScrollbarSize,
    ),
    verticalScrollbarSize: settings.getInt(
      'verticalScrollbarSize',
      _defaults.verticalScrollbarSize,
    ),
    horizontalSliderSize: settings.getIntOrNull('horizontalSliderSize'),
    verticalSliderSize: settings.getIntOrNull('verticalSliderSize'),
    handleMouseWheel: settings.getBool(
      'handleMouseWheel',
      _defaults.handleMouseWheel,
    ),
    alwaysConsumeMouseWheel: settings.getBool(
      'alwaysConsumeMouseWheel',
      _defaults.alwaysConsumeMouseWheel,
    ),
    scrollByPage: settings.getBool('scrollByPage', _defaults.scrollByPage),
    ignoreHorizontalScrollbarInContentHeight: settings.getBool(
      'ignoreHorizontalScrollbarInContentHeight',
      _defaults.ignoreHorizontalScrollbarInContentHeight,
    ),
  );

  EditorScrollbarOptions _limited() => EditorScrollbarOptions(
    vertical: vertical,
    horizontal: horizontal,
    useShadows: useShadows,
    arrowSize: arrowSize.clamp(0, 1000),
    verticalHasArrows: verticalHasArrows,
    horizontalHasArrows: horizontalHasArrows,
    horizontalScrollbarSize: horizontalScrollbarSize.clamp(0, 1000),
    verticalScrollbarSize: verticalScrollbarSize.clamp(0, 1000),
    horizontalSliderSize: _horizontalSliderSize?.clamp(0, 1000),
    verticalSliderSize: _verticalSliderSize?.clamp(0, 1000),
    handleMouseWheel: handleMouseWheel,
    alwaysConsumeMouseWheel: alwaysConsumeMouseWheel,
    scrollByPage: scrollByPage,
    ignoreHorizontalScrollbarInContentHeight:
        ignoreHorizontalScrollbarInContentHeight,
  );

  @override
  Map<String, Object> get _parts => {
    'vertical': vertical,
    'horizontal': horizontal,
    'useShadows': useShadows,
    'arrowSize': arrowSize,
    'verticalHasArrows': verticalHasArrows,
    'horizontalHasArrows': horizontalHasArrows,
    'horizontalScrollbarSize': horizontalScrollbarSize,
    'verticalScrollbarSize': verticalScrollbarSize,
    'horizontalSliderSize': horizontalSliderSize,
    'verticalSliderSize': verticalSliderSize,
    'handleMouseWheel': handleMouseWheel,
    'alwaysConsumeMouseWheel': alwaysConsumeMouseWheel,
    'scrollByPage': scrollByPage,
    'ignoreHorizontalScrollbarInContentHeight':
        ignoreHorizontalScrollbarInContentHeight,
  };
}

/// When the hover is shown.
enum EditorHoverEnabled {
  on,
  off,

  /// Only while a key is held: Alt, or Ctrl or Command if a click with Alt adds a
  /// cursor.
  onKeyboardModifier,
}

/// What is shown for the text below the mouse.
class const EditorHoverOptions({
  final EditorHoverEnabled enabled = .on,

  /// How long the mouse rests before the hover is shown, in milliseconds.
  final int delay = 300,

  /// How long the hover stays after the mouse has left it, in milliseconds.
  final int hidingDelay = 300,

  /// Whether the hover stays while the mouse is over it.
  final bool sticky = true,

  /// Whether it is shown above the line, if there is room.
  final bool above = true,

  /// Whether a line that is too long for its tokens, or to be drawn to its end,
  /// has a hover that says so.
  final bool showLongLineWarning = true,
}) extends _Parts {
  static const _defaults = EditorHoverOptions();

  factory _fromSettings(_Settings settings) => EditorHoverOptions(
    enabled: settings.getEnum(
      'enabled',
      EditorHoverEnabled.values,
      _defaults.enabled,
    ),
    delay: settings.getInt('delay', _defaults.delay),
    hidingDelay: settings.getInt('hidingDelay', _defaults.hidingDelay),
    sticky: settings.getBool('sticky', _defaults.sticky),
    above: settings.getBool('above', _defaults.above),
    showLongLineWarning: settings.getBool(
      'showLongLineWarning',
      _defaults.showLongLineWarning,
    ),
  );

  EditorHoverOptions _limited() => EditorHoverOptions(
    enabled: enabled,
    delay: delay.clamp(0, 10000),
    hidingDelay: hidingDelay.clamp(0, 600000),
    sticky: sticky,
    above: above,
    showLongLineWarning: showLongLineWarning,
  );

  @override
  Map<String, Object> get _parts => {
    'enabled': enabled,
    'delay': delay,
    'hidingDelay': hidingDelay,
    'sticky': sticky,
    'above': above,
    'showLongLineWarning': showLongLineWarning,
  };
}

/// How the commands for comments write them.
class const EditorCommentsOptions({
  /// Whether a space comes after the sign of a line comment, and inside of the two
  /// of a block comment.
  final bool insertSpace = true,

  /// Whether lines with nothing but white space get no line comment.
  final bool ignoreEmptyLines = true,
}) extends _Parts {
  factory _fromSettings(_Settings settings) => EditorCommentsOptions(
    insertSpace: settings.getBool('insertSpace', true),
    ignoreEmptyLines: settings.getBool('ignoreEmptyLines', true),
  );

  @override
  Map<String, Object> get _parts => {
    'insertSpace': insertSpace,
    'ignoreEmptyLines': ignoreEmptyLines,
  };
}

/// What the commands to expand and shrink the selection stop at.
class const EditorSmartSelectOptions({
  /// Whether they stop at the lines of a selection too, with and without the white
  /// space around it.
  final bool selectLeadingAndTrailingWhitespace = true,

  /// Whether they stop at a part of a word, such as `foo` in `fooBar`.
  final bool selectSubwords = true,
}) extends _Parts {
  factory _fromSettings(_Settings settings) => EditorSmartSelectOptions(
    selectLeadingAndTrailingWhitespace: settings.getBool(
      'selectLeadingAndTrailingWhitespace',
      true,
    ),
    selectSubwords: settings.getBool('selectSubwords', true),
  );

  @override
  Map<String, Object> get _parts => {
    'selectLeadingAndTrailingWhitespace': selectLeadingAndTrailingWhitespace,
    'selectSubwords': selectSubwords,
  };
}

/// When the text beside the cursor becomes the text to search for.
enum SeedSearchStringFromSelection {
  never,

  /// The selection, or the word at the cursor if nothing is selected.
  always,

  /// Only the selection.
  selection,
}

/// When a search looks only at the selected text.
enum AutoFindInSelection {
  /// Only when the user asks for it.
  never,
  always,

  /// When several lines are selected.
  multiline,
}

/// Where the texts that were searched for are kept.
enum FindHistory { never, workspace }

/// The search in a text, and its box.
class const EditorFindOptions({
  /// Whether the cursor goes to a match while the user types what to search for.
  final bool cursorMoveOnType = true,

  /// Whether the search begins while the user types, and not with Enter.
  final bool findOnType = true,
  final SeedSearchStringFromSelection seedSearchStringFromSelection = .always,
  final AutoFindInSelection autoFindInSelection = .never,

  /// Whether the text to search for is shared with other applications, as macOS can do
  /// it.
  final bool globalFindClipboard = false,

  /// Whether there is room above the first line for the box, so that it covers no text.
  final bool addExtraSpaceOnTop = true,

  /// Whether the search goes on at the other end of the text.
  final bool loop = true,

  /// Whether the box closes when the user goes to a match.
  final bool closeOnResult = false,
  final FindHistory history = .workspace,

  /// The same for the replacements.
  final FindHistory replaceHistory = .workspace,
}) extends _Parts {
  factory _fromSettings(_Settings settings) => EditorFindOptions(
    cursorMoveOnType: settings.getBool('cursorMoveOnType', true),
    findOnType: settings.getBool('findOnType', true),
    seedSearchStringFromSelection:
        switch (settings._values['seedSearchStringFromSelection']) {
          true => .always,
          false => .never,
          _ => settings.getEnum(
            'seedSearchStringFromSelection',
            SeedSearchStringFromSelection.values,
            .always,
          ),
        },
    autoFindInSelection: switch (settings._values['autoFindInSelection']) {
      true => .always,
      false => .never,
      _ => settings.getEnum(
        'autoFindInSelection',
        AutoFindInSelection.values,
        .never,
      ),
    },
    globalFindClipboard: settings.getBool('globalFindClipboard', false),
    addExtraSpaceOnTop: settings.getBool('addExtraSpaceOnTop', true),
    loop: settings.getBool('loop', true),
    closeOnResult: settings.getBool('closeOnResult', false),
    history: settings.getEnum('history', FindHistory.values, .workspace),
    replaceHistory: settings.getEnum(
      'replaceHistory',
      FindHistory.values,
      .workspace,
    ),
  );

  @override
  Map<String, Object> get _parts => {
    'cursorMoveOnType': cursorMoveOnType,
    'findOnType': findOnType,
    'seedSearchStringFromSelection': seedSearchStringFromSelection,
    'autoFindInSelection': autoFindInSelection,
    'globalFindClipboard': globalFindClipboard,
    'addExtraSpaceOnTop': addExtraSpaceOnTop,
    'loop': loop,
    'closeOnResult': closeOnResult,
    'history': history,
    'replaceHistory': replaceHistory,
  };
}

/// Whether suggestions are shown while typing.
enum QuickSuggestionsValue {
  on,

  /// As a text at the cursor instead of a list.
  inline,
  off,

  /// Only where no inline completion is shown.
  offWhenInlineCompletions,
}

/// Whether suggestions are shown while typing, by what is typed.
class const EditorQuickSuggestionsOptions({
  final QuickSuggestionsValue other = .offWhenInlineCompletions,
  final QuickSuggestionsValue comments = .off,
  final QuickSuggestionsValue strings = .off,
}) extends _Parts {
  const new all(QuickSuggestionsValue value)
    : this(other: value, comments: value, strings: value);

  factory _fromSettings(_Settings settings) => EditorQuickSuggestionsOptions(
    other: _read(settings, 'other', .offWhenInlineCompletions),
    comments: _read(settings, 'comments', .off),
    strings: _read(settings, 'strings', .off),
  );

  static QuickSuggestionsValue _read(
    _Settings settings,
    String name,
    QuickSuggestionsValue defaultValue,
  ) => switch (settings._values[name]) {
    true => .on,
    false => .off,
    _ => settings.getEnum(name, QuickSuggestionsValue.values, defaultValue),
  };

  @override
  Map<String, Object> get _parts => {
    'other': other,
    'comments': comments,
    'strings': strings,
  };
}

/// Where the characters of a kind are highlighted.
enum UnicodeHighlightScope {
  always(true),
  never(false),
  inUntrustedWorkspace('inUntrustedWorkspace');

  new(this._setting);

  /// As it is written in the settings.
  final Object _setting;
}

/// The highlighting of characters that are easily taken for others.
class const EditorUnicodeHighlightOptions({
  final UnicodeHighlightScope nonBasicAscii = .inUntrustedWorkspace,
  final bool invisibleCharacters = true,
  final bool ambiguousCharacters = true,
  final UnicodeHighlightScope includeComments = .inUntrustedWorkspace,
  final UnicodeHighlightScope includeStrings = .always,

  /// The characters that are never highlighted.
  final Set<String> allowedCharacters = const {},

  /// The languages whose characters are never highlighted. `_os` stands for
  /// that of the system and `_vscode` for that of the application.
  final Set<String> allowedLocales = const {'_os', '_vscode'},
}) extends _Parts {
  static const _defaults = EditorUnicodeHighlightOptions();

  factory _fromSettings(_Settings settings) => EditorUnicodeHighlightOptions(
    nonBasicAscii: _readScope(settings, 'nonBasicASCII'),
    invisibleCharacters: settings.getBool(
      'invisibleCharacters',
      _defaults.invisibleCharacters,
    ),
    ambiguousCharacters: settings.getBool(
      'ambiguousCharacters',
      _defaults.ambiguousCharacters,
    ),
    includeComments: _readScope(settings, 'includeComments'),
    // Not the default of the option, as upstream.
    includeStrings: _readScope(settings, 'includeStrings'),
    allowedCharacters: _readSet(
      settings,
      'allowedCharacters',
      _defaults.allowedCharacters,
    ),
    allowedLocales: _readSet(
      settings,
      'allowedLocales',
      _defaults.allowedLocales,
    ),
  );

  static UnicodeHighlightScope _readScope(_Settings settings, String name) {
    final value = settings._values[name];
    return UnicodeHighlightScope.values.firstWhere(
      (scope) => value == scope || value == scope._setting,
      orElse: () => .inUntrustedWorkspace,
    );
  }

  static Set<String> _readSet(
    _Settings settings,
    String name,
    Set<String> defaultValue,
  ) => switch (settings._values[name]) {
    final Set<String> value => value,
    final Map<Object?, Object?> value => {
      for (final MapEntry(:key, :value) in value.entries)
        if (key is String && value == true) key,
    },
    // An object without parts, as for the options themselves.
    List() => const {},
    _ => defaultValue,
  };

  @override
  Map<String, Object> get _parts => {
    'nonBasicASCII': nonBasicAscii,
    'invisibleCharacters': invisibleCharacters,
    'ambiguousCharacters': ambiguousCharacters,
    'includeComments': includeComments,
    'includeStrings': includeStrings,
    'allowedCharacters': allowedCharacters,
    'allowedLocales': allowedLocales,
  };
}

/// When Enter takes the suggestion that is selected in the list.
enum AcceptSuggestionOnEnter {
  on,

  /// Only if that changes the text.
  smart,
  off,
}

/// Where snippets are in the list of suggestions.
enum SnippetSuggestions { top, bottom, inline, none }

/// Which suggestion is selected when the list comes, of those that fit equally well.
enum SuggestSelection {
  first,

  /// The one that was taken last.
  recentlyUsed,

  /// The one that was taken last after the same letters.
  recentlyUsedByPrefix,
}

/// Whether the Tab key takes the best suggestion without a list.
enum TabCompletion { on, off, onlySnippets }

/// What a suggestion takes the place of.
enum SuggestInsertMode {
  /// The word before the cursor.
  insert,

  /// The whole word.
  replace,
}

/// When an item of a list that came by itself is selected.
enum SuggestSelectionMode {
  always,
  never,
  whenTriggerCharacter,
  whenQuickSuggestion,
}

/// How much of a suggestion is shown in the text before it is taken.
enum SuggestPreviewMode { prefix, subword, subwordSmart }

/// The list of suggestions.
class const EditorSuggestOptions({
  final SuggestInsertMode insertMode = .insert,

  /// Whether two letters in the wrong order find what was meant.
  final bool filterGraceful = true,

  /// Whether no list comes by itself while the user is in a snippet.
  final bool snippetsPreventQuickSuggestions = false,

  /// Whether words near the cursor come first, of those that fit equally well.
  final bool localityBonus = false,

  /// Whether all folders have the same memory of what was taken.
  final bool shareSuggestSelections = false,
  final SuggestSelectionMode selectionMode = .always,

  /// Whether Backspace brings back the list that closed because nothing fitted.
  final bool reopenOnDelete = false,
  final bool showIcons = true,
  final bool showStatusBar = false,

  /// Whether the text shows what the selected suggestion would make of it.
  final bool preview = false,
  final SuggestPreviewMode previewMode = .subwordSmart,

  /// Whether the details stand behind the label, and not only beside the list.
  final bool showInlineDetails = true,

  /// Whether the list becomes as wide as the details behind the labels.
  final bool fitWidthToDetails = false,
  final bool showDeprecated = true,

  /// Whether the first letter has to be at the beginning of a word or of one of its
  /// parts.
  final bool matchOnWordStartOnly = true,

  /// What is left out.
  ///
  /// As in the settings, both kinds of color go together, and a tool is always shown.
  final Set<CompletionItemKind> hiddenKinds = const {},
}) extends _Parts {
  factory _fromSettings(_Settings settings) => EditorSuggestOptions(
    insertMode: settings.getEnum(
      'insertMode',
      SuggestInsertMode.values,
      .insert,
    ),
    filterGraceful: settings.getBool('filterGraceful', true),
    snippetsPreventQuickSuggestions: settings.getBool(
      'snippetsPreventQuickSuggestions',
      false,
    ),
    localityBonus: settings.getBool('localityBonus', false),
    shareSuggestSelections: settings.getBool('shareSuggestSelections', false),
    selectionMode: settings.getEnum(
      'selectionMode',
      SuggestSelectionMode.values,
      .always,
    ),
    reopenOnDelete: settings.getBool('reopenOnDelete', false),
    showIcons: settings.getBool('showIcons', true),
    showStatusBar: settings.getBool('showStatusBar', false),
    preview: settings.getBool('preview', false),
    previewMode: settings.getEnum(
      'previewMode',
      SuggestPreviewMode.values,
      .subwordSmart,
    ),
    showInlineDetails: settings.getBool('showInlineDetails', true),
    fitWidthToDetails: settings.getBool('fitWidthToDetails', false),
    showDeprecated: settings.getBool('showDeprecated', true),
    matchOnWordStartOnly: settings.getBool('matchOnWordStartOnly', true),
    hiddenKinds: {
      for (final MapEntry(key: name, value: kinds) in _kinds.entries)
        if (!settings.getBool(name, true)) ...kinds,
    },
  );

  /// The settings that show or hide a kind.
  static const _kinds = <String, List<CompletionItemKind>>{
    'showMethods': [.method],
    'showFunctions': [.function],
    'showConstructors': [.constructor],
    'showFields': [.field],
    'showVariables': [.variable],
    'showClasses': [.classType],
    'showStructs': [.struct],
    'showInterfaces': [.interface],
    'showModules': [.module],
    'showProperties': [.property],
    'showEvents': [.event],
    'showOperators': [.operator],
    'showUnits': [.unit],
    'showValues': [.value],
    'showConstants': [.constant],
    'showEnums': [.enumType],
    'showEnumMembers': [.enumMember],
    'showKeywords': [.keyword],
    'showWords': [.text],
    'showColors': [.color, .customColor],
    'showFiles': [.file],
    'showReferences': [.reference],
    'showFolders': [.folder],
    'showTypeParameters': [.typeParameter],
    'showSnippets': [.snippet],
    'showUsers': [.user],
    'showIssues': [.issue],
  };

  @override
  Map<String, Object> get _parts => {
    'insertMode': insertMode,
    'filterGraceful': filterGraceful,
    'snippetsPreventQuickSuggestions': snippetsPreventQuickSuggestions,
    'localityBonus': localityBonus,
    'shareSuggestSelections': shareSuggestSelections,
    'selectionMode': selectionMode,
    'reopenOnDelete': reopenOnDelete,
    'showIcons': showIcons,
    'showStatusBar': showStatusBar,
    'preview': preview,
    'previewMode': previewMode,
    'showInlineDetails': showInlineDetails,
    'fitWidthToDetails': fitWidthToDetails,
    'showDeprecated': showDeprecated,
    'matchOnWordStartOnly': matchOnWordStartOnly,
    for (final MapEntry(key: name, value: kinds) in _kinds.entries)
      name: !kinds.any(hiddenKinds.contains),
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

  /// Whether the Tab key moves the focus, in all editors.
  final bool tabFocusMode = false,

  /// Whether typed text replaces what is there, in all editors.
  final InputMode inputMode = .insert,

  /// Kept from one computation to the next, or null to compute anew.
  final ComputeOptionsMemory? memory,
});

/// An option of the editor whose value is a [T].
///
/// To add one, declare it here, and unless it is computed, give the constructor
/// of [EditorOptions] a parameter for it. Its name is the one in the settings.
enum EditorOption<T> {
  accessibilitySupport<AccessibilitySupport>(_AccessibilitySupportOption()),

  /// How many lines a screen reader gets at once.
  accessibilityPageSize<int>(
    _IntOption(500, minimum: 1, maximum: kMaxSafeSmallInteger),
  ),
  allowVariableLineHeights<bool>(_BoolOption(true)),

  /// What a screen reader calls the editor, or null for the usual name.
  ariaLabel<String?>(_OptionalStringOption()),

  /// Whether a screen reader says that something has to be typed here.
  ariaRequired<bool>(_BoolOption(false)),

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

  /// Whether a text that is pasted gets the indentation of its new place. It needs
  /// [autoIndent] to be [EditorAutoIndentStrategy.full].
  autoIndentOnPaste<bool>(_BoolOption(false)),

  /// Whether [autoIndentOnPaste] counts in a string too.
  autoIndentOnPasteWithinString<bool>(_BoolOption(true)),
  autoSurround<EditorAutoSurroundStrategy>(
    _EnumOption(.languageDefined, EditorAutoSurroundStrategy.values),
  ),
  columnSelection<bool>(_BoolOption(false)),
  smartSelect<EditorSmartSelectOptions>(
    _ObjectOption(
      EditorSmartSelectOptions(),
      fromSettings: EditorSmartSelectOptions._fromSettings,
    ),
  ),
  matchBrackets<MatchBrackets>(_EnumOption(.always, MatchBrackets.values)),
  comments<EditorCommentsOptions>(
    _ObjectOption(
      EditorCommentsOptions(),
      fromSettings: EditorCommentsOptions._fromSettings,
    ),
  ),
  find<EditorFindOptions>(
    _ObjectOption(
      EditorFindOptions(),
      fromSettings: EditorFindOptions._fromSettings,
    ),
  ),
  folding<bool>(_BoolOption(true)),
  foldingStrategy<FoldingStrategy>(_EnumOption(.auto, FoldingStrategy.values)),

  /// Whether folded lines have a color of their own.
  foldingHighlight<bool>(_BoolOption(true)),

  /// Whether the imports of a text are folded when it is opened.
  foldingImportsByDefault<bool>(_BoolOption(false)),

  /// Of more regions those inside of the most others are left out.
  foldingMaximumRegions<int>(_IntOption(5000, minimum: 10, maximum: 65000)),

  /// Whether a click into the empty space behind a folded line unfolds it.
  unfoldOnClickAfterEndOfLine<bool>(_BoolOption(false)),

  /// The names of the fonts to look for, as in CSS.
  fontFamily<String>(_FontFamilyOption()),
  fontLigatures<EditorFontLigatures>(_FontLigaturesOption()),

  /// In logical pixels, with the zoom of the editors.
  fontSize<double>(_FontSizeOption()),
  fontVariations<EditorFontVariations>(_FontVariationsOption()),

  /// `normal`, `bold`, or a number from 1 to 1000.
  fontWeight<String>(_FontWeightOption()),
  fullwidthCharacterWidth<FullwidthCharacterWidth>(
    _FullwidthCharacterWidthOption(),
  ),
  glyphMargin<bool>(_BoolOption(true)),
  guides<EditorGuidesOptions>(
    _ObjectOption(
      EditorGuidesOptions(),
      fromSettings: EditorGuidesOptions._fromSettings,
    ),
  ),

  /// Whether the cursors have no marks in the overview ruler.
  hideCursorInOverviewRuler<bool>(_BoolOption(false)),
  hover<EditorHoverOptions>(
    _ObjectOption(
      EditorHoverOptions(),
      fromSettings: EditorHoverOptions._fromSettings,
      limit: _limitHover,
    ),
  ),

  /// In logical pixels.
  letterSpacing<double>(_DoubleOption(0, minimum: -5, maximum: 20)),
  lineDecorationsWidth<LineDecorationsWidth>(_LineDecorationsWidthOption()),

  /// In logical pixels, with the zoom of the editors. In the settings 0 stands
  /// for the usual height of the font, and a number below [kMinimumLineHeight]
  /// is multiplied by the size of the font.
  lineHeight<double>(_LineHeightOption()),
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

  cursorBlinking<CursorBlinking>(_EnumOption(.blink, CursorBlinking.values)),

  /// The height of a cursor that is a line, in logical pixels, at most that of
  /// the line of the text. 0 for all of it.
  cursorHeight<int>(_IntOption(0, minimum: 0, maximum: kMaxSafeSmallInteger)),
  cursorSmoothCaretAnimation<CursorSmoothCaretAnimation>(
    _EnumOption(.off, CursorSmoothCaretAnimation.values),
  ),

  /// Takes the place of [cursorStyle] while typed text replaces what is there.
  overtypeCursorStyle<CursorStyle>(_CursorStyleOption(.block)),
  cursorStyle<CursorStyle>(_EffectiveCursorStyleOption()),

  /// How many lines stay visible above and below the cursor, below at least one.
  cursorSurroundingLines<int>(
    _IntOption(0, minimum: 0, maximum: kMaxSafeSmallInteger),
  ),
  cursorSurroundingLinesStyle<CursorSurroundingLinesStyle>(
    _EnumOption(.exceptMouse, CursorSurroundingLinesStyle.values),
  ),

  /// The width of a cursor that is a line, in logical pixels, at most that of a
  /// character. 0 for the usual one.
  cursorWidth<int>(_IntOption(0, minimum: 0, maximum: kMaxSafeSmallInteger)),

  /// Whether the places of characters are measured also in a font in which all
  /// are as wide.
  disableMonospaceOptimizations<bool>(_BoolOption(false)),
  experimentalWhitespaceRendering<ExperimentalWhitespaceRendering>(
    _EnumOption(.svg, ExperimentalWhitespaceRendering.values),
  ),

  /// Whether a sign is shown for a control character.
  renderControlCharacters<bool>(_BoolOption(true)),
  renderFinalNewline<RenderFinalNewline>(_RenderFinalNewlineOption()),
  renderLineHighlight<RenderLineHighlight>(
    _EnumOption(.line, RenderLineHighlight.values),
  ),

  /// Whether the line of the cursor is highlighted only while the editor has the
  /// focus.
  renderLineHighlightOnlyWhenFocus<bool>(_BoolOption(false)),
  renderWhitespace<RenderWhitespace>(
    _EnumOption(.selection, RenderWhitespace.values),
  ),

  /// How far behind a place the view scrolls to the right to show it, in
  /// logical pixels.
  revealHorizontalRightPadding<int>(_IntOption(15, minimum: 0, maximum: 1000)),

  /// How many characters of a line are drawn. -1 for all.
  stopRenderingLineAfter<int>(
    _IntOption(10000, minimum: -1, maximum: kMaxSafeSmallInteger),
  ),
  emptySelectionClipboard<bool>(_EmptySelectionClipboard()),
  multiCursorMergeOverlapping<bool>(_BoolOption(true)),
  multiCursorPaste<MultiCursorPaste>(
    _EnumOption(.spread, MultiCursorPaste.values),
  ),
  multiCursorLimit<int>(_IntOption(10000, minimum: 1, maximum: 100000)),
  occurrencesHighlight<OccurrencesHighlight>(
    _EnumOption(.singleFile, OccurrencesHighlight.values),
  ),

  /// How many milliseconds after the cursor has come to a symbol they may be marked.
  occurrencesHighlightDelay<int>(_IntOption(0, minimum: 0, maximum: 2000)),

  /// Whether all who know something of the language are asked for them, and not only the
  /// first one who answers.
  occurrencesHighlightFromAllProviders<bool>(_BoolOption(false)),
  multiCursorModifier<MultiCursorModifier>(
    _EnumOption(.alt, MultiCursorModifier.values),
  ),

  /// Whether a double click beside a bracket or a quote selects what is between
  /// it and the other one.
  doubleClickSelectsBlock<bool>(_BoolOption(true)),

  /// Whether the middle button scrolls and does not select columns.
  scrollOnMiddleClick<bool>(_BoolOption(false)),

  /// Whether the middle button pastes what is selected, as usual on Linux. The
  /// other systems have no such clipboard.
  selectionClipboard<bool>(_BoolOption(true)),

  /// Whether the other places with the text that is selected are marked.
  selectionHighlight<bool>(_BoolOption(true)),

  /// With a longer text they are not. With 0 any length is right.
  selectionHighlightMaxLength<int>(
    _IntOption(200, minimum: 0, maximum: kMaxSafeSmallInteger),
  ),

  /// Whether they are also for a text of several lines.
  selectionHighlightMultiline<bool>(_BoolOption(false)),

  /// Whether a click on the number of a line selects the line.
  selectOnLineNumbers<bool>(_BoolOption(true)),

  /// How the commands for the next one and for all look for what is selected. For the
  /// word at a cursor they always look for whole words with the same case.
  selectedTextMatchMode<SelectedTextMatchMode>(
    _EnumOption(.findOptions, SelectedTextMatchMode.values),
  ),

  overtypeOnPaste<bool>(_BoolOption(true)),

  /// Whether there is a line at the left and at the top of the overview ruler.
  overviewRulerBorder<bool>(_BoolOption(true)),

  /// How many marks have room beside each other in the overview ruler. With 0 it
  /// has none.
  overviewRulerLanes<int>(_IntOption(3, minimum: 0, maximum: 3)),
  padding<EditorPadding>(
    _ObjectOption(
      EditorPadding(),
      fromSettings: EditorPadding._fromSettings,
      limit: _limitPadding,
    ),
  ),
  quickSuggestions<EditorQuickSuggestionsOptions>(_QuickSuggestionsOption()),

  /// How many milliseconds after a letter the list comes by itself.
  quickSuggestionsDelay<int>(
    _IntOption(10, minimum: 0, maximum: kMaxSafeSmallInteger),
  ),

  /// Whether a character such as `;` takes the selected suggestion, if that wants it.
  acceptSuggestionOnCommitCharacter<bool>(_BoolOption(true)),
  acceptSuggestionOnEnter<AcceptSuggestionOnEnter>(
    _EnumOption(.on, AcceptSuggestionOnEnter.values),
  ),
  snippetSuggestions<SnippetSuggestions>(
    _EnumOption(.inline, SnippetSuggestions.values),
  ),
  suggest<EditorSuggestOptions>(
    _ObjectOption(
      EditorSuggestOptions(),
      fromSettings: EditorSuggestOptions._fromSettings,
    ),
  ),

  /// 0 for that of the editor.
  suggestFontSize<int>(_IntOption(0, minimum: 0, maximum: 1000)),

  /// 0 for that of the editor.
  suggestLineHeight<int>(_IntOption(0, minimum: 0, maximum: 1000)),

  /// Whether the list comes after a character such as `.`, for which a provider asks.
  suggestOnTriggerCharacters<bool>(_BoolOption(true)),
  suggestSelection<SuggestSelection>(
    _EnumOption(.first, SuggestSelection.values),
  ),
  tabCompletion<TabCompletion>(_EnumOption(.off, TabCompletion.values)),
  readOnly<bool>(_BoolOption(false)),
  renderValidationDecorations<RenderValidationDecorations>(
    _EnumOption(.editable, RenderValidationDecorations.values),
  ),

  /// Whether the corners of a selection are round.
  roundedSelection<bool>(_BoolOption(true)),

  /// Lines from the top to the bottom, each behind a number of characters.
  rulers<List<EditorRuler>>(_RulersOption()),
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

  mouseStyle<MouseStyle>(_MouseStyleOption()),

  /// By how much a turn of the wheel is multiplied. A negative number scrolls
  /// the other way.
  mouseWheelScrollSensitivity<double>(
    _SensitivityOption(1, allowsNegative: true),
  ),

  /// By how much it is multiplied beside that while Alt is held.
  fastScrollSensitivity<double>(_SensitivityOption(5, allowsNegative: false)),

  /// Whether the wheel zooms the text of all editors while Ctrl is held, or Cmd on
  /// macOS, and a pinch on a trackpad does.
  mouseWheelZoom<bool>(_BoolOption(false)),

  /// Whether a scroll in both directions at once goes only in that of the
  /// longer way. Otherwise a finger on a trackpad moves the lines sideways too.
  scrollPredominantAxis<bool>(_BoolOption(true)),

  /// Whether the text goes on for a while after the fingers have left a
  /// touchpad, also on Linux, where no system does that.
  inertialScroll<bool>(_BoolOption(false)),

  /// Whether the Tab key moves the focus and does not insert a tab. Without a
  /// setting it does what all editors do.
  tabFocusMode<bool>(_TabFocusModeOption()),
  trimWhitespaceOnDelete<bool>(_BoolOption(false)),
  unicodeHighlight<EditorUnicodeHighlightOptions>(
    _ObjectOption(
      EditorUnicodeHighlightOptions(),
      fromSettings: EditorUnicodeHighlightOptions._fromSettings,
    ),
  ),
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

  final _OptionBase<T> _definition;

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
abstract class const _OptionBase<T>() {
  T get defaultValue;

  T validate(Object? input);

  /// The value to use in [env]. [options] has the values of the options that
  /// are declared before this one.
  T compute(EnvironmentalOptions env, ComputedEditorOptions options, T value) =>
      value;

  /// Whether a change from [a] to [b] changes nothing. An object needs `==` by
  /// its content.
  bool areEqual(T a, T b) => a == b;
}

/// An option whose default is the same on all systems.
abstract class const _OptionDefinition<T>(@override final T defaultValue)
    extends _OptionBase<T>;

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
  int getInt(String name, int defaultValue) =>
      getIntOrNull(name) ?? defaultValue;

  int? getIntOrNull(String name) => _clampedIntOrNull(
    _values[name],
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
  final T Function(T value)? _limit,
}) extends _OptionDefinition<T> {
  @override
  T validate(Object? input) => switch (input) {
    final T value => _limited(value),
    final Map<Object?, Object?> settings => _limited(
      _fromSettings(_Settings(settings)),
    ),
    // An object without any of the parts, as in upstream.
    List<Object?>() => _limited(_fromSettings(const _Settings({}))),
    _ => defaultValue,
  };

  T _limited(T value) => _limit == null ? value : _limit(value);
}

EditorMinimapOptions _limitMinimap(EditorMinimapOptions value) =>
    value._limited();
EditorHoverOptions _limitHover(EditorHoverOptions value) => value._limited();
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
}) =>
    _clampedIntOrNull(value, minimum: minimum, maximum: maximum) ??
    defaultValue;

int? _clampedIntOrNull(
  Object? value, {
  required int minimum,
  required int maximum,
}) {
  if (value is String) {
    final digits = _integerPrefix.firstMatch(value)?[1];
    value = digits == null ? null : double.parse(digits);
  }
  if (value is! num || value.isNaN) {
    return null;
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

final _numberPrefix = RegExp(
  r'^\s*([+-]?(?:Infinity|(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?))',
);

/// A number with a fraction.
class const _DoubleOption(
  super.defaultValue, {
  required final double minimum,
  required final double maximum,
}) extends _OptionDefinition<double> {
  @override
  double validate(Object? input) {
    if (input is String) {
      final digits = _numberPrefix.firstMatch(input)?[1];
      input = digits == null ? null : double.parse(digits);
    }
    return input is num && !input.isNaN
        ? input.clamp(minimum, maximum).toDouble()
        : defaultValue;
  }
}

/// By how much a turn of the wheel is multiplied.
class const _SensitivityOption(
  super.defaultValue, {
  required final bool _allowsNegative,
}) extends _DoubleOption {
  this : super(minimum: .negativeInfinity, maximum: .infinity);

  @override
  double validate(Object? input) {
    final value = super.validate(input);
    return value.isFinite && (value > 0 || value < 0 && _allowsNegative)
        ? value
        : defaultValue;
  }
}

class const _OptionalStringOption() extends _OptionDefinition<String?> {
  this : super(null);

  @override
  String? validate(Object? input) => input is String ? input : null;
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

class const _CursorStyleOption(super.defaultValue)
    extends _OptionDefinition<CursorStyle> {
  @override
  CursorStyle validate(Object? input) => switch (input) {
    final CursorStyle value => value,
    final String id =>
      CursorStyle.values.firstWhereOrNull((value) => value.id == id) ??
          defaultValue,
    _ => defaultValue,
  };
}

class const _MouseStyleOption() extends _OptionDefinition<MouseStyle> {
  this : super(.text);

  @override
  MouseStyle validate(Object? input) => switch (input) {
    final MouseStyle value => value,
    final String id =>
      MouseStyle.values.firstWhereOrNull((value) => value.id == id) ??
          defaultValue,
    _ => defaultValue,
  };
}

class const _EffectiveCursorStyleOption() extends _CursorStyleOption {
  this : super(.line);

  @override
  CursorStyle compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    CursorStyle value,
  ) => env.inputMode == .overtype ? options.get(.overtypeCursorStyle) : value;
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

class const _RulersOption() extends _OptionDefinition<List<EditorRuler>> {
  this : super(const []);

  static const _column = _IntOption(0, minimum: 0, maximum: 10000);

  @override
  List<EditorRuler> validate(Object? input) {
    if (input is! List<Object?>) {
      return defaultValue;
    }
    final rulers = [
      for (final ruler in input)
        if (switch (ruler) {
              EditorRuler(:final column, :final color) => (column, color),
              final num column => (column, null),
              final Map<Object?, Object?> it => (
                it['column'],
                _parseColor(it['color']),
              ),
              _ => null,
            }
            case (final column, final color)?)
          EditorRuler(_column.validate(column), color: color),
    ];
    // It keeps the order of those in the same column.
    mergeSort(rulers, compare: (a, b) => a.column.compareTo(b.column));
    return rulers;
  }

  /// What is not a color counts as none.
  static EditorColor? _parseColor(Object? css) {
    if (css is! String || css.startsWith('#') && !_hexColor.hasMatch(css)) {
      return null;
    }
    try {
      return EditorColor.parse(css);
    } on FormatException {
      return null;
    }
  }

  /// [EditorColor.parse] takes any other sign for a zero.
  static final _hexColor = RegExp(r'^#[\da-fA-F]+$');

  @override
  bool areEqual(List<EditorRuler> a, List<EditorRuler> b) =>
      const ListEquality<EditorRuler>().equals(a, b);
}

class const _TabFocusModeOption() extends _BoolOption {
  this : super(false);

  @override
  bool compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    // Named as in the class above.
    // ignore: avoid_positional_boolean_parameters
    bool value,
  ) => value || env.tabFocusMode;
}

class const _QuickSuggestionsOption()
    extends _ObjectOption<EditorQuickSuggestionsOptions> {
  this
    : super(
        const EditorQuickSuggestionsOptions(),
        fromSettings: EditorQuickSuggestionsOptions._fromSettings,
      );

  @override
  EditorQuickSuggestionsOptions validate(Object? input) => switch (input) {
    true => const .all(.on),
    false => const .all(.off),
    final String _ => .all(
      const _EnumOption(
        QuickSuggestionsValue.offWhenInlineCompletions,
        QuickSuggestionsValue.values,
      ).validate(input),
    ),
    _ => super.validate(input),
  };
}

class const _RenderFinalNewlineOption()
    extends _OptionBase<RenderFinalNewline> {
  @override
  RenderFinalNewline get defaultValue =>
      operatingSystem == .linux ? .dimmed : .on;

  @override
  RenderFinalNewline validate(Object? input) =>
      _EnumOption(defaultValue, RenderFinalNewline.values).validate(input);
}

class const _FontFamilyOption() extends _OptionBase<String> {
  @override
  String get defaultValue => defaultFontFamily;

  @override
  String validate(Object? input) => input is String ? input : defaultValue;
}

class const _FontLigaturesOption()
    extends _OptionDefinition<EditorFontLigatures> {
  this : super(.off);

  @override
  EditorFontLigatures validate(Object? input) => switch (input) {
    final EditorFontLigatures value => value,
    'true' => .on,
    'false' || '' => .off,
    final String settings => .new(settings),
    _ => _toBool(input) ? .on : .off,
  };
}

class const _FontSizeOption() extends _OptionBase<double> {
  @override
  double get defaultValue => defaultFontSize;

  @override
  double validate(Object? input) {
    final value = const _DoubleOption(
      0,
      minimum: .negativeInfinity,
      maximum: .infinity,
    ).validate(input);
    return value == 0 ? defaultValue : value.clamp(6, 100).toDouble();
  }

  @override
  double compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    double value,
  ) => env.fontInfo.fontSize;
}

class const _FontVariationsOption()
    extends _OptionDefinition<EditorFontVariations> {
  this : super(.off);

  @override
  EditorFontVariations validate(Object? input) => switch (input) {
    final EditorFontVariations value => value,
    'true' => .translate,
    'false' => .off,
    final String settings => .new(settings),
    _ => _toBool(input) ? .translate : .off,
  };

  @override
  EditorFontVariations compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    EditorFontVariations value,
  ) => .new(env.fontInfo.fontVariationSettings);
}

class const _FontWeightOption() extends _OptionDefinition<String> {
  this : super('normal');

  @override
  String validate(Object? input) {
    if (input case 'normal' || 'bold') {
      return input! as String;
    }
    // No number gives 0, which is not in the limits.
    final weight = clampedInt(input, 0, minimum: 1, maximum: 1000);
    return weight == 0 ? defaultValue : '$weight';
  }
}

class const _LineHeightOption() extends _DoubleOption {
  this : super(0, minimum: 0, maximum: 150);

  @override
  double compute(
    EnvironmentalOptions env,
    ComputedEditorOptions options,
    double value,
  ) => env.fontInfo.lineHeight.toDouble();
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
    int? accessibilityPageSize,
    bool? allowVariableLineHeights,
    bool? allowVariableFontsInAccessibilityMode,
    bool? allowVariableFonts,
    String? ariaLabel,
    bool? ariaRequired,
    EditorAutoClosingStrategy? autoClosingBrackets,
    EditorAutoClosingStrategy? autoClosingComments,
    EditorAutoClosingEditStrategy? autoClosingDelete,
    EditorAutoClosingEditStrategy? autoClosingOvertype,
    EditorAutoClosingStrategy? autoClosingQuotes,
    EditorAutoIndentStrategy? autoIndent,
    bool? autoIndentOnPaste,
    bool? autoIndentOnPasteWithinString,
    EditorAutoSurroundStrategy? autoSurround,
    bool? columnSelection,
    EditorCommentsOptions? comments,
    EditorSmartSelectOptions? smartSelect,
    MatchBrackets? matchBrackets,
    EditorFindOptions? find,
    bool? folding,
    FoldingStrategy? foldingStrategy,
    bool? foldingHighlight,
    bool? foldingImportsByDefault,
    int? foldingMaximumRegions,
    bool? unfoldOnClickAfterEndOfLine,
    String? fontFamily,
    EditorFontLigatures? fontLigatures,
    double? fontSize,
    EditorFontVariations? fontVariations,
    String? fontWeight,
    FullwidthCharacterWidth? fullwidthCharacterWidth,
    bool? glyphMargin,
    EditorGuidesOptions? guides,
    bool? hideCursorInOverviewRuler,
    EditorHoverOptions? hover,
    double? letterSpacing,
    LineDecorationsWidth? lineDecorationsWidth,
    double? lineHeight,
    EditorLineNumbers? lineNumbers,
    int? lineNumbersMinChars,
    EditorMinimapOptions? minimap,
    EditorStickyScrollOptions? stickyScroll,
    bool? stickyTabStops,
    bool? copyWithSyntaxHighlighting,
    CursorBlinking? cursorBlinking,
    int? cursorHeight,
    CursorSmoothCaretAnimation? cursorSmoothCaretAnimation,
    CursorStyle? overtypeCursorStyle,
    CursorStyle? cursorStyle,
    int? cursorSurroundingLines,
    CursorSurroundingLinesStyle? cursorSurroundingLinesStyle,
    int? cursorWidth,
    bool? disableMonospaceOptimizations,
    ExperimentalWhitespaceRendering? experimentalWhitespaceRendering,
    bool? renderControlCharacters,
    RenderFinalNewline? renderFinalNewline,
    RenderLineHighlight? renderLineHighlight,
    bool? renderLineHighlightOnlyWhenFocus,
    RenderWhitespace? renderWhitespace,
    int? revealHorizontalRightPadding,
    int? stopRenderingLineAfter,
    bool? emptySelectionClipboard,
    bool? multiCursorMergeOverlapping,
    MultiCursorPaste? multiCursorPaste,
    int? multiCursorLimit,
    OccurrencesHighlight? occurrencesHighlight,
    int? occurrencesHighlightDelay,
    bool? occurrencesHighlightFromAllProviders,
    MultiCursorModifier? multiCursorModifier,
    bool? doubleClickSelectsBlock,
    bool? scrollOnMiddleClick,
    bool? selectionClipboard,
    bool? selectionHighlight,
    int? selectionHighlightMaxLength,
    bool? selectionHighlightMultiline,
    bool? selectOnLineNumbers,
    SelectedTextMatchMode? selectedTextMatchMode,
    bool? overtypeOnPaste,
    bool? overviewRulerBorder,
    int? overviewRulerLanes,
    EditorPadding? padding,
    EditorQuickSuggestionsOptions? quickSuggestions,
    int? quickSuggestionsDelay,
    bool? acceptSuggestionOnCommitCharacter,
    AcceptSuggestionOnEnter? acceptSuggestionOnEnter,
    SnippetSuggestions? snippetSuggestions,
    EditorSuggestOptions? suggest,
    int? suggestFontSize,
    int? suggestLineHeight,
    bool? suggestOnTriggerCharacters,
    SuggestSelection? suggestSelection,
    TabCompletion? tabCompletion,
    bool? readOnly,
    RenderValidationDecorations? renderValidationDecorations,
    bool? roundedSelection,
    List<EditorRuler>? rulers,
    EditorScrollbarOptions? scrollbar,
    bool? scrollBeyondLastLine,
    int? scrollBeyondLastColumn,
    ShowFoldingControls? showFoldingControls,
    bool? smoothScrolling,
    MouseStyle? mouseStyle,
    double? mouseWheelScrollSensitivity,
    double? fastScrollSensitivity,
    bool? mouseWheelZoom,
    bool? scrollPredominantAxis,
    bool? inertialScroll,
    bool? tabFocusMode,
    bool? trimWhitespaceOnDelete,
    EditorUnicodeHighlightOptions? unicodeHighlight,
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
         .accessibilityPageSize: ?accessibilityPageSize,
         .allowVariableLineHeights: ?allowVariableLineHeights,
         .allowVariableFontsInAccessibilityMode:
             ?allowVariableFontsInAccessibilityMode,
         .allowVariableFonts: ?allowVariableFonts,
         .ariaLabel: ?ariaLabel,
         .ariaRequired: ?ariaRequired,
         .autoClosingBrackets: ?autoClosingBrackets,
         .autoClosingComments: ?autoClosingComments,
         .autoClosingDelete: ?autoClosingDelete,
         .autoClosingOvertype: ?autoClosingOvertype,
         .autoClosingQuotes: ?autoClosingQuotes,
         .autoIndent: ?autoIndent,
         .autoIndentOnPaste: ?autoIndentOnPaste,
         .autoIndentOnPasteWithinString: ?autoIndentOnPasteWithinString,
         .autoSurround: ?autoSurround,
         .columnSelection: ?columnSelection,
         .comments: ?comments,
         .smartSelect: ?smartSelect,
         .matchBrackets: ?matchBrackets,
         .find: ?find,
         .folding: ?folding,
         .foldingStrategy: ?foldingStrategy,
         .foldingHighlight: ?foldingHighlight,
         .foldingImportsByDefault: ?foldingImportsByDefault,
         .foldingMaximumRegions: ?foldingMaximumRegions,
         .unfoldOnClickAfterEndOfLine: ?unfoldOnClickAfterEndOfLine,
         .fontFamily: ?fontFamily,
         .fontLigatures: ?fontLigatures,
         .fontSize: ?fontSize,
         .fontVariations: ?fontVariations,
         .fontWeight: ?fontWeight,
         .fullwidthCharacterWidth: ?fullwidthCharacterWidth,
         .glyphMargin: ?glyphMargin,
         .guides: ?guides,
         .hideCursorInOverviewRuler: ?hideCursorInOverviewRuler,
         .hover: ?hover,
         .letterSpacing: ?letterSpacing,
         .lineDecorationsWidth: ?lineDecorationsWidth,
         .lineHeight: ?lineHeight,
         .lineNumbers: ?lineNumbers,
         .lineNumbersMinChars: ?lineNumbersMinChars,
         .minimap: ?minimap,
         .stickyScroll: ?stickyScroll,
         .stickyTabStops: ?stickyTabStops,
         .copyWithSyntaxHighlighting: ?copyWithSyntaxHighlighting,
         .cursorBlinking: ?cursorBlinking,
         .cursorHeight: ?cursorHeight,
         .cursorSmoothCaretAnimation: ?cursorSmoothCaretAnimation,
         .overtypeCursorStyle: ?overtypeCursorStyle,
         .cursorStyle: ?cursorStyle,
         .cursorSurroundingLines: ?cursorSurroundingLines,
         .cursorSurroundingLinesStyle: ?cursorSurroundingLinesStyle,
         .cursorWidth: ?cursorWidth,
         .disableMonospaceOptimizations: ?disableMonospaceOptimizations,
         .experimentalWhitespaceRendering: ?experimentalWhitespaceRendering,
         .renderControlCharacters: ?renderControlCharacters,
         .renderFinalNewline: ?renderFinalNewline,
         .renderLineHighlight: ?renderLineHighlight,
         .renderLineHighlightOnlyWhenFocus: ?renderLineHighlightOnlyWhenFocus,
         .renderWhitespace: ?renderWhitespace,
         .revealHorizontalRightPadding: ?revealHorizontalRightPadding,
         .stopRenderingLineAfter: ?stopRenderingLineAfter,
         .emptySelectionClipboard: ?emptySelectionClipboard,
         .multiCursorMergeOverlapping: ?multiCursorMergeOverlapping,
         .multiCursorPaste: ?multiCursorPaste,
         .multiCursorLimit: ?multiCursorLimit,
         .occurrencesHighlight: ?occurrencesHighlight,
         .occurrencesHighlightDelay: ?occurrencesHighlightDelay,
         .occurrencesHighlightFromAllProviders:
             ?occurrencesHighlightFromAllProviders,
         .multiCursorModifier: ?multiCursorModifier,
         .doubleClickSelectsBlock: ?doubleClickSelectsBlock,
         .scrollOnMiddleClick: ?scrollOnMiddleClick,
         .selectionClipboard: ?selectionClipboard,
         .selectionHighlight: ?selectionHighlight,
         .selectionHighlightMaxLength: ?selectionHighlightMaxLength,
         .selectionHighlightMultiline: ?selectionHighlightMultiline,
         .selectOnLineNumbers: ?selectOnLineNumbers,
         .selectedTextMatchMode: ?selectedTextMatchMode,
         .overtypeOnPaste: ?overtypeOnPaste,
         .overviewRulerBorder: ?overviewRulerBorder,
         .overviewRulerLanes: ?overviewRulerLanes,
         .padding: ?padding,
         .quickSuggestions: ?quickSuggestions,
         .quickSuggestionsDelay: ?quickSuggestionsDelay,
         .acceptSuggestionOnCommitCharacter: ?acceptSuggestionOnCommitCharacter,
         .acceptSuggestionOnEnter: ?acceptSuggestionOnEnter,
         .snippetSuggestions: ?snippetSuggestions,
         .suggest: ?suggest,
         .suggestFontSize: ?suggestFontSize,
         .suggestLineHeight: ?suggestLineHeight,
         .suggestOnTriggerCharacters: ?suggestOnTriggerCharacters,
         .suggestSelection: ?suggestSelection,
         .tabCompletion: ?tabCompletion,
         .readOnly: ?readOnly,
         .renderValidationDecorations: ?renderValidationDecorations,
         .roundedSelection: ?roundedSelection,
         .rulers: ?rulers,
         .scrollbar: ?scrollbar,
         .scrollBeyondLastLine: ?scrollBeyondLastLine,
         .scrollBeyondLastColumn: ?scrollBeyondLastColumn,
         .showFoldingControls: ?showFoldingControls,
         .smoothScrolling: ?smoothScrolling,
         .mouseStyle: ?mouseStyle,
         .mouseWheelScrollSensitivity: ?mouseWheelScrollSensitivity,
         .fastScrollSensitivity: ?fastScrollSensitivity,
         .mouseWheelZoom: ?mouseWheelZoom,
         .scrollPredominantAxis: ?scrollPredominantAxis,
         .inertialScroll: ?inertialScroll,
         .tabFocusMode: ?tabFocusMode,
         .trimWhitespaceOnDelete: ?trimWhitespaceOnDelete,
         .unicodeHighlight: ?unicodeHighlight,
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
  /// [EditorOption] or those of earlier versions. Other names are ignored.
  factory fromJson(Map<String, Object?> json) {
    final settings = migrateOptions(json);
    return ._({
      for (final option in EditorOption.values)
        if (!option.isComputed && settings.containsKey(option.name))
          option: settings[option.name],
    });
  }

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
              // These sets are not merged but take the place of the ones before.
              key: key == 'allowedCharacters' || key == 'allowedLocales'
                  ? value
                  : _merge(parts[key], value),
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
