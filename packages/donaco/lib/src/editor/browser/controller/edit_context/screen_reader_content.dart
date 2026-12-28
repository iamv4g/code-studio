import '../../../../nls.dart';
import '../../../common/editor_common.dart';
import '../../../common/view_event_handler.dart';
import '../../../common/view_events.dart';
import '../../../common/view_model/view_context.dart';
import 'screen_reader_page.dart';

const _kNls = Nls('vs/editor/browser/controller/editContext/screenReaderUtils');

/// What a screen reader finds of an editor: a field with a name, and the text around
/// the cursor while one listens.
///
/// It hears what changes, but the text is only read when somebody asks for it.
class ScreenReaderContent(
  final ViewContext _context, {

  /// How many lines there are at once, or null for those of the selection.
  required final int? Function() _linesPerPage,

  /// Called when a screen reader would find something else.
  required final void Function() _onChanged,
}) extends ViewEventHandler {
  this {
    _context.addEventHandler(this);
  }

  @override
  void dispose() {
    _context.removeEventHandler(this);
    super.dispose();
  }

  @override
  bool handleEvent(ViewEvent event) {
    switch (event) {
      case ViewConfigurationChangedEvent() ||
          ViewCursorStateChangedEvent() ||
          ViewFlushedEvent() ||
          ViewLineMappingChangedEvent() ||
          ViewLinesChangedEvent() ||
          ViewLinesDeletedEvent() ||
          ViewLinesInsertedEvent():
        _onChanged();
      default:
    }
    // It is not painted.
    return false;
  }

  /// The name of the editor, or that a screen reader finds no text in it.
  String get label {
    final options = _context.configuration.options;
    return options.get(.accessibilitySupport) == .disabled
        ? _kNls.localize(
            'accessibilityModeOff',
            'The editor is not accessible at this time.',
          )
        : options.get(.ariaLabel) ??
              const Nls('vs/editor/common/config/editorOptions')
                  .localize('editorViewAccessibleLabel', 'Editor content');
  }

  bool get isReadOnly => _context.configuration.options.get(.readOnly);
  bool get isRequired => _context.configuration.options.get(.ariaRequired);

  /// The text around the cursor, or null while nobody listens.
  ScreenReaderPage? read() =>
      !_context.viewModel.isDisposed &&
          _context.configuration.options.get(.accessibilitySupport) == .enabled
      ? .ofCursor(_context.viewModel, linesPerPage: _linesPerPage())
      : null;

  /// Selects between two offsets of [page], as a screen reader does that moves the
  /// cursor itself. When the text is another one meanwhile, nobody knows what was
  /// meant.
  void select(ScreenReaderPage page, int anchorOffset, int cursorOffset) {
    final present = read();
    if (present == null ||
        present.text != page.text ||
        present.start != page.start) {
      return;
    }
    _context.viewModel
      ..model.pushStackElement()
      ..setSelections(kKeyboardSource, [
        present.selectionBetween(anchorOffset, cursorOffset),
      ])
      ..revealAllCursors(kKeyboardSource, horizontally: true);
  }
}
