import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../../platform/colors.dart';
import '../../../../platform/system_screen_reader.dart';
import '../../../contrib/find/browser/find_box_view.dart';
import '../../controller/edit_context/editor_input.dart';
import '../../editor_viewport.dart';
import '../../view.dart';
import '../../view_parts/content_widgets/content_widget_layer.dart';
import '../../view_parts/decorations/decoration_style.dart';
import '../../view_parts/glyph_margin/glyph_margin_widget_layer.dart';
import '../../view_parts/overlay_widgets/overlay_widget_layer.dart';
import '../../view_parts/view_lines/line_text.dart';
import '../../view_parts/view_zones/zone_widgets.dart';
import 'contributed_styles.dart';

/// Shows an [editor], and gives it the keyboard and the mouse.
///
/// It takes all the room that it gets. The application keeps the editor and
/// disposes of it, after this widget is gone.
///
/// An editor has one size and one scroll position, so only one widget can show it.
/// If there are several, it is the newest. The others have only the background,
/// until it goes.
class const CodeEditorView({
  required final CodeEditor editor,

  /// The look of the classes of decorations, in the text and in the numbers of the
  /// lines. It is asked when a line is drawn anew and by a change of the theme, but
  /// not because it is another function. Those of the editor's own parts have a look
  /// without it, see [contributedTextStyle].
  final PartStyle? Function(String className)? styleOfDecoration,

  /// The look of the boxes of decorations, by their class, asked at the same times.
  /// Those of the editor's own parts have a look without it, see
  /// [contributedBoxStyle].
  final DecorationStyle? Function(String className)? boxStyleOfDecoration,

  /// What is shown in a zone of [CodeEditor.zones], or null for nothing.
  final ZoneWidgetBuilder? zoneBuilder,

  /// What is shown beside a zone, in the margin.
  final ZoneWidgetBuilder? zoneMarginBuilder,

  /// What is shown of a widget of [CodeEditor.contentWidgets].
  final ContentWidgetBuilder? contentWidgetBuilder,

  /// What is shown of a widget of [CodeEditor.overlayWidgets], but for the find box.
  final OverlayWidgetBuilder? overlayWidgetBuilder,

  /// What is shown of the find box, or null for nothing. Without this one it is a
  /// [FindBoxView].
  final Widget? Function(BuildContext context, FindBox box)? findBoxBuilder,

  /// What is shown for a moment when the user changes how the editor searches while the
  /// find box is closed, or null for nothing. Without this one it is a
  /// [FindOptionsHintView].
  final Widget? Function(BuildContext context, FindOptionsHint hint)?
  findOptionsHintBuilder,

  /// What is shown of a widget of [CodeEditor.glyphMarginWidgets].
  final GlyphMarginWidgetBuilder? glyphMarginWidgetBuilder,

  /// Gets each key of the text before the editor, which only sees those that it
  /// ignores.
  final FocusOnKeyEventCallback? onKeyEvent,

  /// Hears of the keys of a command that waits for one more, such as Ctrl+K of Ctrl+K
  /// Ctrl+X, and of null when it waits no more, but of nothing once this widget is
  /// gone: who shows them longer takes them away with it. VS Code shows them in the
  /// bar at the bottom.
  final ValueChanged<KeyPress?>? onPendingKeys,

  /// Its own [FocusNode.onKeyEvent] is not called; [onKeyEvent] is for that.
  final FocusNode? focusNode,
  final bool autofocus = false,

  /// Whether somebody listens with a screen reader, if the application knows it
  /// better than the system, which is asked otherwise. The option
  /// `accessibilitySupport` counts more than both.
  final ValueListenable<bool>? hasScreenReader,
  super.key,
}) extends StatefulWidget {
  @override
  State<CodeEditorView> createState() => _CodeEditorViewState();
}

class _CodeEditorViewState extends State<CodeEditorView> {
  /// The widgets of each editor. The last one shows it.
  static final _all = Expando<List<_CodeEditorViewState>>();

  final _listeners = DisposableStore();

  /// Null while no text is open or a newer widget shows the editor. Then only the
  /// background is shown.
  EditorView? _view;

  /// Those that the widgets below may still have, until the next build is done.
  List<EditorView> _leftViews = [];

  CodeEditor get _editor => widget.editor;

  ValueListenable<bool> get _hasScreenReader =>
      widget.hasScreenReader ?? SystemScreenReader.instance;

  @override
  void initState() {
    super.initState();
    _hasScreenReader.addListener(_updateLater);
    _attach();
  }

  @override
  void didUpdateWidget(CodeEditorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hasScreenReader != widget.hasScreenReader) {
      (oldWidget.hasScreenReader ?? SystemScreenReader.instance).removeListener(
        _updateLater,
      );
      _hasScreenReader.addListener(_updateLater);
      _updateLater();
    }
    if (oldWidget.editor != _editor) {
      _listeners.clear();
      _leaveView();
      _leaveEditor(oldWidget.editor);
      _attach();
    }
  }

  @override
  void dispose() {
    _hasScreenReader.removeListener(_updateLater);
    _listeners.dispose();
    _view?.dispose();
    for (final view in _leftViews) {
      view.dispose();
    }
    _leaveEditor(_editor);
    super.dispose();
  }

  /// Whether no newer widget has the editor.
  bool get _showsEditor => _all[_editor]?.lastOrNull == this;

  void _leaveEditor(CodeEditor editor) {
    final all = _all[editor]!..remove(this);
    all.lastOrNull?._updateLater();
  }

  /// Makes the view that is missing, tells the editor of a screen reader, and builds
  /// the widget again.
  ///
  /// Not at once: if Flutter is building, in a frame or for `runApp`, it lets no
  /// widget ask for that. What builds has ended before the microtask, and the next
  /// frame has the view.
  void _updateLater() {
    scheduleMicrotask(() {
      if (mounted) {
        _tellOfScreenReader();
        setState(() => _view ??= _createView());
      }
    });
    // Now, so that one `pump` of a test is enough too.
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Not that there is none: not every one can be found.
  AccessibilitySupport get _supportOfReader =>
      _hasScreenReader.value ? .enabled : .unknown;

  void _tellOfScreenReader() {
    if (_showsEditor && !_editor.isDisposed) {
      final configuration = _editor.configuration;
      configuration.environment = configuration.environment.copyWith(
        accessibilitySupport: _supportOfReader,
      );
    }
  }

  void _attach() {
    final all = _all[_editor] ??= [];
    if (all.lastOrNull case final previous?) {
      previous
        .._leaveView()
        .._updateLater();
    }
    all.add(this);
    _view = _createView();
    _listeners
      ..add(
        _editor.onDidChangeText.listen((_) {
          _leaveView();
          _updateLater();
        }),
      )
      ..add(
        _editor.services.themes.onDidColorThemeChange.listen((_) {
          if (_view == null) {
            _updateLater(); // A view hears of it itself.
          }
        }),
      )
      ..add(
        _editor.onDidChangeTextFocus.listen((hasFocus) {
          if (_hasScreenReader case final SystemScreenReader system
              when hasFocus) {
            system.refresh();
          }
        }),
      );
    // Another widget may have told it something else.
    if (_editor.configuration.environment.accessibilitySupport !=
        _supportOfReader) {
      _updateLater();
    }
  }

  Widget? _buildOverlay(BuildContext context, OverlayWidget overlay) =>
      switch (overlay.content) {
        final FindBox box => switch (widget.findBoxBuilder) {
          final builder? => builder(context, box),
          null => FindBoxView(box),
        },
        final FindOptionsHint hint => switch (widget.findOptionsHintBuilder) {
          final builder? => builder(context, hint),
          null => FindOptionsHintView(hint),
        },
        _ => widget.overlayWidgetBuilder?.call(context, overlay),
      };

  EditorView? _createView() => !_editor.hasOpenText || !_showsEditor
      ? null
      : EditorView(
          _editor.configuration,
          _editor.services.themes.colorTheme,
          _editor.viewModel,
          zones: _editor.zones,
          contentWidgets: _editor.contentWidgets,
          overlayWidgets: _editor.overlayWidgets,
          glyphMarginWidgets: _editor.glyphMarginWidgets,
          editor: _editor,
          mouseEvents: _editor.mouseEvents,
          // The widget can get others.
          styleOfDecoration: (className) =>
              widget.styleOfDecoration?.call(className) ??
              contributedTextStyle(
                className,
                _editor.services.themes.colorTheme,
              ),
          boxStyleOfDecoration: (className) =>
              widget.boxStyleOfDecoration?.call(className) ??
              contributedBoxStyle(
                className,
                _editor.services.themes.colorTheme,
              ),
        );

  /// The widgets have the view until they are built again.
  void _leaveView() {
    if (_view case final view?) {
      _view = null;
      _leftViews.add(view..leave());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_leftViews case final left when left.isNotEmpty) {
      // One that is left after this build stays until the next one.
      _leftViews = [];
      SchedulerBinding.instance.addPostFrameCallback((_) {
        for (final view in left) {
          view.dispose();
        }
      });
    }
    final view = _view;
    return EditorInput(
      editor: _editor,
      viewModel: _editor.viewModel,
      commands: _editor,
      view: view,
      keyBindings: _editor.services.keyBindings,
      onKeyEvent: widget.onKeyEvent,
      onDidAskForFocus: _editor.onDidAskForFocus,
      onPendingKeys: widget.onPendingKeys,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      child: _Gate(
        isOpen: () => view == _view,
        child: view == null
            ? ColoredBox(
                color: _editor.services.themes.colorTheme
                    .getColor(kEditorBackground)!
                    .toUi(),
                child: const SizedBox.expand(),
              )
            : EditorViewport(
                view: view,
                configuration: _editor.configuration,
                zoneBuilder: widget.zoneBuilder,
                zoneMarginBuilder: widget.zoneMarginBuilder,
                contentWidgetBuilder: widget.contentWidgetBuilder,
                overlayWidgetBuilder: _buildOverlay,
                glyphMarginWidgetBuilder: widget.glyphMarginWidgetBuilder,
              ),
      ),
    );
  }
}

/// Lets the mouse through to [child] while it [isOpen]. In between, when the
/// editor has another text and Flutter has not built it yet, it goes to nobody.
class const _Gate({required final bool Function() isOpen, required super.child})
    extends SingleChildRenderObjectWidget {
  @override
  _RenderGate createRenderObject(BuildContext context) => _RenderGate(isOpen);

  @override
  void updateRenderObject(BuildContext context, _RenderGate renderObject) =>
      renderObject.isOpen = isOpen;
}

class _RenderGate(var bool Function() isOpen) extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => isOpen()
      ? super.hitTest(result, position: position)
      : size.contains(position);
}
