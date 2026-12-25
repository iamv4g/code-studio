import 'core/range.dart';
import 'core/selection.dart';
import 'cursor_events.dart';
import 'editor_common.dart';

/// Something that the view has to show.
///
/// Only what the cursors send. The rest comes with the view model.
sealed class const ViewEvent();

/// The cursors have other states, or the text around them has changed.
class const ViewCursorStateChangedEvent({
  /// The selections in the lines of the view.
  required final List<Selection> selections,

  /// The selections in the text.
  required final List<Selection> modelSelections,
  required final CursorChangeReason reason,
}) extends ViewEvent;

/// Where a place is in the view after scrolling to it.
enum VerticalRevealType {
  simple,
  center,
  centerIfOutsideViewport,
  top,
  bottom,
  nearTop,
  nearTopIfOutsideViewport,
}

/// The view has to scroll until something can be seen.
sealed class const ViewRevealEvent({
  /// Source of the call that caused the event.
  required final String source,

  /// Reduce the revealing to a minimum (e.g. avoid scrolling if the bounding box
  /// is visible and near the viewport edge).
  required final bool isMinimal,

  /// The vertical reveal strategy.
  required final VerticalRevealType verticalType,

  /// If true: there should be a horizontal & vertical revealing.
  /// If false: there should be just a vertical revealing.
  required final bool revealsHorizontally,
  required final ScrollType scrollType,
}) extends ViewEvent;

class const ViewRevealRangeRequestEvent(
  /// In the lines of the view.
  final Range range, {
  required super.source,
  required super.isMinimal,
  required super.verticalType,
  required super.revealsHorizontally,
  required super.scrollType,
}) extends ViewRevealEvent;

class const ViewRevealSelectionsRequestEvent(
  /// In the lines of the view, that of the primary cursor first.
  final List<Selection> selections, {
  required super.source,
  required super.isMinimal,
  required super.verticalType,
  required super.revealsHorizontally,
  required super.scrollType,
}) extends ViewRevealEvent;
