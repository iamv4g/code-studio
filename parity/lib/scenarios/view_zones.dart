import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/view_parts/view_zones/view_zones.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'view_model.dart' show ChangingConfiguration;

/// Covers `viewZones.ts`: the room of zones that are added, moved, changed and
/// removed among edits, other wrapping, folded lines and other heights of a line.
///
/// Upstream leaves it to the owner of a zone to correct its number when lines come
/// or go above it, and never reads a new order or least width. Its side does both
/// for it, by the same rule as the port; `port/notes/view.md` has the reasons.
class ViewZonesScenario extends Scenario {
  const ViewZonesScenario();

  @override
  String get name => 'viewZones';

  static const _texts = [
    ...['a', 'bc ', 'def', ' ', '\t', '😀', '漢', 'abcdefgh'],
    ...['\n', '\n', '\n', '\n\t', '\n  ', '\n\n'],
  ];

  static const _kinds = [
    ...['zones', 'zones', 'zones', 'zones', 'edit', 'edit', 'edit', 'edit'],
    ...['undo', 'hide', 'hide', 'inject', 'configure', 'configure', 'value'],
  ];

  static String _text(Rng rng, int length) => [
    for (var i = rng.below(length); i > 0; i--)
      _texts[rng.below(_texts.length)],
  ].join();

  static List<int> _numbers(Rng rng, int count) => [
    for (var i = 0; i < count; i++) rng.below(1000000),
  ];

  static Map<String, Object?> _settings(Rng rng, int from) => {
    for (final MapEntry(:key, value: values) in const <String, List<Object>>{
      'wordWrap': ['off', 'wordWrapColumn', 'wordWrapColumn'],
      'wordWrapColumn': [3, 5, 8],
      'wrappingIndent': ['none', 'same', 'indent'],
      'padding': [
        {'top': 7, 'bottom': 3},
        {'top': 0},
      ],
    }.entries)
      if (rng.below(from) == 0) key: values[rng.below(values.length)],
  };

  static Map<String, Object?> _place(Rng rng) => {
    'line': rng.below(12),
    'column': rng.below(2) == 0 ? null : 1 + rng.below(12),
    'affinity': rng.below(2) == 0 ? null : rng.below(5),
  };

  static Map<String, Object?> _size(Rng rng) {
    final kind = rng.below(3);
    return {
      // Halves are a part of a line.
      'lines': kind == 0 ? rng.below(7) / 2 : null,
      'pixels': kind == 1 ? rng.below(130) / 2 : null,
      'minWidth': rng.below(3) == 0 ? rng.below(300) : null,
      'ordinal': rng.below(3) == 0 ? rng.below(20) : null,
    };
  }

  static Map<String, Object?> _change(Rng rng) {
    final kind = const [
      ...['add', 'add', 'add', 'move', 'update', 'remove', 'addAgain'],
    ][rng.below(7)];
    return {
      'kind': kind,
      if (kind == 'add') ...{
        'showsInHiddenArea': rng.below(3) == 0,
        'sendsClicksToText': rng.below(2) == 0,
      } else
        'zone': rng.below(100),
      if (kind == 'add' || kind == 'move') 'place': _place(rng),
      if (kind == 'add' || kind == 'update') 'size': _size(rng),
    };
  }

  static Map<String, Object?> _step(Rng rng, String kind) => {
    'kind': kind,
    'numbers': _numbers(rng, 3 + 2 * rng.below(2)),
    'text': _text(rng, kind == 'value' ? 30 : 6),
    'settings': _settings(rng, 2),
    'changes': [
      if (kind == 'zones')
        for (var i = rng.below(5); i > 0; i--) _change(rng),
    ],
    'fails': kind == 'zones' && rng.below(8) == 0,
    'probes': _numbers(rng, 6),
  };

  @override
  Object? generate(Rng rng) => {
    'text': _text(rng, 40),
    'tabSize': 1 + rng.below(4),
    'settings': _settings(rng, 2),
    'steps': [
      _step(rng, 'zones'),
      for (var i = 1 + rng.below(8); i > 0; i--)
        _step(rng, _kinds[rng.below(_kinds.length)]),
    ],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = Configurations(const LanguageConfiguration());
    final model = createModel(
      input['text']! as String,
      configurations,
      tabSize: input['tabSize']! as int,
    );
    final editor = _Editor(
      model,
      configurations,
      input['settings']! as Map<String, Object?>,
    );
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) =>
        editor._log.add('unexpected');
    try {
      return [
        for (final step
            in (input['steps']! as List<Object?>).cast<Map<String, Object?>>())
          editor.perform(step),
      ];
    } finally {
      editor.dispose();
      model.dispose();
      errorHandler.unexpectedErrorHandler = previous;
    }
  }
}

class _Editor(
  final TextModel _model,
  final Configurations _configurations,
  Map<String, Object?> settings,
) extends ViewEventHandler {
  List<Object?> _log = [];
  List<String> _injected = [];
  final List<ViewZone> _zones = [];
  final Set<ViewZone> _inEditor = {};
  final _configuration = ChangingConfiguration(settings, (_) {});
  late final ViewContext _context = createViewContextWith(
    _model,
    _configuration,
    _configurations,
  );
  late final _viewZones = ViewZones(_context);

  ViewModel get _viewModel => _context.viewModel;

  this {
    _viewZones;
    _viewModel
      ..viewLayout.maxLineWidth = 40
      ..addViewEventHandler(this);
  }

  @override
  void dispose() {
    _viewModel.removeViewEventHandler(this);
    _viewZones.dispose();
    _viewModel.dispose();
    _configuration.dispose();
    super.dispose();
  }

  @override
  void handleEvents(List<ViewEvent> events) => _log.addAll([
    for (final event in events)
      if (event is ViewZonesChangedEvent) 'zones',
  ]);

  Object? perform(Map<String, Object?> step) {
    _log = [];
    _run(step);
    return [
      step['kind'] == 'zones' ? [..._log] : null,
      describe((step['probes']! as List<Object?>).cast()),
    ];
  }

  void _run(Map<String, Object?> step) {
    final numbers = (step['numbers']! as List<Object?>).cast<int>();
    final [first, second, third, ...] = numbers;
    switch (step['kind']) {
      case 'zones':
        _log.add(
          _viewZones.changeZones((changes) {
            for (final change
                in (step['changes']! as List<Object?>)
                    .cast<Map<String, Object?>>()) {
              _change(changes, change);
            }
            if (step['fails']! as bool) {
              throw StateError('fails');
            }
          }),
        );
      case 'edit':
        final offsets = [
          for (final number in numbers) number % (_model.getValueLength() + 1),
        ]..sort();
        _model.pushEditOperations(null, [
          for (var i = 0; i + 1 < offsets.length; i += 2)
            if (i == 0 || offsets[i] > offsets[i - 1])
              SingleEditOperation(
                range: .fromPositions(
                  _model.getPositionAt(offsets[i]),
                  _model.getPositionAt(offsets[first % 3 == 0 ? i + 1 : i]),
                ),
                text: i % 4 == 0 ? step['text']! as String : 'x',
              ),
        ], (_) => null);
      case 'undo':
        _model.undo();
      case 'hide':
        _viewModel.setHiddenAreas(
          [
            for (var i = 1; i + 1 < numbers.length; i += 2)
              if (1 + numbers[i] % _model.lineCount case final from)
                Range(from, 1, from + numbers[i + 1] % 4, 1),
          ]..sort(Range.compareRangesUsingStarts),
        );
      case 'inject':
        _injected = _model.deltaDecorations(_injected, [
          for (final number in numbers)
            ModelDeltaDecoration(
              range: .fromPositions(
                _model.getPositionAt(number % (_model.getValueLength() + 1)),
              ),
              options: ModelDecorationOptions(
                description: 'injected',
                showIfCollapsed: true,
                after: InjectedTextOptions(
                  content: '123'.substring(number % 3),
                ),
              ),
            ),
        ]);
      case 'configure':
        _viewModel.setHiddenAreas(_viewModel.hiddenAreas);
        _configuration.update(
          step['settings']! as Map<String, Object?>,
          40 + first % 200,
          second.isEven ? 10 + third % 20 : 19,
        );
      case 'value':
        _model.setValue(step['text']! as String);
    }
  }

  static PositionAffinity? _affinityOf(Object? number) =>
      number == null ? null : PositionAffinity.values[number as int];

  static ViewZoneHeight? _heightOf(Map<String, Object?> size) => switch (size) {
    {'lines': final num lines} => .lines(lines.toDouble()),
    {'pixels': final num pixels} => .pixels(pixels.toDouble()),
    _ => null,
  };

  void _change(ViewZoneChanges changes, Map<String, Object?> change) {
    if (change case {
      'place': {
        'line': final int line,
        'column': final int? column,
        'affinity': final affinity,
      },
      'size': final Map<String, Object?> size,
    }) {
      final zone = ViewZone(
        afterLineNumber: line,
        afterColumn: column,
        affinity: _affinityOf(affinity),
        height: _heightOf(size) ?? const .lines(1),
        minWidth: size['minWidth'] as int? ?? 0,
        ordinal: size['ordinal'] as int?,
        showsInHiddenArea: change['showsInHiddenArea']! as bool,
        sendsClicksToText: change['sendsClicksToText']! as bool,
      );
      _zones.add(zone);
      _inEditor.add(changes.add(zone));
      return;
    }
    if (_zones.isEmpty) {
      return;
    }
    final zone = _zones[(change['zone']! as int) % _zones.length];
    switch (change) {
      case {'kind': 'addAgain'}:
        if (_inEditor.add(zone)) {
          changes.add(zone);
        }
      case {'kind': 'remove'}:
        changes.remove(zone);
        _inEditor.remove(zone);
      case {
        'place': {
          'line': final int line,
          'column': final int? column,
          'affinity': final affinity,
        },
      }:
        changes.move(
          zone,
          afterLineNumber: line,
          afterColumn: column,
          affinity: _affinityOf(affinity),
        );
      case {'size': final Map<String, Object?> size}:
        changes.update(
          zone,
          height: _heightOf(size),
          minWidth: size['minWidth'] as int?,
          ordinal: size['ordinal'] as int?,
        );
    }
  }

  Object? describe(List<int> probes) {
    final layout = _viewModel.viewLayout;
    final spaces = [
      for (final it in layout.whitespaces)
        (
          zone: _zones.indexOf(_viewZones[it.id]!),
          line: it.afterLineNumber,
          ordinal: it.ordinal,
          height: it.height,
        ),
    ];
    // Those with the same line and the same ordinal can stand in either order.
    for (var i = 1; i < spaces.length; i++) {
      for (
        var k = i;
        k > 0 &&
            spaces[k].line == spaces[k - 1].line &&
            spaces[k].ordinal == spaces[k - 1].ordinal &&
            spaces[k].zone < spaces[k - 1].zone;
        k--
      ) {
        (spaces[k], spaces[k - 1]) = (spaces[k - 1], spaces[k]);
      }
    }
    return [
      _viewModel.lineCount,
      layout.scrollHeight,
      layout.scrollWidth,
      [
        for (final (:zone, :line, :ordinal, :height) in spaces)
          [zone, line, ordinal, height, _zones[zone].isHidden],
      ],
      [
        for (final zone in _zones)
          if (_inEditor.contains(zone))
            [zone.afterLineNumber, zone.afterColumn],
      ],
      [
        for (final probe in probes)
          if (layout.getWhitespaceAtVerticalOffset(
                (probe % (layout.scrollHeight + 1)).toDouble(),
              )
              case (
                :final id,
                :final afterLineNumber,
                height: _,
                verticalOffset: _,
              ))
            [
              afterLineNumber,
              // Which one it is depends on their order.
              if (layout.getWhitespaceById(id)?.ordinal case final ordinal
                  when spaces
                          .where(
                            (it) =>
                                it.line == afterLineNumber &&
                                it.ordinal == ordinal,
                          )
                          .length ==
                      1)
                _viewZones[id]!.sendsClicksToText,
            ]
          else
            null,
      ],
    ];
  }
}
