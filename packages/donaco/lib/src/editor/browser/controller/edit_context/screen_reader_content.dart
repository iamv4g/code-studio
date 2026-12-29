import '../../../../nls.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/editor_common.dart';
import '../../../common/view_event_handler.dart';
import '../../../common/view_events.dart';
import '../../../common/view_model/view_context.dart';
import 'screen_reader_page.dart';

const _kNls = Nls('vs/editor/browser/controller/editContext/screenReaderUtils');

/// What a screen reader finds of an editor: a field with a name, and the text around
/// the cursor while one listens and the editor has the focus.
///
/// It hears what changes, but the text is only read when somebody asks for it.
class ScreenReaderContent(
  final ViewContext _context, {

  /// How many lines there are at once, or null for those of the selection.
  required final int? Function() _linesPerPage,
}) extends ViewEventHandler {
  /// Called when a screen reader would find something else.
  void Function()? onChanged;
  ScreenReaderPage? _page;

  /// Which connection to the text input types into the field, if a browser does.
  int get inputId => _inputId;
  int _inputId = 0;
  set inputId(int value) {
    _inputId = value;
    onChanged?.call();
  }

  this {
    _context.addEventHandler(this);
  }

  @override
  void dispose() {
    onChanged = null;
    _context.removeEventHandler(this);
    super.dispose();
  }

  @override
  void handleEvents(List<ViewEvent> events) {
    if (onChanged case final onChanged? when events.any(_concerns)) {
      onChanged();
    }
  }

  bool _concerns(ViewEvent event) => switch (event) {
    ViewConfigurationChangedEvent() => _optionsTold.any(event.hasChanged),
    ViewFocusChangedEvent() => true,
    ViewCursorStateChangedEvent() ||
    ViewFlushedEvent() ||
    ViewLineMappingChangedEvent() ||
    ViewLinesChangedEvent() ||
    ViewLinesDeletedEvent() ||
    ViewLinesInsertedEvent() => hasFocus && _isHeard,
    _ => false,
  };

  static const _optionsTold = <EditorOption<Object?>>[
    .accessibilitySupport,
    .accessibilityPageSize,
    .ariaLabel,
    .ariaRequired,
    .readOnly,
  ];

  ComputedEditorOptions get _options => _context.configuration.options;
  bool get _isHeard => _options.get(.accessibilitySupport) == .enabled;
  bool get hasFocus => _context.viewModel.hasFocus;

  /// The name of the editor, or that a screen reader finds no text in it.
  String get label => _options.get(.accessibilitySupport) == .disabled
      ? _kNls.localize(
          'accessibilityModeOff',
          'The editor is not accessible at this time.',
        )
      : _options.get(.ariaLabel) ??
            const Nls('vs/editor/common/config/editorOptions')
                .localize('editorViewAccessibleLabel', 'Editor content');

  bool get isReadOnly => _options.get(.readOnly);
  bool get isRequired => _options.get(.ariaRequired);

  /// The text around the cursor, or null while nobody listens.
  ///
  /// Without the focus it stays what it was with it, as in upstream: another editor
  /// can type in the same text, and nobody is told that here.
  ScreenReaderPage? read() {
    if (hasFocus && !_context.viewModel.isDisposed) {
      _page = _isHeard ? _readNow() : null;
    }
    return _page;
  }

  ScreenReaderPage _readNow() =>
      .ofCursor(_context.viewModel, linesPerPage: _linesPerPage());

  /// Selects between two offsets of [page], as a screen reader does that moves the
  /// cursor itself. When the text is another one meanwhile, nobody knows what was
  /// meant.
  void select(ScreenReaderPage page, int anchorOffset, int cursorOffset) {
    final viewModel = _context.viewModel;
    if (viewModel.isDisposed || !hasFocus || !_isHeard) {
      return;
    }
    final present = _readNow();
    if (!present.isSameAs(page)) {
      return;
    }
    viewModel
      ..model.pushStackElement()
      ..setSelections(kKeyboardSource, [
        present.selectionBetween(anchorOffset, cursorOffset),
      ], .explicit)
      ..revealAllCursors(kKeyboardSource, horizontally: true);
  }
}
