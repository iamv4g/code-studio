import 'package:donaco/donaco.dart';

/// A clipboard of the test, never the one of the system.
class TestClipboard({@override final bool takesHtml = false})
    implements IEditorClipboard {
  ClipboardContent content = const ClipboardContent();
  int writeCount = 0;

  /// What was written last in its colors.
  String? html;

  /// What the reader waits for, as for another program.
  Future<void> ready = Future.value();

  /// What the writer waits for.
  Future<void> written = Future.value();

  @override
  Future<void> write(
    String text,
    ClipboardMetadata metadata, {
    String? html,
  }) async {
    writeCount++;
    this.html = html;
    content = ClipboardContent(text: text, metadata: metadata);
    await written;
  }

  @override
  Future<ClipboardContent> read() async {
    await ready;
    return content;
  }
}
