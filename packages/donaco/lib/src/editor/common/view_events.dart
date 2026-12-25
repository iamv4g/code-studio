import '../../base/common/scrollable.dart';
import '../../platform/theme/common/theme_service.dart';
import 'config/editor_options.dart';
import 'core/range.dart';
import 'core/selection.dart';
import 'cursor_events.dart';
import 'editor_common.dart';
import 'text_model_events.dart';

/// Something that the view has to show.
///
/// All lines and columns are those of the view.
sealed class const ViewEvent();

/// An input method begins to put a text together.
class const ViewCompositionStartEvent() extends ViewEvent;

class const ViewCompositionEndEvent() extends ViewEvent;

class const ViewConfigurationChangedEvent(
  final ConfigurationChangedEvent _source,
) extends ViewEvent {
  bool hasChanged(EditorOption<Object?> option) => _source.hasChanged(option);
}

/// The cursors have other states, or the text around them has changed.
class const ViewCursorStateChangedEvent({
  /// The selections in the lines of the view.
  required final List<Selection> selections,

  /// The selections in the text.
  required final List<Selection> modelSelections,
  required final CursorChangeReason reason,
}) extends ViewEvent;

class const ViewDecorationsChangedEvent({
  required final bool affectsMinimap,
  required final bool affectsOverviewRuler,
  required final bool affectsGlyphMargin,
  required final bool affectsLineNumber,
}) extends ViewEvent {
  /// All decorations may be others.
  const new all()
    : this(
        affectsMinimap: true,
        affectsOverviewRuler: true,
        affectsGlyphMargin: true,
        affectsLineNumber: true,
      );

  new ofModel(ModelDecorationsChangedEvent event)
    : this(
        affectsMinimap: event.affectsMinimap,
        affectsOverviewRuler: event.affectsOverviewRuler,
        affectsGlyphMargin: event.affectsGlyphMargin,
        affectsLineNumber: event.affectsLineNumber,
      );
}

/// All lines may be others.
class const ViewFlushedEvent() extends ViewEvent;

class const ViewFocusChangedEvent({required final bool isFocused})
    extends ViewEvent;

/// The configuration of the language has changed, such as its brackets.
class const ViewLanguageConfigurationEvent() extends ViewEvent;

/// The lines of the text have other places in the view, because of wrapping or
/// folding.
class const ViewLineMappingChangedEvent() extends ViewEvent;

class const ViewLinesChangedEvent({
  /// The first line that has changed.
  required final int fromLineNumber,

  /// The number of lines that have changed.
  required final int count,
}) extends ViewEvent;

class const ViewLinesDeletedEvent({
  /// At what line the deletion began (inclusive).
  required final int fromLineNumber,

  /// At what line the deletion stopped (inclusive).
  required final int toLineNumber,
}) extends ViewEvent;

class const ViewLinesInsertedEvent({
  /// Before what line did the insertion begin
  required final int fromLineNumber,

  /// [toLineNumber] - [fromLineNumber] + 1 denotes the number of lines that were
  /// inserted.
  required final int toLineNumber,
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

/// The view shows another part of the text, or the text has another size.
class const ViewScrollChangedEvent(final ScrollEvent source) extends ViewEvent;

class const ViewThemeChangedEvent(final IColorTheme theme) extends ViewEvent;

/// Some lines have other tokens.
class const ViewTokensChangedEvent(
  /// The first and the last line of each range.
  final List<({int fromLineNumber, int toLineNumber})> ranges,
) extends ViewEvent;

/// The numbers of the colors in the tokens stand for other colors.
class const ViewTokensColorsChangedEvent() extends ViewEvent;

/// The space between some lines has changed.
class const ViewZonesChangedEvent() extends ViewEvent;
