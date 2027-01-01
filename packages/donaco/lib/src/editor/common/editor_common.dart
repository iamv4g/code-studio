import 'core/range.dart';
import 'core/selection.dart';
import 'model.dart';

/// Who asks for something when nobody says otherwise.
const kKeyboardSource = 'keyboard';

const kMouseSource = 'mouse';

/// The application or another program asks for it.
const kProgramSource = 'api';

/// The source of cursors that come back with a text that is shown again.
const kRestoreStateSource = 'restoreState';

/// How the view gets to another place.
enum ScrollType { smooth, immediate }

/// A builder and helper for edit operations for a command.
abstract interface class IEditOperationBuilder {
  /// Add a new edit operation (a replace operation).
  ///
  /// [range] is what to replace (delete). It may be empty to represent a simple
  /// insert. [text] may be null to represent a simple delete.
  void addEditOperation(Range range, String? text, {bool forceMoveMarkers});

  /// Add a new edit operation (a replace operation), as [addEditOperation].
  ///
  /// The inverse edits will be accessible in
  /// [ICursorStateComputerData.inverseEditOperations].
  void addTrackedEditOperation(
    Range range,
    String? text, {
    bool forceMoveMarkers,
  });

  /// Track [selection] when applying edit operations.
  ///
  /// A best effort will be made to not grow/expand the selection. An empty
  /// selection will clamp to a nearby character: if [trackPreviousOnEmpty] is
  /// set, it says whether to the previous or the next one.
  ///
  /// Returns a unique identifier.
  String trackSelection(Selection selection, {bool? trackPreviousOnEmpty});
}

/// A helper for computing cursor state after a command.
abstract interface class ICursorStateComputerData {
  /// The inverse edit operations of the added edit operations.
  List<ValidEditOperation> get inverseEditOperations;

  /// Get a previously tracked selection, by the unique identifier [id] that
  /// [IEditOperationBuilder.trackSelection] returned.
  Selection getTrackedSelection(String id);
}

/// A command that modifies text / cursor state on a model.
abstract interface class ICommand {
  /// Signal that this command is inserting automatic whitespace that should be
  /// trimmed if possible.
  bool get insertsAutoWhitespace;

  /// Get the edit operations needed to execute this command on [model], and
  /// give them and the selections to track to [builder].
  void getEditOperations(ITextModel model, IEditOperationBuilder builder);

  /// Compute the cursor state after the edit operations were applied to
  /// [model].
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  );
}
