import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/view_parts/content_widgets/content_widgets.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import '../text_steps.dart';
import 'view_model.dart' show ChangingConfiguration;

typedef _Json = Map<String, Object?>;

/// Covers `contentWidgets.ts` and `overlayWidgets.ts`: where widgets with a size
/// stand, in the editor and in the window around it, among edits, other wrapping,
/// folded lines and scrolling.
///
/// Upstream leaves it to the owner of a widget to correct its number when lines come
/// or go above it. Its side does that for it, by the same rule as the port;
/// `port/notes/view.md` has the reasons, and those of what is left out here:
/// widgets with an ordinal in the right corners, and how far to the side one at the
/// top in the middle is.
class EditorWidgetsScenario extends Scenario {
  const EditorWidgetsScenario();

  @override
  String get name => 'editorWidgets';

  static const _kinds = [
    ...['widgets', 'widgets', 'widgets', 'widgets', 'scroll', 'scroll'],
    ...['edit', 'edit', 'edit', 'undo', 'hide', 'inject', 'configure', 'value'],
  ];

  static _Json _size(Rng rng) => {
    // Halves are part of a pixel. Some have no room anywhere.
    'width': rng.below(rng.below(4) == 0 ? 700 : 160) / 2,
    'height': rng.below(rng.below(4) == 0 ? 500 : 100) / 2,
  };

  static _Json? _place(Rng rng) {
    if (rng.below(12) == 0) {
      return null;
    }
    final line = rng.below(10);
    return {
      'line': line,
      'column': rng.below(12),
      'other': rng.below(2) == 0
          ? null
          : [rng.below(4) == 0 ? rng.below(10) : line, rng.below(12)],
      'preference': ContentWidgetPreference
          .values[rng.below(ContentWidgetPreference.values.length)]
          .name,
      'affinity': rng.below(2) == 0 ? null : rng.below(5),
    };
  }

  static _Json? _corner(Rng rng) {
    final corner = rng.below(5);
    return switch (corner) {
      3 => {'left': rng.below(200) / 2, 'top': rng.below(200) / 2},
      4 => null,
      _ => {
        'corner': corner,
        'stackOrdinal': corner == OverlayCorner.topCenter.index
            ? const [null, 0, 1, 1, 2][rng.below(5)]
            : null,
      },
    };
  }

  static _Json _change(Rng rng) {
    final widget = rng.below(100);
    return switch (rng.below(12)) {
      < 4 => {
        'kind': 'add',
        'place': _place(rng),
        'size': _size(rng),
        'overflows': rng.below(2) == 0,
      },
      4 => {'kind': 'move', 'widget': widget, 'place': _place(rng)},
      5 => {'kind': 'resize', 'widget': widget, 'size': _size(rng)},
      6 => {'kind': 'remove', 'widget': widget},
      7 => {'kind': 'addAgain', 'widget': widget},
      8 => {
        'kind': 'addOverlay',
        'corner': _corner(rng),
        'size': _size(rng),
        'minWidth': rng.below(3) == 0 ? rng.below(500) : 0,
      },
      9 => {'kind': 'moveOverlay', 'widget': widget, 'corner': _corner(rng)},
      10 => {'kind': 'widen', 'widget': widget, 'minWidth': rng.below(500)},
      _ => {'kind': 'removeOverlay', 'widget': widget},
    };
  }

  static _Json _step(Rng rng, String kind) => {
    'kind': kind,
    ...switch (kind) {
      'widgets' => {
        'changes': [for (var i = rng.below(5); i > 0; i--) _change(rng)],
      },
      'scroll' => {
        'numbers': [rng.below(200), rng.below(150)],
      },
      _ => TextSteps.generate(rng, kind),
    },
  };

  @override
  Object? generate(Rng rng) => {
    'text': TextSteps.text(rng, 40),
    'tabSize': 1 + rng.below(4),
    'settings': {
      ...TextSteps.settings(rng),
      if (rng.below(2) == 0) ...{
        'glyphMargin': false,
        'lineNumbers': 'off',
        'folding': false,
      },
      if (rng.below(2) == 0)
        'minimap': {
          'enabled': rng.below(3) == 0,
          'side': const ['left', 'right'][rng.below(2)],
        },
    },
    'cellWidth': 3 + rng.below(8),
    // The editor is 100 pixels wide and can stand partly out of the window.
    'window': {
      'width': 40 + rng.below(400),
      'height': 60 + rng.below(400),
      'left': rng.below(200) - 40,
      'top': rng.below(200) - 40,
    },
    'steps': [
      {
        'kind': 'widgets',
        'changes': [for (var i = 1 + rng.below(4); i > 0; i--) _change(rng)],
      },
      for (var i = 1 + rng.below(8); i > 0; i--)
        _step(rng, _kinds[rng.below(_kinds.length)]),
    ],
  };

  @override
  Object? run(Object? input) {
    input as _Json;
    final configurations = Configurations(const LanguageConfiguration());
    final model = createModel(
      input['text']! as String,
      configurations,
      tabSize: input['tabSize']! as int,
    );
    final editor = _Editor(model, configurations, input);
    try {
      return [
        for (final step in (input['steps']! as List<Object?>).cast<_Json>())
          editor.perform(step),
      ];
    } finally {
      editor.dispose();
      model.dispose();
    }
  }
}

class _Editor(
  final TextModel _model,
  final Configurations _configurations,
  final _Json _input,
) {
  late final _configuration = ChangingConfiguration(
    _input['settings']! as _Json,
    (_) {},
  );
  late final ViewContext _context = createViewContextWith(
    _model,
    _configuration,
    _configurations,
  );
  late final _text = TextSteps(_model, _viewModel, _configuration);
  final _contents = ContentWidgets();
  final _overlays = OverlayWidgets();
  final List<ContentWidget> _content = [];
  final List<OverlayWidget> _overlay = [];
  final Map<EditorWidget, ({double width, double height})> _sizes = {};

  ViewModel get _viewModel => _context.viewModel;

  this {
    _viewModel.viewLayout.maxLineWidth = 200;
    _contents.attachTo(_viewModel);
    _overlays.attachTo(_viewModel);
  }

  void dispose() {
    _contents.dispose();
    _overlays.dispose();
    _viewModel.dispose();
    _configuration.dispose();
  }

  Object? perform(_Json step) {
    switch (step) {
      case {'kind': 'widgets', 'changes': final List<Object?> changes}:
        changes.cast<_Json>().forEach(_change);
      case {'kind': 'scroll', 'numbers': [final int top, final int left]}:
        _viewModel.viewLayout.setScrollPosition(
          .immediate,
          scrollTop: top.toDouble(),
          scrollLeft: left.toDouble(),
        );
      default:
        _text.run(step);
    }
    return _describe();
  }

  static ContentWidgetPosition? _positionOf(Object? place) => switch (place) {
    {
      'line': final int line,
      'column': final int column,
      'other': final other,
      'preference': final String preference,
      'affinity': final int? affinity,
    } =>
      ContentWidgetPosition(
        Position(line, column),
        secondaryPosition: switch (other) {
          [final int line, final int column] => Position(line, column),
          _ => null,
        },
        preference: .values.byName(preference),
        affinity: affinity == null ? null : .values[affinity],
      ),
    _ => null,
  };

  static OverlayWidgetPlace? _cornerOf(Object? corner) => switch (corner) {
    {'corner': final int corner, 'stackOrdinal': final int? ordinal} => .corner(
      .values[corner],
      stackOrdinal: ordinal,
    ),
    {'left': final num left, 'top': final num top} => .at(
      left: left.toDouble(),
      top: top.toDouble(),
    ),
    _ => null,
  };

  static ({double width, double height}) _sizeOf(Object? size) {
    size as _Json;
    return (
      width: (size['width']! as num).toDouble(),
      height: (size['height']! as num).toDouble(),
    );
  }

  void _change(_Json change) {
    switch (change) {
      case {
        'kind': 'add',
        'place': final place,
        'size': final size,
        'overflows': final bool overflows,
      }:
        final widget = ContentWidget(
          position: _positionOf(place),
          overflowsEditor: overflows,
        );
        _content.add(widget);
        _sizes[widget] = _sizeOf(size);
        _contents.add(widget);
      case {
        'kind': 'addOverlay',
        'corner': final corner,
        'size': final size,
        'minWidth': final num minWidth,
      }:
        final widget = OverlayWidget(
          place: _cornerOf(corner),
          minContentWidth: minWidth.toDouble(),
        );
        _overlay.add(widget);
        _sizes[widget] = _sizeOf(size);
        _overlays.add(widget);
      case {
        'kind': 'moveOverlay' || 'widen' || 'removeOverlay',
        'widget': final int number,
      }:
        if (_overlay.isEmpty) {
          return;
        }
        final widget = _overlay[number % _overlay.length];
        if (!_overlays.contains(widget)) {
          return;
        }
        switch (change) {
          case {'corner': final corner}:
            widget.place = _cornerOf(corner);
          case {'minWidth': final num minWidth}:
            widget.minContentWidth = minWidth.toDouble();
          default:
            _overlays.remove(widget);
        }
      case {'widget': final int number} when _content.isNotEmpty:
        final widget = _content[number % _content.length];
        switch (change) {
          case {'kind': 'move', 'place': final place}:
            widget.position = _positionOf(place);
          case {'kind': 'resize', 'size': final size}:
            _sizes[widget] = _sizeOf(size);
          case {'kind': 'remove'}:
            _contents.remove(widget);
          case {'kind': 'addAgain'} when !_contents.contains(widget):
            _contents.add(widget);
        }
    }
  }

  static Object? _numbersOf(Position? position) =>
      position == null ? null : [position.lineNumber, position.column];

  Object? _describe() {
    final options = _configuration.options;
    final layout = _viewModel.viewLayout;
    final layoutInfo = options.get(.layoutInfo);
    final lines = layout.getLinesViewportData();
    final cellWidth = _input['cellWidth']! as int;
    final window = (_input['window']! as _Json).cast<String, int>();
    final editorLeft = window['left']!.toDouble();
    final inEditor = WidgetRoom.inEditor(
      width: layout.currentViewport.width.toDouble(),
      height: layout.currentViewport.height.toDouble(),
    );
    final inWindow = WidgetRoom.inWindow(
      left: 0,
      top: 0,
      right: window['width']!.toDouble(),
      bottom: window['height']!.toDouble(),
      editorLeft: editorLeft,
      editorRight: editorLeft + layoutInfo.width,
    );
    WidgetRoom roomFor(ContentWidget widget) =>
        widget.overflowsEditor ? inWindow : inEditor;
    final places = {
      for (final it in _contents.findInView(
        startLineNumber: lines.startLineNumber,
        endLineNumber: lines.endLineNumber,
        getLeftOf: (position) => (position.column - 1.0) * cellWidth,
      ))
        it.widget:
            (it.widget.overflowsEditor
                    ? it.inWindow(
                        left: editorLeft + layoutInfo.contentLeft,
                        top: window['top']!.toDouble(),
                      )
                    : it)
                .placeIn(
                  roomFor(it.widget),
                  width: math.min(
                    _sizes[it.widget]!.width,
                    roomFor(it.widget).maxWidth,
                  ),
                  height: _sizes[it.widget]!.height,
                  characterWidth: options
                      .get(.fontInfo)
                      .typicalFullwidthCharacterWidth,
                ),
    };
    final overlays = [
      for (final it in _overlays.all)
        if (it.place != null) it,
    ];
    final corners = OverlayWidgets.placeAll([
      for (final it in overlays)
        (
          place: it.place!,
          width: _sizes[it]!.width.ceilToDouble(),
          height: _sizes[it]!.height.ceilToDouble(),
        ),
    ], layoutInfo);
    return [
      layout.scrollWidth,
      [
        for (final widget in _content)
          if (_contents.contains(widget))
            [
              _numbersOf(widget.position?.position),
              _numbersOf(widget.position?.secondaryPosition),
              switch (places[widget]) {
                WidgetPlace(:final side, :final left, :final top) => [
                  side.name,
                  // Counted from the start of the text there
                  widget.overflowsEditor
                      ? left
                      : left + layout.currentScrollLeft,
                  top,
                ],
                null => null,
              },
              places.containsKey(widget) ? roomFor(widget).maxWidth : null,
            ]
          else
            null,
      ],
      [
        for (final widget in _overlay)
          if (overlays.indexOf(widget) case final i when i >= 0)
            [
              if (widget.place case OverlayWidgetCorner(corner: .topCenter))
                'center'
              else
                corners[i].left,
              corners[i].top,
            ]
          else
            null,
      ],
    ];
  }
}
