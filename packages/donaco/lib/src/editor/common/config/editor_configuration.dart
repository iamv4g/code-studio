import '../../../base/common/event.dart';
import '../../../base/common/lifecycle.dart';
import 'editor_options.dart';

/// The options of an editor as they are now, with what the view model and its
/// layout tell of the text. What only the owner of an editor and its view do
/// with a configuration is in `EditorConfiguration`.
abstract interface class IEditorConfiguration implements IDisposable {
  ComputedEditorOptions get options;

  /// Fires before [onDidChange], for the view model.
  Event<ConfigurationChangedEvent> get onDidChangeFast;
  Event<ConfigurationChangedEvent> get onDidChange;

  /// The number of lines of the text, for the width of their numbers.
  set modelLineCount(int value);

  /// The number of lines of the view, for the scale of the minimap.
  set viewLineCount(int value);

  /// How many signs stand beside each other in the glyph margin.
  set glyphMarginDecorationLaneCount(int value);
}
