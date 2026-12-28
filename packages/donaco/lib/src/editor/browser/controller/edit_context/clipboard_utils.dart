import 'dart:convert';

import '../../../../base/common/platform.dart';
import '../../../common/view_model/view_model_impl.dart';
import '../../view/view_controller.dart';

/// What pasting needs to know of a text beside the text itself.
class const ClipboardMetadata({
  /// Whether it is a whole line, copied without a selection.
  final bool isFromEmptySelection = false,

  /// Whether it was selected as a block of columns.
  final bool isBlock = false,

  /// The text of each cursor if there were several texts.
  final List<String>? multicursorText,

  /// The language of the text if that is known.
  final String? mode,
}) {
  /// The format under which VS Code has it in the clipboard, with [toJson] as text.
  static const mimeType = 'vscode-editor-data';
  static const _version = 1;

  /// Reads what [toJson] or VS Code has written. Anything else is null.
  static ClipboardMetadata? parse(String source) {
    try {
      if (jsonDecode(source)
          case <String, Object?>{'version': _version} && final json) {
        final rows = json['multicursorText'];
        return .new(
          isFromEmptySelection: json['isFromEmptySelection'] == true,
          isBlock: json['isBlock'] == true,
          multicursorText: rows is List<Object?>
              ? rows.cast<String>().toList()
              : null,
          mode: switch (json['mode']) {
            final String mode => mode,
            _ => null,
          },
        );
      }
    } on FormatException {
      // Something else wrote it.
    } on TypeError {
      // The same, with rows that are no texts.
    }
    return null;
  }

  String toJson() => jsonEncode({
    'version': _version,
    'isFromEmptySelection': isFromEmptySelection,
    'isBlock': isBlock,
    'multicursorText': multicursorText,
    'mode': mode,
  });

  /// Whether pasting does the same without it.
  bool get isPlain =>
      !isFromEmptySelection &&
      !isBlock &&
      multicursorText == null &&
      mode == null;
}

/// A file in the clipboard. Its path can be unknown.
typedef ClipboardFile = ({String name, String? path});

/// What is in a clipboard.
class const ClipboardContent({
  final String text = '',
  final ClipboardMetadata? metadata,
  final List<ClipboardFile> files = const [],
}) {
  /// What an editor pastes: for files their paths, if there is no text.
  String get textToPaste => text.isEmpty && metadata == null
      ? [for (final (:name, :path) in files) path ?? name].join('\n')
      : text;
}

/// Where editors copy to and paste from.
///
/// An application can have one with more formats than text. It writes
/// [ClipboardMetadata.toJson] as [ClipboardMetadata.mimeType], and other
/// applications then get what belongs to the text.
abstract interface class IEditorClipboard {
  /// Whether [write] takes a text in its colors too. If not, none is made, which
  /// would cost time for each copy.
  bool get takesHtml;

  /// Writes [text], and beside it [html], which is the same in its colors for
  /// other programs. It is null for a text without colors. It is there already,
  /// as a cut changes the text of the editor right after this call.
  Future<void> write(String text, ClipboardMetadata metadata, {String? html});
  Future<ClipboardContent> read();
}

/// A clipboard that only has text, such as the one of Flutter. What belongs to the
/// last text that was copied is known in this application only.
class PlainTextClipboard({
  required final Future<String?> Function() _read,
  required final Future<void> Function(String text) _write,
}) implements IEditorClipboard {
  ({String text, ClipboardMetadata metadata})? _last;

  @override
  bool get takesHtml => false;

  @override
  Future<void> write(String text, ClipboardMetadata metadata, {String? html}) {
    // Most long texts have none, and then nothing holds them.
    _last = metadata.isPlain ? null : (text: text, metadata: metadata);
    return _write(text);
  }

  @override
  Future<ClipboardContent> read() async {
    final before = _last;
    final text = await _read() ?? '';
    // Something else can be copied until the answer is there. It can be the text
    // from before or after that.
    final last = switch (text) {
      _ when text == _last?.text => _last,
      _ when text == before?.text => before,
      _ => null,
    };
    if (identical(_last?.metadata, before?.metadata)) {
      _last = last;
    }
    return ClipboardContent(text: text, metadata: last?.metadata);
  }
}

/// What a command does with the clipboard.
enum ClipboardAction {
  copy,

  /// As [copy], and in its colors also if the text is long or the option
  /// `copyWithSyntaxHighlighting` is off.
  copyWithSyntaxHighlighting,
  cut,
  paste,
}

/// Does [action] for the text of [viewModel], which [delegate] changes. Ends when
/// the [clipboard] has answered, and has its error.
///
/// Nothing is pasted if that text is gone when the clipboard answers.
Future<void> useClipboard(
  ClipboardAction action,
  IEditorClipboard clipboard,
  ViewModel viewModel,
  ICommandDelegate delegate,
) async {
  // What shows an editor can stay a moment longer than the editor.
  if (viewModel.isDisposed) {
    return;
  }
  switch (action) {
    case .copy || .copyWithSyntaxHighlighting || .cut:
      final copied = textToCopy(
        viewModel,
        takesHtml: clipboard.takesHtml,
        alwaysInColors:
            clipboard.takesHtml && action == .copyWithSyntaxHighlighting,
      );
      // Nothing to copy leaves what is in the clipboard.
      final written = copied == null
          ? null
          : clipboard.write(copied.text, copied.metadata, html: copied.html);
      // Not after the clipboard has it, so that the next key finds it done.
      // Without a text it still ends the step for undo.
      if (action == .cut) {
        delegate.cut();
      }
      await written;
    case .paste:
      final content = await clipboard.read();
      if (!viewModel.isDisposed) {
        pasteContent(content, viewModel, delegate);
      }
  }
}

/// From this length on a text is copied without its colors, unless they are asked
/// for.
const _kMaxLengthInColors = 65536;

/// The text that [viewModel] copies, or null if there is nothing to copy.
///
/// With [takesHtml] it is there in its colors too, if it has some and is short
/// enough, or with [alwaysInColors] at any length.
({String text, ClipboardMetadata metadata, String? html})? textToCopy(
  ViewModel viewModel, {
  bool takesHtml = false,
  bool alwaysInColors = false,
}) {
  final selections = viewModel.selections;
  final texts = [
    for (final (range: _, :text) in viewModel.getPlainTextToCopy(
      selections,
      emptySelectionClipboard: viewModel.getEditorOption(
        .emptySelectionClipboard,
      ),
      forceCrlf: operatingSystem == .windows,
    ))
      text,
  ];
  if (texts.isEmpty) {
    return null;
  }
  final text = texts.length == 1
      ? texts.single
      : texts.join(viewModel.model.eol);
  final richText =
      alwaysInColors ||
          viewModel.getEditorOption(.copyWithSyntaxHighlighting) &&
              text.length < _kMaxLengthInColors
      ? viewModel.getRichTextToCopy(
          selections,
          emptySelectionClipboard: viewModel.getEditorOption(
            .emptySelectionClipboard,
          ),
        )
      : null;
  return (
    text: text,
    html: takesHtml ? richText?.toHtml() : null,
    metadata: ClipboardMetadata(
      isFromEmptySelection: selections.length == 1 && selections.single.isEmpty,
      isBlock: viewModel.cursorColumnSelectData.isReal,
      multicursorText: texts.length == 1 ? null : texts,
      mode: richText?.mode,
    ),
  );
}

/// Pastes [content] into the editor of [viewModel] with [delegate].
void pasteContent(
  ClipboardContent content,
  ViewModel viewModel,
  ICommandDelegate delegate,
) {
  final ClipboardContent(textToPaste: text, :metadata) = content;
  if (text.isNotEmpty) {
    delegate.paste(
      text,
      pasteOnNewLine:
          (metadata?.isFromEmptySelection ?? false) &&
          viewModel.getEditorOption(.emptySelectionClipboard),
      multicursorText: metadata?.multicursorText,
      mode: metadata?.mode,
      isBlock: metadata?.isBlock ?? false,
    );
  }
}
