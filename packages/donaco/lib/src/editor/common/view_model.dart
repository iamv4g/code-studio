import 'core/position.dart';
import 'core/range.dart';
import 'core/selection.dart';
import 'cursor_common.dart';
import 'cursor_events.dart';
import 'model.dart';
import 'text_model_events.dart';

/// A view of a text model.
///
/// Only what the text model calls. The rest comes with the view model.
abstract interface class IViewModel {
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  );

  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event);
}

/// What the commands of an editor need of its view model.
///
/// It has only what the ported commands use; [IViewModel] takes it over when it
/// is ported.
abstract interface class ICursorViewModel implements ICursorSimpleModel {
  ITextModel get model;
  CursorConfiguration get cursorConfig;

  /// The selections in the text, that of the primary cursor first.
  List<Selection> get selections;

  /// [source] says who asks for it. Returns whether something changed.
  bool setCursorStates(
    String source,
    CursorChangeReason reason,
    List<PartialCursorState> states,
  );

  /// The closing characters that the editor has typed.
  List<Range> get cursorAutoClosedCharacters;

  /// Scrolls to a position of the text.
  void revealPosition(Position position, {bool smooth});
}
