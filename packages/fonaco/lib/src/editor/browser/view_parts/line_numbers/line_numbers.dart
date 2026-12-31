import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart'
    show mapEquals, protected, visibleForTesting;

import '../../../../platform/colors.dart';
import '../../view/rendering_context.dart';
import '../../view/view_overlay.dart';
import '../view_lines/line_text.dart';

/// What stands in front of a line.
typedef _Number = ({
  LineLabel label,

  /// Behind it, from a decoration.
  Color? background,

  /// Whether it stands at the left, not at the right.
  bool isAtStart,
});

/// The texts and the classes that a label has.
typedef _LabelKey = (String text, String classNames);

const _kActive = 'active-line-number';
const _kDimmed = 'dimmed-line-number';

/// Paints the numbers of the lines.
class LineNumbersOverlay(
  super.context, {

  /// The look of the classes of decorations.
  final PartStyle? Function(String className)? _styleOfDecoration,
}) extends MarginOverlay {
  Map<int, _Number> _numbers = const {};

  /// The line of the text with the first cursor, for which the numbers are.
  int? _cursorLine;
  LineTypesetter? _typesetter;

  /// Those in view. A scroll by a line makes only that of the new one.
  ///
  /// If the line of the cursor was in view without the cursor, here is also what it
  /// had then, for when the cursor goes on.
  Map<_LabelKey, LineLabel> _labels = {};

  /// What is kept for the lines in view, for each label its text.
  @visibleForTesting
  Map<LineLabel, String> get texts => {
    for (final MapEntry(key: (text, _), :value) in _labels.entries) value: text,
  };

  @visibleForTesting
  LineTypesetter? get typesetter => _typesetter;

  @override
  void dispose() {
    _clearLabels();
    super.dispose();
  }

  void _clearLabels() {
    for (final label in _labels.values) {
      label.dispose();
    }
    _labels = {};
    _numbers = const {};
  }

  /// Another font may have come under the same name.
  void onFontsChanged() {
    _typesetter = null;
    forceShouldRender();
  }

  @override
  @protected
  bool concerns(ViewEvent event) {
    if (event is ViewFocusChangedEvent) {
      return false;
    }
    if (event is ViewThemeChangedEvent ||
        event is ViewConfigurationChangedEvent && event.hasChanged(.fontInfo)) {
      _typesetter = null;
    }
    return super.concerns(event) ||
        switch (event) {
          ViewCursorStateChangedEvent(:final modelSelections) =>
            modelSelections.first.positionLineNumber != _cursorLine,
          ViewLinesChangedEvent() => true,
          ViewDecorationsChangedEvent(:final affectsLineNumber) =>
            affectsLineNumber,
          _ => false,
        };
  }

  @override
  bool prepareLines(RenderingContext context) {
    final before = _numbers;
    // Should this fail, nothing is left of what was there.
    _numbers = const {};
    if (_typesetter == null) {
      _clearLabels();
    }
    final labelsBefore = _labels;
    final labels = <_LabelKey, LineLabel>{};
    try {
      _numbers = _find(context.viewport, (text, classNames) {
        if (classNames == _kActive) {
          if (labelsBefore[(text, '')] case final usual?) {
            labels[(text, '')] = usual;
          }
        }
        return labels[(text, classNames)] ??=
            labelsBefore[(text, classNames)] ??
            (_typesetter ??= _createTypesetter()).createLabel(
              text,
              classNames: classNames,
            );
      });
    } finally {
      for (final MapEntry(:key, :value) in labelsBefore.entries) {
        if (!labels.containsKey(key)) {
          value.dispose();
        }
      }
      _labels = labels;
    }
    return !mapEquals(before, _numbers);
  }

  Map<int, _Number> _find(
    ViewportData viewport,
    LineLabel Function(String text, String classNames) labelOf,
  ) {
    final options = context.configuration.options;
    final numbers = options.get(.lineNumbers);
    if (numbers == .off) {
      return const {};
    }
    final ViewModel(:coordinatesConverter, :model, :lineCount) =
        context.viewModel;
    Position toText(Position position) =>
        coordinatesConverter.convertViewPositionToModelPosition(position);
    final Position(lineNumber: cursorLine) = toText(
      viewport.selections.first.position,
    );
    _cursorLine = cursorLine;
    final decorations = [
      for (final decoration in viewport.getDecorationsInViewport())
        if (decoration.options.lineNumberClassName case final className?)
          (range: decoration.range, className: className),
    ];
    final result = <int, _Number>{};
    final ViewportData(:startLineNumber, :endLineNumber) = viewport;
    for (var i = startLineNumber; i <= endLineNumber; i++) {
      final Position(lineNumber: textLine, :column) = toText(Position(i, 1));
      // Only the first part of a wrapped line has a number.
      final text = column == 1
          ? _textOf(textLine, cursorLine, numbers, lineCount: model.lineCount)
          : '';
      if (text.isEmpty) {
        continue;
      }
      var isDimmed = false;
      if (i == lineCount && context.viewModel.getLineLength(i) == 0) {
        switch (options.get(.renderFinalNewline)) {
          case .off:
            continue;
          case .dimmed:
            isDimmed = true;
          case .on:
        }
      }
      final added = [
        for (final (:range, :className) in decorations)
          if (range.startLineNumber <= i && i <= range.endLineNumber) className,
      ];
      // The later ones count.
      final classNames = [
        if (textLine == cursorLine) _kActive,
        if (isDimmed) _kDimmed,
        ...added,
      ].join(' ');
      result[i] = (
        label: labelOf(text, classNames),
        background: added.isEmpty
            ? null
            : (_typesetter ??= _createTypesetter()).backgroundOf(classNames),
        isAtStart: numbers == .relative && textLine == cursorLine,
      );
    }
    return result;
  }

  static String _textOf(
    int lineNumber,
    int cursorLine,
    EditorLineNumbers numbers, {
    required int lineCount,
  }) {
    if (numbers.render case final render?) {
      // Spaces count as in HTML: one between two words, and none beside them.
      return render(lineNumber)
          .split(_kSpaces)
          .where((word) => word.isNotEmpty)
          .join(' ');
    }
    final isShown =
        numbers != .interval ||
        lineNumber == cursorLine ||
        lineNumber % 10 == 0 ||
        lineNumber == lineCount;
    return !isShown
        ? ''
        : numbers == .relative && lineNumber != cursorLine
        ? '${(lineNumber - cursorLine).abs()}'
        : '$lineNumber';
  }

  LineTypesetter _createTypesetter() {
    final EditorTheme(:getColor) = context.theme;
    final usual = getColor(kEditorLineNumbers);
    final dimmed = getColor(kEditorDimmedLineNumber) ?? usual?.fade(0.4);
    return LineTypesetter(
      font: context.configuration.options.get(.fontInfo),
      defaultStyle: PartStyle(color: usual?.toUi()),
      styleOf: (className) => switch (className) {
        _kActive => PartStyle(color: getColor(kEditorActiveLineNumber)?.toUi()),
        _kDimmed => PartStyle(color: dimmed?.toUi()),
        '' => null,
        _ => _styleOfDecoration?.call(className),
      },
      hasTabularDigits: true,
    );
  }

  @override
  void paintLine(Canvas canvas, int lineNumber, Rect box) {
    final number = _numbers[lineNumber];
    if (number == null) {
      return;
    }
    final (:label, :background, :isAtStart) = number;
    final EditorLayoutInfo(:lineNumbersLeft, :lineNumbersWidth) = context
        .configuration
        .options
        .get(.layoutInfo);
    final left = lineNumbersLeft.toDouble();
    if (background != null) {
      canvas.drawRect(
        snap(
          Rect.fromLTWH(left, box.top, lineNumbersWidth.toDouble(), box.height),
        ),
        Paint()..color = background,
      );
    }
    final (:top, :height) = exactPlaceOf(lineNumber);
    label.paint(
      canvas,
      Offset(
        isAtStart
            ? left
            // One that is too wide goes on to the right.
            : left + math.max(0, lineNumbersWidth - label.width),
        top,
      ),
      lineHeight: height,
    );
  }
}

final _kSpaces = RegExp(r'[ \t\r\n\f]+');
