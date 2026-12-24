import '../coordinates_converter.dart';
import '../cursor_common.dart';
import '../model.dart';

/// What the cursors work on.
class const CursorContext(
  final ITextModel model,
  final ICursorSimpleModel viewModel,
  final ICoordinatesConverter coordinatesConverter,
  final CursorConfiguration cursorConfig,
);
