import 'dart:async';

import 'package:donaco/donaco.dart';

/// Answers with what a function of the test finds.
class const TestHighlights(
  final FutureOr<List<DocumentHighlight>?> Function(
    ITextModel model,
    Position position,
    CancellationToken token,
  )
  _find,
) implements IDocumentHighlightProvider {
  @override
  FutureOr<List<DocumentHighlight>?> provideDocumentHighlights(
    ITextModel model,
    Position position,
    CancellationToken token,
  ) => _find(model, position, token);
}
