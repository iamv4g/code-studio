import '../../../../nls.dart';
import '../../../../platform/theme/common/color_utils.dart';
import '../../../../platform/theme/common/colors/editor_colors.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/model.dart';
import '../../../common/model/text_model.dart';
import 'folding_model.dart';

const _kNls = Nls('vs/editor/contrib/folding/browser/foldingDecorations');

/// Background color behind folded ranges. It must not be opaque, so that decorations below
/// it can be seen.
const kEditorFoldBackground = ColorContribution(
  'editor.foldBackground',
  light: .transparent(kEditorSelectionBackground, 0.3),
  dark: .transparent(kEditorSelectionBackground, 0.3),
  hcDark: null,
  hcLight: null,
);

/// Color of the collapsed text after the first line of a folded range.
const kEditorFoldPlaceholderForeground = ColorContribution(
  'editor.foldPlaceholderForeground',
  light: .hex('#808080'),
  dark: .hex('#808080'),
  hcDark: null,
  hcLight: null,
);

/// How the regions of [_text] look in [_editor], by its options.
class FoldingDecorations(final CodeEditor _editor, final ITextModel _text)
    implements IDecorationProvider {
  this {
    readOptions();
  }

  late ShowFoldingControls _showControls;
  late bool _highlights;

  /// Takes the look from the options again.
  void readOptions() {
    _showControls = _editor.getOption(.showFoldingControls);
    _highlights = _editor.getOption(.foldingHighlight);
  }

  @override
  ModelDecorationOptions getDecorationOptions({
    required bool isCollapsed,
    required bool isHidden,
    required bool isManual,
  }) => switch (_showControls) {
    _ when isHidden => _hidden,
    .never when !isCollapsed => _expandedWithoutControl,
    .never when _highlights => _highlightedWithoutControl,
    .never => _collapsedWithoutControl,
    _ when isCollapsed && _highlights =>
      isManual ? _manuallyHighlighted : _highlighted,
    _ when isCollapsed => isManual ? _manuallyCollapsed : _collapsed,
    .always => isManual ? _manuallyExpanded : _expanded,
    .mouseover => isManual ? _manuallyExpandedAutoHide : _expandedAutoHide,
  };

  @override
  T? changeDecorations<T>(
    T Function(IModelDecorationsChangeAccessor accessor) change,
  ) => _editor.hasOpenText && identical(_editor.text, _text)
      ? _editor.changeDecorations(change)
      : null;

  static const _manualPart = 'manual-';

  static ModelDecorationOptions _folded(
    String name, {
    bool isManual = false,
    bool isHighlighted = false,
    bool hasControl = true,
  }) => ModelDecorationOptions(
    description: name,
    stickiness: .alwaysGrowsWhenTypingAtEdges,
    afterContentClassName: 'inline-folded',
    className: isHighlighted ? 'folded-background' : null,
    minimap: isHighlighted
        ? const ModelDecorationMinimapOptions(
            color: ThemeDecorationColor(kEditorFoldBackground),
            position: .inline,
          )
        : null,
    isWholeLine: true,
    linesDecorationsTooltip: _kNls.localize(
      'linesCollapsed',
      'Click to expand the range.',
    ),
    firstLineDecorationClassName: hasControl
        ? 'codicon codicon-folding-${isManual ? _manualPart : ''}collapsed'
        : null,
  );

  static ModelDecorationOptions _open(
    String name, {
    bool isManual = false,
    bool isAlwaysShown = false,
  }) => ModelDecorationOptions(
    description: name,
    stickiness: isManual
        ? .alwaysGrowsWhenTypingAtEdges
        : .neverGrowsWhenTypingAtEdges,
    isWholeLine: true,
    firstLineDecorationClassName:
        '${isAlwaysShown ? 'alwaysShowFoldIcons ' : ''}'
        'codicon codicon-folding-${isManual ? _manualPart : ''}expanded',
    linesDecorationsTooltip: _kNls.localize(
      'linesExpanded',
      'Click to collapse the range.',
    ),
  );

  static final _collapsed = _folded('folding-collapsed-visual-decoration');
  static final _highlighted = _folded(
    'folding-collapsed-highlighted-visual-decoration',
    isHighlighted: true,
  );
  static final _manuallyCollapsed = _folded(
    'folding-manually-collapsed-visual-decoration',
    isManual: true,
  );
  static final _manuallyHighlighted = _folded(
    'folding-manually-collapsed-highlighted-visual-decoration',
    isManual: true,
    isHighlighted: true,
  );
  static final _collapsedWithoutControl = _folded(
    'folding-no-controls-range-decoration',
    hasControl: false,
  );
  static final _highlightedWithoutControl = _folded(
    'folding-no-controls-range-decoration',
    isHighlighted: true,
    hasControl: false,
  );

  static final _expanded = _open(
    'folding-expanded-visual-decoration',
    isAlwaysShown: true,
  );
  static final _expandedAutoHide = _open(
    'folding-expanded-auto-hide-visual-decoration',
  );
  static final _manuallyExpanded = _open(
    'folding-manually-expanded-visual-decoration',
    isManual: true,
    isAlwaysShown: true,
  );
  static final _manuallyExpandedAutoHide = _open(
    'folding-manually-expanded-auto-hide-visual-decoration',
    isManual: true,
  );
  static final _expandedWithoutControl = ModelDecorationOptions(
    description: 'folding-no-controls-range-decoration',
    stickiness: .alwaysGrowsWhenTypingAtEdges,
    isWholeLine: true,
  );

  /// Inside of another folded region.
  static final _hidden = ModelDecorationOptions(
    description: 'folding-hidden-range-decoration',
    stickiness: .neverGrowsWhenTypingAtEdges,
  );
}
