import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../base/common/event.dart';
import '../../../base/common/lifecycle.dart';
import '../../../platform/accessibility/common/accessibility.dart';
import '../../common/config/editor_configuration.dart';
import '../../common/config/editor_layout_info.dart';
import '../../common/config/editor_options.dart';
import '../../common/config/editor_zoom.dart';
import '../../common/input_mode.dart';
import 'font_measurements.dart';
import 'tab_focus.dart';

/// The least width and height with which an editor computes, in logical pixels.
const _kMinimumSize = 5.0;

/// What an editor cannot know by itself: the room that it has, and the screen
/// and the system on which it runs.
@immutable
class const EditorEnvironment({
  /// The room of the editor, in logical pixels.
  required final double width,
  required final double height,

  /// How many pixels of the screen a logical pixel has.
  final double pixelRatio = 1,
  final AccessibilitySupport accessibilitySupport = .unknown,

  /// Whether the platform can tell that a text was copied without a selection.
  final bool emptySelectionClipboard = true,
}) {
  EditorEnvironment copyWith({
    double? width,
    double? height,
    double? pixelRatio,
    AccessibilitySupport? accessibilitySupport,
  }) => .new(
    width: width ?? this.width,
    height: height ?? this.height,
    pixelRatio: pixelRatio ?? this.pixelRatio,
    accessibilitySupport: accessibilitySupport ?? this.accessibilitySupport,
    emptySelectionClipboard: emptySelectionClipboard,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorEnvironment &&
      width == other.width &&
      height == other.height &&
      pixelRatio == other.pixelRatio &&
      accessibilitySupport == other.accessibilitySupport &&
      emptySelectionClipboard == other.emptySelectionClipboard;

  @override
  int get hashCode => Object.hash(
    width,
    height,
    pixelRatio,
    accessibilitySupport,
    emptySelectionClipboard,
  );
}

/// The options of an editor, computed anew when something changes on which they
/// depend.
class EditorConfiguration(
  EditorOptions options, {
  required final FontMeasurements _fontMeasurements,
  required EditorEnvironment environment,

  /// Whether the editor is a small one within something else, which the zoom of
  /// the editors leaves alone.
  final bool isSimpleWidget = false,
}) extends Disposable implements IEditorConfiguration {
  EditorOptions _rawOptions = options;
  late ValidatedEditorOptions _validatedOptions = _rawOptions.validate();
  EditorEnvironment _environment = environment;
  bool _isDominatedByLongLines = false;
  int _viewLineCount = 1;
  int _lineNumbersDigitCount = 1;
  double _reservedHeight = 0;
  int _glyphMarginDecorationLaneCount = 1;
  final ComputeOptionsMemory _computeOptionsMemory = ComputeOptionsMemory();

  late final Emitter<ConfigurationChangedEvent> _onDidChange =
      registerDisposable(Emitter());
  late final Emitter<ConfigurationChangedEvent> _onDidChangeFast =
      registerDisposable(Emitter());
  late ComputedEditorOptions _options;

  this {
    // At once, or the first change would have nothing to be compared with.
    _options = _compute();
    registerDisposable(editorZoom.onDidChange.listen((_) => _recompute()));
    registerDisposable(tabFocus.onDidChange.listen((_) => _recompute()));
    registerDisposable(globalInputMode.onDidChange.listen((_) => _recompute()));
    registerDisposable(
      _fontMeasurements.onDidChange.listen((_) => _recompute()),
    );
  }

  @override
  Event<ConfigurationChangedEvent> get onDidChange => _onDidChange.event;
  @override
  Event<ConfigurationChangedEvent> get onDidChangeFast =>
      _onDidChangeFast.event;
  @override
  ComputedEditorOptions get options => _options;

  /// The options as they were passed in, with all calls of [updateOptions].
  EditorOptions get rawOptions => _rawOptions;
  set rawOptions(EditorOptions value) {
    _rawOptions = value;
    _validatedOptions = value.validate();
    _recompute();
  }

  void updateOptions(EditorOptions update) =>
      rawOptions = _rawOptions.updatedWith(update);

  EditorEnvironment get environment => _environment;
  set environment(EditorEnvironment value) {
    if (value != _environment) {
      _environment = value;
      _recompute();
    }
  }

  /// Whether most of the text is in very long lines.
  set isDominatedByLongLines(bool value) {
    if (value != _isDominatedByLongLines) {
      _isDominatedByLongLines = value;
      _recompute();
    }
  }

  @override
  set modelLineCount(int value) {
    final digitCount = '$value'.length;
    if (digitCount != _lineNumbersDigitCount) {
      _lineNumbersDigitCount = digitCount;
      _recompute();
    }
  }

  @override
  set viewLineCount(int value) {
    if (value != _viewLineCount) {
      _viewLineCount = value;
      // Nothing else asks for it, and it changes with each new line.
      if (_options.get(.minimap).followsLineCount) {
        _recompute();
      }
    }
  }

  /// The part of the height that the text does not get.
  set reservedHeight(double value) {
    if (value != _reservedHeight) {
      _reservedHeight = value;
      _recompute();
    }
  }

  @override
  set glyphMarginDecorationLaneCount(int value) {
    if (value != _glyphMarginDecorationLaneCount) {
      _glyphMarginDecorationLaneCount = value;
      _recompute();
    }
  }

  ComputedEditorOptions _compute() => _validatedOptions.compute(
    EnvironmentalOptions(
      outerWidth: math.max(_kMinimumSize, _environment.width),
      outerHeight:
          math.max(_kMinimumSize, _environment.height) - _reservedHeight,
      fontInfo: _fontMeasurements.readFontInfo(
        .fromOptions(
          _validatedOptions,
          pixelRatio: _environment.pixelRatio,
          ignoreEditorZoom: isSimpleWidget,
        ),
      ),
      emptySelectionClipboard: _environment.emptySelectionClipboard,
      pixelRatio: _environment.pixelRatio,
      accessibilitySupport: _environment.accessibilitySupport,
      isDominatedByLongLines: _isDominatedByLongLines,
      viewLineCount: _viewLineCount,
      lineNumbersDigitCount: _lineNumbersDigitCount,
      glyphMarginDecorationLaneCount: _glyphMarginDecorationLaneCount,
      tabFocusMode: tabFocus.isEnabled,
      inputMode: globalInputMode.mode,
      memory: _computeOptionsMemory,
    ),
  );

  void _recompute() {
    final options = _compute();
    if (options.changesFrom(_options) case final event?) {
      _options = options;
      _onDidChangeFast.fire(event);
      _onDidChange.fire(event);
    }
  }
}
