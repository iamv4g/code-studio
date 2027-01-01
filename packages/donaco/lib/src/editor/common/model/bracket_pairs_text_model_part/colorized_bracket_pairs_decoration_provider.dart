import '../../../../platform/theme/common/colors/editor_colors.dart';
import '../../../../platform/theme/common/theme_service.dart';
import '../../core/editor_color_registry.dart';
import '../../core/range.dart';
import '../../model.dart';
import '../../text_model_bracket_pairs.dart';
import '../decoration_provider.dart';
import '../text_model.dart';

/// Gives each bracket a class name for its level, which [themingRegistry] turns
/// into a color.
///
/// The decorations change with `onDidChange` of the brackets of the model.
class ColorizedBracketPairsDecorationProvider(final ITextModel _textModel)
    implements IDecorationProvider {
  /// The version of the text for which [prepare] has made the tree.
  int? _preparedVersion;

  /// Makes the tree of the brackets if there is none yet.
  ///
  /// That fires `onDidChange` of the brackets, whose listeners can edit the text
  /// or change its options. So a query of the model calls this before it reads
  /// anything. Afterwards the query itself fires nothing, unless a listener has
  /// just made the text too long for a tree, or short enough for one.
  void prepare() {
    // To read the length of the text would cost more than a small answer. Once
    // the tree has been asked for, only a new length can drop it or make it in
    // a query. An edit always gives a new version; only overwriteVersionId, on
    // a new model, can bring an old one back.
    final version = _textModel.versionId;
    if (version != _preparedVersion &&
        _textModel.options.bracketPairColorizationOptions.enabled) {
      _preparedVersion = version;
      // The answer is lazy: without a reader nobody searches the tree.
      _textModel.bracketPairs.getBracketsInRange(const Range(1, 1, 1, 1));
    }
  }

  @override
  List<ModelDecoration> getDecorationsInRange(
    Range range, {
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMinimapDecorations = false,
  }) {
    // Read anew each time, so that a listener never sees the colors of options
    // that have just been replaced.
    final (:enabled, :independentColorPoolPerBracketType) =
        _textModel.options.bracketPairColorizationOptions;
    if (!enabled || onlyMinimapDecorations) {
      // The minimap does not render the colors of brackets.
      return const [];
    }
    final decorations = <ModelDecoration>[];
    _textModel.bracketPairs
        .getBracketsInRange(range, onlyColorizedBrackets: true)
        .iterate((bracket) {
          final level = independentColorPoolPerBracketType
              ? bracket.nestingLevelOfEqualBracketType
              : bracket.nestingLevel;
          decorations.add(
            _BracketDecoration(
              bracket,
              bracket.isInvalid
                  ? _unexpectedClosingBracket
                  : _optionsOfLevels[level % _kLevelCount],
            ),
          );
          return true;
        });
    return decorations;
  }

  @override
  List<ModelDecoration> getAllDecorations({
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMinimapDecorations = false,
  }) => getDecorationsInRange(
    _textModel.fullModelRange,
    onlyMinimapDecorations: onlyMinimapDecorations,
  );
}

/// A bracket as a decoration. Its [id] is only made when somebody asks for it.
class _BracketDecoration(
  final BracketInfo _bracket,
  @override final ModelDecorationOptions options,
) implements ModelDecoration {
  @override
  String get id => 'bracket${_bracket.range}-${_bracket.nestingLevel}';

  @override
  int get ownerId => 0;

  @override
  Range get range => _bracket.range;
}

const _kUnexpectedClosingBracketClassName = 'unexpected-closing-bracket';

/// The number of class names for levels, after which they begin again. It is a
/// multiple of each number of colors that a theme can show, except of 4.
const _kLevelCount = 30;

String _classNameOfLevel(int level) => 'bracket-highlighting-$level';

ModelDecorationOptions _optionsWith(String inlineClassName) =>
    ModelDecorationOptions(
      description: 'BracketPairColorization',
      inlineClassName: inlineClassName,
    );

final _unexpectedClosingBracket = _optionsWith(
  _kUnexpectedClosingBracketClassName,
);

final List<ModelDecorationOptions> _optionsOfLevels = .generate(
  _kLevelCount,
  (level) => _optionsWith(_classNameOfLevel(level)),
  growable: false,
);

const _kColorsOfLevels = [
  kEditorBracketHighlightingForeground1,
  kEditorBracketHighlightingForeground2,
  kEditorBracketHighlightingForeground3,
  kEditorBracketHighlightingForeground4,
  kEditorBracketHighlightingForeground5,
  kEditorBracketHighlightingForeground6,
];

/// Gives the brackets of each level the next color of [theme] that is visible.
/// Without a visible one they look like the text around them.
void _addBracketStyles(IColorTheme theme, AddStyle addStyle) {
  if (theme.getColor(kEditorBracketHighlightingUnexpectedBracketForeground)
      case final color?) {
    addStyle(_kUnexpectedClosingBracketClassName, ClassStyle(color: color));
  }

  final colors = [
    for (final color in _kColorsOfLevels)
      if (theme.getColor(color) case final color? when !color.isTransparent)
        color,
  ];
  if (colors.isEmpty) {
    return;
  }
  for (var level = 0; level < _kLevelCount; level++) {
    addStyle(
      _classNameOfLevel(level),
      ClassStyle(color: colors[level % colors.length]),
    );
  }
}

/// Who gives styles to the class names of the decorations of the editor.
///
/// A contribution registers its own participant when the application adds it.
final themingRegistry = ThemingRegistry(const [
  _addBracketStyles,
  _addBracketMatchStyle,
  _addFindMatchStyles,
]);

/// The brackets in frames have their own color before that of their level, if [theme]
/// has one.
void _addBracketMatchStyle(IColorTheme theme, AddStyle addStyle) {
  if (theme.getColor(kEditorBracketMatchForeground) case final color?) {
    addStyle('bracket-match-inline', ClassStyle(color: color), priority: 1);
  }
}

/// What was found has the colors of [theme] for it, if there are any.
void _addFindMatchStyles(IColorTheme theme, AddStyle addStyle) {
  if (theme.getColor(kEditorFindMatchHighlightForeground) case final color?) {
    addStyle('findMatchInline', ClassStyle(color: color));
  }
  if (theme.getColor(kEditorFindMatchForeground) case final color?) {
    addStyle('currentFindMatchInline', ClassStyle(color: color));
  }
}
