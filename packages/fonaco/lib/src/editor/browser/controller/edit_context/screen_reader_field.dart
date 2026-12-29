import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// What a screen reader finds of an editor: a text field as large as the editor,
/// which paints nothing and takes no mouse.
///
/// Flutter asks for what is in it only while the semantics are on, and for the text
/// once in a frame.
class const ScreenReaderField({
  required final ScreenReaderContent content,
  @visibleForTesting final bool isWeb = kIsWeb,
  super.key,
}) extends LeafRenderObjectWidget {
  @override
  RenderScreenReaderField createRenderObject(BuildContext context) =>
      RenderScreenReaderField(
        content,
        () => _requestFocus(context),
        isWeb: isWeb,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderScreenReaderField renderObject,
  ) => renderObject.content = content;

  static void _requestFocus(BuildContext context) =>
      Focus.maybeOf(context, createDependency: false)?.requestFocus();
}

class RenderScreenReaderField(
  var ScreenReaderContent _content,
  final VoidCallback _requestFocus, {
  required final bool _isWeb,
}) extends RenderBox {
  set content(ScreenReaderContent value) {
    if (value != _content) {
      if (attached) {
        _leaveContent();
        value.onChanged = markNeedsSemanticsUpdate;
      }
      _content = value;
      markNeedsSemanticsUpdate();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _content.onChanged = markNeedsSemanticsUpdate;
  }

  @override
  void detach() {
    _leaveContent();
    super.detach();
  }

  /// When a view goes from one place to another, the new one can take it before the
  /// old one is gone.
  void _leaveContent() {
    if (_content.onChanged == markNeedsSemanticsUpdate) {
      _content.onChanged = null;
    }
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  /// All but the text: Flutter asks for this at once with each change.
  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final content = _content;
    config
      ..isSemanticBoundary = true
      // Before the widgets in the editor, wherever they are.
      ..sortKey = const OrdinalSortKey(0)
      ..textDirection = .ltr
      ..isTextField = true
      ..isMultiline = true
      ..isEnabled = true
      ..isReadOnly = content.isReadOnly
      ..isRequired = content.isRequired
      ..isFocused = content.hasFocus
      ..label = content.label
      ..onTap = _requestFocus
      ..onFocus = _requestFocus;
    // On a phone who only looks around with a finger wants no keyboard.
    if (defaultTargetPlatform case .macOS || .windows || .linux) {
      config.onDidGainAccessibilityFocus = _requestFocus;
    }
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    final content = _content;
    if (_isWeb) {
      // The element of the page has the text from the text input, and the engine
      // reads none here. With each change of the node it takes the focus to that
      // element, which ends a composition if the text goes into another one: that
      // is so when the semantics went on after the first text input of the page. But
      // a new connection has the element only after such a change. This number is
      // one that the engine does not use.
      config = config.copy()..currentValueLength = content.inputId;
    } else if (content.read() case final page?) {
      config = config.copy()
        ..value = page.text
        ..textSelection = TextSelection(
          baseOffset: page.anchorOffset,
          extentOffset: page.cursorOffset,
        );
      if (content.hasFocus) {
        config.onSetSelection = (selection) =>
            content.select(page, selection.baseOffset, selection.extentOffset);
      }
    }
    super.assembleSemanticsNode(node, config, children);
  }
}
