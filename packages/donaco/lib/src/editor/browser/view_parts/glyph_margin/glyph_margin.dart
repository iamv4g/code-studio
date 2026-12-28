import 'dart:math' as math;

import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/model.dart';
import '../../../common/model/text_model.dart';
import '../../../common/view_layout/view_lines_viewport_data.dart';
import '../../../common/view_model/view_model_impl.dart';

/// Keeps the lanes of [_viewModel] for the signs that decorations have in the
/// glyph margin.
class GlyphLanes(final ViewModel _viewModel) {
  int? _version;

  /// Finds the lanes again if a sign has come, gone or moved to another line. Has
  /// to be called before each picture. Returns how many lanes the margin needs.
  ///
  /// Upstream finds them again after each letter.
  int update() {
    final ViewModel(:model, glyphLanes: lanes) = _viewModel;
    if (model.marginDecorationsVersion != _version) {
      final signs = model.getAllMarginDecorations();
      lanes.reset(
        signs.fold<int>(
          0,
          (last, it) => math.max(last, it.range.endLineNumber),
        ),
      );
      // First the lanes that all lines have, so that they count in each. Upstream
      // counts them only from the line of their sign on, until the next letter.
      for (final isPersistent in const [true, false]) {
        for (final ModelDecoration(:range, :options) in signs) {
          // It is there wherever a decoration has a sign.
          final ModelDecorationGlyphMarginOptions(:position, :persistLane) =
              options.glyphMargin!;
          if (persistLane == isPersistent) {
            lanes.push(position, range, persist: isPersistent);
          }
        }
      }
      _version = model.marginDecorationsVersion;
    }
    return lanes.requiredLanes;
  }
}

/// What a line in view has in one lane of the glyph margin.
class const Glyph({
  /// The place of the lane among those of the line.
  required final int laneIndex,

  /// The classes of all decorations that are seen here, with spaces between them.
  required final String className,
});

extension GlyphsInView on ViewportData {
  /// The signs of each line that has some, by their lanes from the left.
  ///
  /// Of several in one lane those with the highest `zIndex` are seen, together.
  Map<int, List<Glyph>> findGlyphs(ViewModel viewModel) {
    if (!viewModel.model.hasMarginDecorations) {
      // Many others can be in view, such as what a search has found.
      return const {};
    }
    // The classes in a lane of a line, with their zIndex
    final found = <int, Map<int, (int zIndex, Set<String> classNames)>>{};
    for (final decoration in getDecorationsInViewport()) {
      final ModelDecorationOptions(
        :glyphMarginClassName,
        :glyphMargin,
        :zIndex,
      ) = decoration.options;
      if (glyphMarginClassName == null) {
        continue;
      }
      final Range(startLineNumber: first, endLineNumber: last) =
          decoration.range;
      for (
        var line = math.max(first, startLineNumber);
        line <= math.min(last, endLineNumber);
        line++
      ) {
        final lanes = viewModel.glyphLanes.getLanesAtLine(
          viewModel.coordinatesConverter
              .convertViewPositionToModelPosition(Position(line, 0))
              .lineNumber,
        );
        final ofLine = found[line] ??= {};
        final lane = lanes.indexOf(glyphMargin!.position);
        final before = ofLine[lane];
        if (before == null || zIndex > before.$1) {
          ofLine[lane] = (zIndex, {glyphMarginClassName});
        } else if (zIndex == before.$1) {
          before.$2.add(glyphMarginClassName);
        }
      }
    }
    return {
      for (final MapEntry(key: line, value: ofLine) in found.entries)
        line: [
          for (final lane in ofLine.keys.toList()..sort())
            Glyph(
              laneIndex: lane,
              className: (ofLine[lane]!.$2.toList()..sort()).join(' '),
            ),
        ],
    };
  }
}
