import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/mouse_target.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// Covers `mouseTarget.ts`: what is at a place of the editor, with wrapped
/// lines, injected texts, room between the lines, padding, a scrolled text and
/// cursors.
///
/// Both sides have the same places of the characters, which a real view asks its
/// engine for. The comparison of the views has the real ones. Lines from right to
/// left are left out: the port knows better where they are, see
/// `port/notes/view.md`.
class MouseTargetScenario extends Scenario {
  const MouseTargetScenario();

  @override
  String get name => 'mouseTarget';

  static const _texts = [
    ...['a', 'bc', 'foo ', ' ', '  ', '    ', '\t', '漢', '😀', 'e\u0301', 'ế'],
    ...['\n', '\n', '\n    ', '\n\t', '\n\n'],
  ];

  @override
  Object? generate(Rng rng) {
    bool one(int share) => rng.below(share) == 0;
    final cellWidth = const [7, 7.5, 7.8125, 10, 16.25][rng.below(5)];
    return {
      'text': [
        for (var i = rng.below(24); i > 0; i--)
          _texts[rng.below(_texts.length)],
      ].join(),
      'tabSize': 1 + rng.below(4),
      'settings': {
        if (one(2)) ...{
          'wordWrap': 'wordWrapColumn',
          'wordWrapColumn': 3 + rng.below(9),
          'wrappingIndent': const ['none', 'same', 'indent'][rng.below(3)],
        },
        if (one(3)) 'stickyTabStops': true,
        if (one(3)) 'padding': {'top': rng.below(30), 'bottom': rng.below(30)},
        if (one(3)) 'glyphMargin': false,
        if (one(3)) 'lineNumbers': 'off',
        if (one(3)) 'folding': false,
      },
      'injectedTexts': [
        if (one(2))
          for (var i = rng.below(4); i > 0; i--)
            [
              rng.below(6),
              1 + rng.below(8),
              const [': n', 'x', '漢'][rng.below(3)],
            ],
      ],
      'zones': [
        if (one(3))
          for (var i = rng.below(4); i > 0; i--)
            [rng.below(12), 1 + rng.below(40)],
      ],
      'lanes': [
        if (one(2))
          for (var i = rng.below(4); i > 0; i--)
            [1 + rng.below(3), rng.below(6)],
      ],
      'scroll': [rng.below(60), one(2) ? 0 : rng.below(40)],
      'cellWidth': cellWidth,
      'cursors': [
        for (var i = rng.below(4); i > 0; i--)
          [
            rng.below(8),
            1 + rng.below(10),
            const [1, 2, 10][rng.below(3)],
            19,
          ],
      ],
      'places': [
        for (var i = 0; i < 12; i++)
          {
            // Not outside of the editor, where the drag looks for itself.
            'x': rng.below(one(3) ? 400 : 1200) / 4,
            // With the last pixels of a line upstream can take the next one, see
            // port/notes/view.md.
            'y': 1 + rng.below(393) / 4,
            'part': one(12)
                ? 'scrollbar'
                : one(12)
                ? const ['contentWidget', 'overlayWidget'][rng.below(2)]
                : one(3)
                ? 'lineDecoration'
                : 'none',
          },
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    List<List<Object?>> lists(String name) =>
        (input[name]! as List<Object?>).cast<List<Object?>>();
    final configurations = Configurations(const LanguageConfiguration());
    final model = createModel(
      input['text']! as String,
      configurations,
      tabSize: input['tabSize']! as int,
    );
    final context = createViewContext(
      model,
      input['settings']! as Map<String, Object?>,
      configurations,
    );
    final ViewContext(:viewModel, :viewLayout) = context;
    try {
      model.deltaDecorations(const [], [
        for (final [line as int, column as int, content as String] in lists(
          'injectedTexts',
        ))
          ModelDeltaDecoration(
            range: .fromPositions(
              model.validatePosition(
                Position(1 + line % model.lineCount, column),
              ),
            ),
            options: ModelDecorationOptions(
              description: 'injected',
              after: InjectedTextOptions(content: content),
              showIfCollapsed: true,
            ),
          ),
      ]);
      viewModel.changeWhitespace((accessor) {
        for (final [line as int, height as int] in lists('zones')) {
          accessor.insertWhitespace(
            line % (viewModel.lineCount + 1),
            ordinal: 0,
            height: height,
            minWidth: 0,
          );
        }
      });
      viewModel.glyphLanes.reset(model.lineCount);
      for (final [lane as int, line as int] in lists('lanes')) {
        final lineNumber = 1 + line % model.lineCount;
        viewModel.glyphLanes.push(
          GlyphMarginLane.values[lane - 1],
          Range(lineNumber, 1, lineNumber, 1),
        );
      }
      final [scrollTop as int, scrollLeft as int] =
          input['scroll']! as List<Object?>;
      viewLayout
        ..maxLineWidth = 200
        ..setScrollPosition(
          .immediate,
          scrollTop: scrollTop.toDouble(),
          scrollLeft: scrollLeft.toDouble(),
        );
      final text = _Text(
        context,
        (input['cellWidth']! as num).toDouble(),
        lists('cursors'),
      );
      final finder = MouseTargetFinder(context, text);
      return [
        for (final place in input['places']! as List<Object?>)
          if (place case {
            'x': final num x,
            'y': final num y,
            'part': final String part,
          })
            // An injected text that wraps. Upstream then looks for the mouse in
            // the line above; see port/notes/view.md.
            text.isOnLineAbove(x.toDouble(), y.toDouble())
                ? null
                : _find(
                    finder,
                    x.toDouble(),
                    y.toDouble(),
                    part,
                    viewModel.coordinatesConverter,
                  ),
      ];
    } finally {
      viewModel.dispose();
      model.dispose();
    }
  }

  static Object? _find(
    MouseTargetFinder finder,
    double x,
    double y,
    String part,
    ICoordinatesConverter converter,
  ) {
    final target = finder.find(
      x,
      y,
      widget: switch (part) {
        'contentWidget' => ContentWidget(),
        'overlayWidget' => OverlayWidget(),
        _ => null,
      },
      isOnScrollbar: part == 'scrollbar',
      isOnLineDecoration: part == 'lineDecoration',
    );
    final column = finder.getMouseColumn(x);
    return [
      _describe(target, column),
      _describe(target.toModel(converter), column),
    ];
  }

  static Object? _describe(MouseTarget target, int column) => [
    switch (target) {
      UnknownTarget() => 'unknown',
      MarginTarget(:final part) => part.name,
      ViewZoneTarget(:final isInMargin) => isInMargin ? 'zoneInMargin' : 'zone',
      TextTarget() => 'text',
      EmptyTarget() => 'empty',
      OutsideTarget() => throw StateError('$target'),
      ScrollbarTarget() => 'scrollbar',
      ContentWidgetTarget() => 'contentWidget',
      OverlayWidgetTarget() => 'overlayWidget',
    },
    target.mouseColumn,
    column,
    '${target.position}',
    '${target.range}',
    switch (target) {
      MarginTarget(:final isAfterLines) => isAfterLines,
      EmptyTarget(:final isOutsideLines) => isOutsideLines,
      _ => null,
    },
    target is EmptyTarget ? target.distanceToText : null,
    target is MarginTarget ? target.offset : null,
    switch (target) {
      MarginTarget(:final lane?) => lane.index + 1,
      _ => null,
    },
    target is TextTarget ? target.injectedText?.content : null,
    switch (target) {
      ViewZoneTarget(:final zone) => [
        zone.afterLineNumber,
        '${zone.positionBefore}',
        '${zone.positionAfter}',
      ],
      _ => [null, 'null', 'null'],
    },
  ];
}

/// The places that `parity/upstream/mouseTarget.ts` has too.
class _Text(
  final ViewContext _context,
  final double _cellWidth,
  final List<List<Object?>> _numbers,
) implements IPaintedText {
  @override
  late final List<PaintedCursor> cursors = [
    for (final [line as int, column as int, width as int, height as int]
        in _numbers)
      _createCursor(line, column, width, height),
  ];

  PaintedCursor _createCursor(int line, int column, int width, int height) {
    final ViewContext(:viewModel, :viewLayout) = _context;
    final lineNumber = 1 + line % viewModel.lineCount;
    final position = Position(
      lineNumber,
      1 + column % viewModel.getLineMaxColumn(lineNumber),
    );
    return (
      position: position,
      left: getLeftOf(position).toDouble(),
      top: viewLayout
          .getVerticalOffsetForLineNumber(position.lineNumber)
          .toDouble(),
      width: width.toDouble(),
      height: height.toDouble(),
    );
  }

  /// Whether the injected text at a place of the editor belongs to the line above.
  bool isOnLineAbove(double x, double y) {
    final ViewContext(:viewModel, :viewLayout) = _context;
    final lineNumber = viewLayout.getLineNumberAtVerticalOffset(
      viewLayout.currentScrollTop + y,
    );
    final EditorLayoutInfo(:contentLeft) = _context.configuration.options.get(
      .layoutInfo,
    );
    final column = getColumnAt(
      lineNumber,
      x - contentLeft + viewLayout.currentScrollLeft,
    );
    return viewModel
            .normalizePosition(Position(lineNumber, column), .none)
            .lineNumber !=
        lineNumber;
  }

  List<double> _placesOf(int lineNumber) {
    final places = [0.0];
    for (final code
        in _context.viewModel.getLineContent(lineNumber).codeUnits) {
      places.add(
        places.last +
            switch (code) {
              0x9 => 3 * _cellWidth,
              >= 0xdc00 && < 0xe000 || >= 0x300 && < 0x370 => 0,
              >= 0x3000 => 2 * _cellWidth,
              _ => _cellWidth,
            },
      );
    }
    return places;
  }

  @override
  ({double left, double right}) getExtentOfLine(int lineNumber) =>
      (left: 0, right: _placesOf(lineNumber).last);

  @override
  int getLeftOf(Position position) =>
      _placesOf(position.lineNumber)[position.column - 1].round();

  @override
  int getColumnAt(int lineNumber, double left) {
    final places = _placesOf(lineNumber);
    var column = 1;
    for (final (i, place) in places.indexed) {
      if ((place - left).abs() < (places[column - 1] - left).abs()) {
        column = i + 1;
      }
    }
    return column;
  }
}
