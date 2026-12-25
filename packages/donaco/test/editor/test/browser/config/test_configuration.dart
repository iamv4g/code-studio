// Upstream: src/vs/editor/test/browser/config/testConfiguration.ts
import 'dart:math' as math;

import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:donaco/src/editor/common/config/editor_configuration.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';

import '../../common/test_font_info.dart';

/// The options of an editor of 100 by 100 pixels in a font whose characters
/// are 10 pixels wide.
class TestConfiguration(
  EditorOptions options, {
  final double _width = 100,
  final double _height = 100,
}) extends Disposable implements IEditorConfiguration {
  EditorOptions _rawOptions = options;
  int _lineHeight = 19;
  int _modelLineCount = 1;
  int _viewLineCount = 1;

  @override
  ComputedEditorOptions get options => _options;
  late ComputedEditorOptions _options = _compute();

  final _onDidChangeFast = Emitter<ConfigurationChangedEvent>();
  @override
  Event<ConfigurationChangedEvent> get onDidChangeFast =>
      _onDidChangeFast.event;

  final _onDidChange = Emitter<ConfigurationChangedEvent>();
  @override
  Event<ConfigurationChangedEvent> get onDidChange => _onDidChange.event;

  this {
    registerDisposable(_onDidChangeFast);
    registerDisposable(_onDidChange);
  }

  ComputedEditorOptions _compute() => _rawOptions.validate().compute(
    EnvironmentalOptions(
      outerWidth: _width,
      outerHeight: _height,
      fontInfo: createTestFontInfo(lineHeight: _lineHeight),
      emptySelectionClipboard: true,
      viewLineCount: _viewLineCount,
      lineNumbersDigitCount: math.max(1, '$_modelLineCount'.length),
    ),
  );

  void _recompute() {
    final previous = _options;
    _options = _compute();
    if (_options.changesFrom(previous) case final event?) {
      _onDidChangeFast.fire(event);
      _onDidChange.fire(event);
    }
  }

  void updateOptions(EditorOptions update) {
    _rawOptions = _rawOptions.updatedWith(update);
    _recompute();
  }

  /// Forgets the options that were set before.
  void replaceOptions(EditorOptions options) {
    _rawOptions = options;
    _recompute();
  }

  set lineHeight(int value) {
    _lineHeight = value;
    _recompute();
  }

  @override
  set modelLineCount(int value) {
    _modelLineCount = value;
    _recompute();
  }

  @override
  set viewLineCount(int value) {
    _viewLineCount = value;
    _recompute();
  }
}
