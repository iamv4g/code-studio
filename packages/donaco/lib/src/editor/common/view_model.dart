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
