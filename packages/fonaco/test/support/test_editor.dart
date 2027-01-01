import 'dart:typed_data';
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:fonaco/src/editor/browser/config/system_font_measurements.dart';
import 'package:fonaco/src/editor/browser/view.dart';
import 'package:fonaco/src/editor/browser/view/rendering_context.dart';
import 'package:fonaco/src/editor/browser/view/view_part.dart';
import 'package:fonaco/src/editor/browser/view_parts/decorations/decoration_style.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_atlas.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/view_lines.dart';

import '../../../donaco/test/editor/test/browser/test_clipboard.dart';
import '../../../donaco/test/editor/test/common/test_text_model.dart';
import '../../../donaco/test/platform/theme/test/common/test_theme_service.dart';
import 'test_font.dart';

/// An editor without a window, whose frames come when a test asks for them.
///
/// Its lines are 24 pixels high, and its characters 12 wide. It has the whole
/// [view], or with [hasOnlyLines] only its [lines].
class TestEditor(
  String text, {
  EditorOptions? options,
  double width = 400,
  double height = 240,
  double pixelRatio = 2,
  EditorColorScheme type = .dark,
  PartStyle? Function(String className)? styleOfDecoration,
  DecorationStyle? Function(String className)? boxStyleOfDecoration,
  final bool hasOnlyLines = false,
  bool hasEditor = true,
  CharWidthReader? readWidths,
  bool isShown = true,
  DefaultEndOfLine? defaultEol,
  TextModel? sharedModel,
  List<EditorContribution<IDisposable>> contributions =
      EditorServices.defaultContributions,
}) implements ICommandEditor {
  /// Its own, or that of another editor, which then ends it.
  final TextModel model =
      sharedModel ?? createTextModel(text, defaultEol: defaultEol);
  final bool _hasOwnModel = sharedModel == null;
  final FontMeasurements _fonts = readWidths == null
      ? SystemFontMeasurements()
      : FontMeasurements(readWidths);
  final _themes = TestThemeService(DefaultColorTheme(colorRegistry, type));
  final List<void Function()> _frames = [];
  late final EditorServices _services;

  /// What an application gets.
  late final CodeEditor editor;
  EditorConfiguration get configuration => editor.configuration;
  @override
  ViewModel get viewModel => editor.viewModel;
  late final ViewContext context;
  late final ViewLines lines;
  late final EditorView view;

  /// The time in milliseconds, as the view reads it.
  int now = 0;

  this {
    IDisposable scheduleAtNextFrame(void Function() callback) {
      _frames.add(callback);
      return toDisposable(() => _frames.remove(callback));
    }

    _services = EditorServices(
      fontMeasurements: _fonts,
      themes: _themes,
      scheduleAtNextAnimationFrame: scheduleAtNextFrame,
      clipboard: TestClipboard(),
      contributions: contributions,
    );
    editor = CodeEditor(
      _services,
      options: EditorOptions(
        fontFamily: kTestFontFamily,
        fontSize: 20,
        lineHeight: 24,
      ).updatedWith(options ?? EditorOptions()),
    );
    configuration.environment = EditorEnvironment(
      width: width,
      height: height,
      pixelRatio: pixelRatio,
    );
    editor.setText(model);
    context = ViewContext(configuration, _themes.colorTheme, viewModel);
    if (hasOnlyLines) {
      lines = ViewLines(context, styleOfDecoration: styleOfDecoration);
    } else {
      view = EditorView(
        configuration,
        _themes.colorTheme,
        viewModel,
        zones: editor.zones,
        contentWidgets: editor.contentWidgets,
        overlayWidgets: editor.overlayWidgets,
        glyphMarginWidgets: editor.glyphMarginWidgets,
        editor: hasEditor ? editor : null,
        styleOfDecoration: styleOfDecoration,
        boxStyleOfDecoration: boxStyleOfDecoration,
        scheduleAtNextAnimationFrame: scheduleAtNextFrame,
        now: () => now,
      );
      if (isShown) {
        // The tests give it their frames.
        view.isShown = true;
      }
    }
  }

  @override
  void pushUndoStop() => editor.pushUndoStop();

  @override
  void executeCommands(String source, List<ICommand?> commands) =>
      editor.executeCommands(source, commands);

  @override
  void announce(String message) {}

  @override
  void executeEdits(
    String source,
    List<SingleEditOperation> edits, [
    List<Selection>? selections,
  ]) => editor.executeEdits(source, edits, selections);

  @override
  LanguageFeatures get languageFeatures => editor.languageFeatures;

  @override
  Object? getSetting(String name) => editor.getSetting(name);

  @override
  Future<void> useClipboard(ClipboardAction action) =>
      editor.useClipboard(action);

  @override
  IQuickInputService? get quickInput => editor.quickInput;

  @override
  T? getContribution<T extends IDisposable>(
    EditorContribution<T> contribution,
  ) => editor.getContribution(contribution);

  ViewLayout get layout => viewModel.viewLayout;

  /// The size of the part in which the text is seen.
  Size get size {
    final (top: _, left: _, :width, :height) = layout.currentViewport;
    return Size(width.toDouble(), height.toDouble());
  }

  /// The size of the editor, with which its layers are painted.
  Size get outerSize {
    final EditorEnvironment(:width, :height) = configuration.environment;
    return Size(width, height);
  }

  /// Whether something wants to be called before the next frame.
  bool get isWaitingForFrame => _frames.isNotEmpty;

  /// Calls what waits for a frame, [milliseconds] later.
  void nextFrame([int milliseconds = 16]) {
    now += milliseconds;
    for (final callback in _frames.toList()) {
      if (_frames.remove(callback)) {
        callback();
      }
    }
  }

  void changeTheme(
    EditorColorScheme type, {
    Map<String, String> colors = const {},
  }) => setTheme(DefaultColorTheme(colorRegistry, type, colors));

  IColorTheme get theme => _themes.colorTheme;

  void setTheme(IColorTheme theme) => _themes.setTheme(theme);

  /// The selections in the lines of the view.
  List<Selection> get viewSelections => [
    for (final state in viewModel.cursorStates) state.viewState.selection,
  ];

  ViewportData get viewport => ViewportData(
    selections: viewSelections,
    lines: layout.getLinesViewportData(),
    whitespaces: layout.getWhitespaceViewportData(),
    viewModel: viewModel,
  );

  /// Prepares the lines in view, as a frame does.
  void prepare() => lines.prepare(viewport);

  /// Prepares [parts] beside the [lines], after these.
  void prepareParts(List<ViewPart> parts) {
    for (final part in parts) {
      part
        ..prepareRender(RenderingContext(layout, viewport, lines))
        ..onDidRender();
    }
  }

  /// What the lines or the view look like after a frame, one pixel for each
  /// logical one.
  Future<TestPicture> draw() {
    if (hasOnlyLines) {
      prepare();
      return _picture(
        this.size,
        (canvas) => lines.paint(canvas, this.size, TextPicture()),
      );
    }
    view.render();
    final size = outerSize;
    return _picture(size, (canvas) {
      for (final layer in view.layers) {
        layer.paint(canvas, size);
      }
    });
  }

  /// What only [layer] of the view paints, with [scale] pixels for a logical one.
  Future<TestPicture> drawLayer(EditorLayer layer, {double scale = 1}) {
    final size = outerSize;
    return _picture(size * scale, (canvas) {
      canvas.scale(scale);
      layer.paint(canvas, size);
    });
  }

  /// What only [part] of a view paints, with [scale] pixels for a logical one.
  Future<TestPicture> drawPart(ViewPart part, {double scale = 1}) {
    final size = outerSize;
    return _picture(size * scale, (canvas) {
      canvas.scale(scale);
      part.paint(canvas, size);
    });
  }

  static Future<TestPicture> _picture(
    Size size,
    void Function(Canvas canvas) paint,
  ) async {
    final recorder = PictureRecorder();
    paint(Canvas(recorder));
    return TestPicture.of(recorder, size);
  }

  /// Without [hasView] the test has ended the view itself.
  void dispose({bool hasView = true}) {
    if (hasOnlyLines) {
      lines.dispose();
    } else if (hasView) {
      view.dispose();
    }
    editor.dispose();
    if (_hasOwnModel) {
      model.dispose();
    }
    _services.dispose();
    _themes.dispose();
    _fonts.dispose();
  }
}

class TestPicture(final int width, final int height, final ByteData _bytes) {
  /// What was painted for [recorder].
  static Future<TestPicture> of(PictureRecorder recorder, Size size) async {
    final picture = recorder.endRecording();
    final image = await picture.toImage(size.width.ceil(), size.height.ceil());
    picture.dispose();
    final bytes = await image.toByteData();
    final result = TestPicture(image.width, image.height, bytes!);
    image.dispose();
    return result;
  }

  Color colorAt(int x, int y) {
    final value = _bytes.getUint32((y * width + x) * 4);
    return Color((value & 0xFF) << 24 | value >> 8);
  }

  late final Uint32List _pixels = _bytes.buffer.asUint32List(
    _bytes.offsetInBytes,
    width * height,
  );

  bool isSameAs(TestPicture other) => listEquals(_pixels, other._pixels);

  bool isRowEmpty(int y) {
    for (var i = y * width; i < (y + 1) * width; i++) {
      if (_pixels[i] != 0) {
        return false;
      }
    }
    return true;
  }

  /// The smallest box with everything in [area] that is drawn, or null.
  Rect? inkIn(Rect area) {
    Rect? result;
    for (var y = area.top.toInt(); y < area.bottom && y < height; y++) {
      for (var x = area.left.toInt(); x < area.right && x < width; x++) {
        if (_bytes.getUint8((y * width + x) * 4 + 3) > 0) {
          final pixel = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
          result = result?.expandToInclude(pixel) ?? pixel;
        }
      }
    }
    return result;
  }
}
