import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_model.dart';

/// Gives each region one of three decorations, which [getDecorations] finds again.
class TestDecorationProvider(final ITextModel _text)
    implements IFoldingDecorationProvider {
  static ModelDecorationOptions _options() => ModelDecorationOptions(
    description: 'test',
    stickiness: .neverGrowsWhenTypingAtEdges,
    linesDecorationsClassName: 'folding',
  );

  static final _collapsed = _options();
  static final _expanded = _options();
  static final _hidden = _options();

  @override
  ModelDecorationOptions getDecorationOptions({
    required bool isCollapsed,
    required bool isHidden,
    required bool isManual,
  }) {
    if (isHidden) return _hidden;
    return isCollapsed ? _collapsed : _expanded;
  }

  @override
  T? changeDecorations<T>(
    T Function(IModelDecorationsChangeAccessor accessor) change,
  ) => _text.changeDecorations(change);

  List<(int line, String type)> getDecorations() => [
    for (final decoration in _text.getAllDecorations())
      (
        decoration.range.startLineNumber,
        switch (decoration.options) {
          final options when identical(options, _hidden) => 'hidden',
          final options when identical(options, _collapsed) => 'collapsed',
          _ => 'expanded',
        },
      ),
  ];
}
