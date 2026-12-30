import 'package:donaco/donaco.dart'
    show ContentWidget, EditorOptions, GlyphMarginWidget, OverlayWidget;
import 'package:donaco/view.dart' hide Scrollable;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/controller/edit_context/editor_input.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';
import 'package:fonaco/src/editor/browser/view_parts/content_widgets/content_widget_layer.dart';
import 'package:fonaco/src/editor/browser/view_parts/glyph_margin/glyph_margin_widget_layer.dart';
import 'package:fonaco/src/editor/browser/view_parts/overlay_widgets/overlay_widget_layer.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_zones/zone_widgets.dart';

import 'test_editor.dart';
import 'test_input.dart';

/// An editor in the corner of the window, at first 400 by 240 pixels, with lines of 24 pixels and
/// characters of 12. Its widgets are shown by the builders.
class ShownEditor(
  final WidgetTester _tester, {
  String? text,
  var ContentWidgetBuilder? contentWidgetBuilder,
  var OverlayWidgetBuilder? overlayWidgetBuilder,
  var GlyphMarginWidgetBuilder? glyphMarginWidgetBuilder,
  var ZoneWidgetBuilder? zoneBuilder,
  var ZoneWidgetBuilder? zoneMarginBuilder,
  EditorOptions? options,

  /// Whether there is an [Overlay], as in each application.
  final bool hasWindow = false,
}) {
  Size size = const Size(400, 240);

  final TestEditor editor = TestEditor(
    text ?? List.filled(1000, 'x' * 100).join('\n'),
    options: options,
  );
  final FocusNode textFocus = FocusNode(debugLabel: 'text');

  this {
    addTearDown(() async {
      await _tester.pumpWidget(const SizedBox());
      editor.dispose();
      textFocus.dispose();
    });
  }

  ViewLayout get layout => editor.layout;

  /// Where the text begins.
  double get contentLeft => editor.view.contentArea.left;

  /// With another [key] what showed it goes, and something new shows it.
  Future<void> show({
    double scale = 1,
    Offset at = .zero,
    Key? key,
    Widget Function(Widget child) around = _asItIs,

    /// Lies around all but the window.
    Widget Function(Widget child) page = _asItIs,
  }) => _tester.pumpWidget(
    Directionality(
      textDirection: .ltr,
      child: MediaQuery.fromView(
        view: _tester.view,
        child: _withWindow(
          Align(
            alignment: .topLeft,
            child: page(
              Transform(
                transform: Matrix4.identity()
                  ..translateByDouble(at.dx, at.dy, 0, 1)
                  ..scaleByDouble(scale, scale, 1, 1),
                child: EditorInput(
                  editor: TestCommandEditor(editor),
                  viewModel: editor.viewModel,
                  commands: TestCommands(editor),
                  view: editor.view,
                  keyBindings: kTestKeyBindings,
                  focusNode: textFocus,
                  child: SizedBox.fromSize(
                    size: size,
                    child: around(
                      EditorViewport(
                        key: key,
                        view: editor.view,
                        configuration: editor.configuration,
                        zoneBuilder: zoneBuilder,
                        zoneMarginBuilder: zoneMarginBuilder,
                        contentWidgetBuilder: contentWidgetBuilder,
                        overlayWidgetBuilder: overlayWidgetBuilder,
                        glyphMarginWidgetBuilder: glyphMarginWidgetBuilder,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _withWindow(Widget child) => hasWindow
      ? Overlay.wrap(child: FocusScope(child: child))
      : FocusScope(child: child);

  static Widget _asItIs(Widget child) => child;

  ContentWidget add(ContentWidget widget) {
    editor.view.contentWidgets.add(widget);
    return widget;
  }

  OverlayWidget addOverlay(OverlayWidget widget) {
    editor.view.overlayWidgets.add(widget);
    return widget;
  }

  GlyphMarginWidget addToMargin(GlyphMarginWidget widget) {
    editor.view.glyphMarginWidgets.add(widget);
    return widget;
  }

  void scrollTo({double? top, double? left}) =>
      layout.setScrollPosition(.immediate, scrollTop: top, scrollLeft: left);
}
