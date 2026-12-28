import '../../../common/core/range.dart';
import '../../../common/view_layout/view_layout.dart';
import '../../../common/view_model/view_model_decoration.dart';

/// The box of a decoration around whole lines, with the spaces between them. It is
/// counted from the upper left corner of the text, and goes as far beyond its right side
/// as [beyondRight] says.
typedef DecorationBlock = ({
  String className,
  double left,
  double beyondRight,
  double top,
  double height,
});

extension BlocksInLayout on ViewLayout {
  /// The blocks of [decorations], which are in lines of the view.
  List<DecorationBlock> findBlocks(Iterable<ViewModelDecoration> decorations) {
    final blocks = <DecorationBlock>[];
    for (final ViewModelDecoration(:range, :options) in decorations) {
      final className = options.blockClassName;
      if (className == null) {
        continue;
      }
      final Range(startLineNumber: first, endLineNumber: last) = range;
      final int top;
      final int bottom;
      if (options.blockIsAfterEnd) {
        // The space behind the last line
        top = getVerticalOffsetAfterLineNumber(last);
        bottom = getVerticalOffsetAfterLineNumber(last, includeViewZones: true);
      } else {
        top = getVerticalOffsetForLineNumber(first, includeViewZones: true);
        bottom = range.isEmpty && !options.blockDoesNotCollapse
            // The space in front of the line
            ? getVerticalOffsetForLineNumber(first)
            : getVerticalOffsetAfterLineNumber(last, includeViewZones: true);
      }
      final padding = options.blockPadding;
      blocks.add((
        className: className,
        left: -(padding?.left ?? 0),
        beyondRight: padding?.right ?? 0,
        top: top - (padding?.top ?? 0),
        height: bottom - top + (padding?.top ?? 0) + (padding?.bottom ?? 0),
      ));
    }
    return blocks;
  }
}
