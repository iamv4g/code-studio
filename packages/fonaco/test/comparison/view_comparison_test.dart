@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart'
    show kMiddleMouseButton, kPrimaryMouseButton;
import 'package:flutter/widgets.dart'
    show
        Align,
        Directionality,
        FocusNode,
        MediaQuery,
        MediaQueryData,
        Overlay,
        Padding,
        SizedBox,
        StringCharacters,
        ValueKey,
        Widget;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/config/char_width_reader.dart';
import 'package:fonaco/src/editor/browser/controller/edit_context/editor_input.dart';
import 'package:fonaco/src/editor/browser/editor_viewport.dart';
import 'package:fonaco/src/editor/browser/view.dart';
import 'package:fonaco/src/editor/browser/view_parts/decorations/decoration_style.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/painted_baseline.dart';
import 'package:fonaco/src/editor/browser/widget/code_editor/contributed_styles.dart';
import 'package:fonaco/src/platform/colors.dart';

import '../support/shown_ruler.dart';
import '../support/test_editor.dart';
import '../support/test_font.dart';
import '../support/test_input.dart';
import '../support/text_canvas.dart';

/// Answers the inputs of `parity/bin/view.dart`, which compares the answers with
/// those of VS Code. It needs their files, and so does nothing by itself.
void main() {
  setUpAll(loadTestFont);

  final inputs = Platform.environment['VIEW_INPUTS'];
  final upstream = Platform.environment['VIEW_UPSTREAM'];
  final outputs = Platform.environment['VIEW_OUTPUTS'];

  // That of Chrome, on the same machine
  setUp(() {
    if (Platform.environment.containsKey('VIEW_AS_LINUX')) return;
    if (Platform.isMacOS) operatingSystem = .macintosh;
    if (Platform.isWindows) operatingSystem = .windows;
  });
  tearDown(() => operatingSystem = .linux);

  testWidgets('answers the inputs of the comparison with VS Code', (
    tester,
  ) async {
    final expected = File(upstream!).readAsLinesSync();
    final answers = [
      for (final (i, line) in File(inputs!).readAsLinesSync().indexed)
        jsonEncode(
          await _answerLike(
            jsonDecode(expected[i]) as _Json,
            tester,
            jsonDecode(line) as _Json,
          ),
        ),
    ];
    File(outputs!).writeAsStringSync(answers.map((it) => '$it\n').join());
  }, skip: inputs == null || upstream == null || outputs == null);
}

typedef _Json = Map<String, Object?>;

/// A clipboard that shows what was written to it, and is read as that of the
/// system is.
class _Clipboard extends TestClipboard {
  late final _plain = PlainTextClipboard(
    read: () async => content.text,
    write: (_) async {},
  );

  @override
  Future<void> write(
    String text,
    ClipboardMetadata metadata, {
    String? html,
  }) async {
    await _plain.write(text, metadata);
    await super.write(text, metadata);
  }

  @override
  Future<ClipboardContent> read() => _plain.read();
}

/// The font of the tests has no full-width character, so that each system takes
/// one from another font. [fullWidth] is that of Chrome.
CharWidthReader _readWidths(double fullWidth) =>
    (font, requests) => [
      for (final (i, width) in readCharWidths(font, requests).indexed)
        requests[i].text == '\uff4d' ? fullWidth + font.letterSpacing : width,
    ];

/// Where the mouse is taken a hair beside its place, by the [_inexactness]: only where
/// the text has another place to the left of it than to the right.
class _Besides([final List<double> _chosen = const []]) {
  /// How many steps the mouse has done.
  int stepCount = 0;

  /// The steps at such a place, in their order.
  final List<int> asked = [];

  /// How often the answer of VS Code was that of a hair beside.
  int count = 0;

  /// By how much for each pixel in front of the mouse.
  double next() {
    final beside = _chosen.elementAtOrNull(asked.length) ?? 0;
    asked.add(stepCount);
    if (beside != 0) {
      count++;
    }
    return beside;
  }
}

/// The first step of the mouse after which something else is selected or painted
/// than in VS Code, counted through all of them, or null.
int? _findStepThatDiffers(_Json upstream, _Json answer) {
  bool isEqual(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);
  final [expected, actual] = [
    for (final it in [upstream, answer])
      (it['results']! as List<Object?>).cast<_Json>(),
  ];
  var count = 0;
  for (final (i, result) in expected.indexed) {
    if (result['mouse'] case final List<Object?> steps) {
      final others = actual[i]['mouse']! as List<Object?>;
      for (final (j, step) in steps.indexed) {
        if (!isEqual(step, others[j])) {
          return count + j;
        }
      }
      count += steps.length;
      // Both sides of an injected text are one place in the text, but not here.
      if (!isEqual(result['backgrounds'], actual[i]['backgrounds'])) {
        return count - 1;
      }
    }
  }
  return null;
}

/// The answer to [input]. What the mouse does exactly in the middle of a character
/// cannot be asked again as in [_targetLike], for it changes the editor. So all is
/// done again, with the last such step that can be the cause a hair to the left and
/// then to the right. What agrees with VS Code before it stays as it is.
Future<_Json> _answerLike(
  _Json upstream,
  WidgetTester tester,
  _Json input,
) async {
  _Json? first;
  var chosen = <double>[];
  for (var tries = 0; tries < 64; tries++) {
    final besides = _Besides(chosen);
    final answer = await _answer(tester, input, upstream, besides);
    first ??= answer;
    final step = _inexactness == 0
        ? null
        : _findStepThatDiffers(upstream, answer);
    if (step == null) {
      return answer;
    }
    chosen = [
      for (final (i, asked) in besides.asked.indexed)
        if (asked <= step) chosen.elementAtOrNull(i) ?? 0,
    ];
    while (chosen.isNotEmpty && chosen.last > 0) {
      chosen.removeLast();
    }
    if (chosen.isEmpty) {
      return first;
    }
    chosen.last = chosen.last == 0 ? -_inexactness : _inexactness;
  }
  return first!;
}

Future<_Json> _answer(
  WidgetTester tester,
  _Json input,
  _Json upstream,
  _Besides besides,
) async {
  final fullWidth = (upstream['fullWidth']! as num).toDouble();
  final expected = upstream['results']! as List<Object?>;
  final looks = {
    for (final MapEntry(:key, :value)
        in (input['looks'] as _Json? ?? const {}).entries)
      key: _lookOf(value! as _Json),
  };
  final numberColors = {
    for (final MapEntry(:key, :value)
        in (input['numberLook'] as _Json? ?? const {}).entries)
      key: _color(value),
  };
  late final TestEditor editor;
  DecorationStyle? markStyle(String className) =>
      switch (contributedBoxStyle(className, editor.theme)) {
        final style? => _opaque(style),
        null => null,
      };
  editor = TestEditor(
    input['text']! as String,
    width: (input['width']! as num).toDouble(),
    height: (input['height']! as num).toDouble(),
    options: EditorOptions.fromJson(input['options']! as _Json),
    readWidths: _readWidths(fullWidth),
    defaultEol: operatingSystem == .windows ? .crlf : .lf,
    boxStyleOfDecoration: (className) =>
        looks[className] ?? markStyle(className),
    styleOfDecoration: (className) => className == 'n-mark'
        ? PartStyle(
            color: numberColors['color'],
            background: numberColors['background'],
          )
        : contributedTextStyle(className, editor.theme),
  );
  final model = editor.model;
  final other = switch (input['other']) {
    {
      'width': final int width,
      'height': final int height,
      'options': final _Json options,
    } =>
      TestEditor(
        '',
        sharedModel: model,
        width: width.toDouble(),
        height: height.toDouble(),
        options: EditorOptions.fromJson(options),
        readWidths: _readWidths(fullWidth),
      ),
    _ => null,
  };
  final steps = input['steps']! as List<Object?>;
  final widgets = steps.any((it) => (it! as _Json).containsKey('widgets'))
      ? _Widgets(tester, editor)
      : null;
  await widgets?.show(
    (expected.first! as _Json)['widgets']! as _Json,
    Offset(
      (input['left'] as num? ?? 0).toDouble(),
      (input['top'] as num? ?? 0).toDouble(),
    ),
  );
  final overview = ShownRuler(tester);
  var hasOverview = false;
  final layout = editor.layout;
  final places = [
    for (final place in input['places']! as List<Object?>) _position(place),
  ];
  final results = <_Json>[];
  var decorations = <String>[];
  var zones = <ViewZone>[];
  final colors = {
    for (final MapEntry(:key, :value) in (input['colors']! as _Json).entries)
      key: value! as String,
  };
  editor.changeTheme(switch (input['theme']) {
    'vs' => .light,
    'vs-dark' => .dark,
    'hc-black' => .highContrastDark,
    _ => .highContrastLight,
  }, colors: colors);
  final EditorView(:backgroundLayer, :marginLayer, :cursorLayer, :scrollLayer) =
      editor.view;
  final texts = [
    for (final it in [editor, ?other]) _TextPicture(it),
  ];
  _Painted? colorAt;
  List<Object?>? decorated;
  backgroundLayer.addListener(() => colorAt = decorated = null);
  _Json? margin;
  marginLayer.addListener(() => margin = null);
  // The signs in the margin are in it.
  List<Object?>? blocks;
  scrollLayer.addListener(() => margin = blocks = null);
  List<Object?>? cursors;
  cursorLayer.addListener(() => cursors = null);

  Future<void> nextFrame() async {
    editor.nextFrame();
    await _render(tester, editor);
    if (other != null) {
      other.nextFrame();
      await _render(tester, other);
    }
  }

  List<Object?>? mouse;
  final boxStyles = [
    ...looks.values,
    for (final className in const [
      'bracket-match',
      'selectionHighlight',
      'wordHighlight',
      'wordHighlightStrong',
      'wordHighlightText',
      'folded-background',
    ]) ...[
      if (markStyle(className) case final style?) ...[
        style,
        ?style.withoutFocus,
      ],
    ],
  ];
  // Those after which the marks come, the longest of 300 ms. One can follow on another:
  // what is folded after an edit sends a cursor to another word.
  Future<void> finishPauses() => tester.pump(const Duration(seconds: 1));
  Future<void> read() async {
    await finishPauses();
    await nextFrame();
    final marginNow = margin ??= (await tester.runAsync(
      () => _marginOf(editor, numberColors['background'], looks.values),
    ))!;
    final cursorsNow = cursors ??= (await tester.runAsync(
      () => _cursorsOf(editor),
    ))!;
    final colorOf = colorAt ??= (await tester.runAsync(
      () => _paintBackground(editor, boxStyles),
    ))!;
    final decoratedNow = decorated ??= _decorationsOf(
      colorOf,
      editor.configuration.options.get(.layoutInfo),
    );
    final blocksNow = blocks ??= await tester.runAsync<List<Object?>?>(
      () => _blocksOf(editor, looks.values),
    );
    final (:lines, :seen, :more) = _linesOf(editor, texts.first.places);
    final info = editor.configuration.options.get(.layoutInfo);
    results.add({
      'text': model.getValue(),
      'selections': _describeSelections(editor.viewModel.selections),
      'scrollTop': layout.currentScrollTop,
      'scrollLeft': layout.currentScrollLeft,
      'scrollWidth': layout.scrollWidth,
      'scrollHeight': layout.scrollHeight,
      'contentLeft': info.contentLeft,
      'contentWidth': info.contentWidth,
      'lines': lines,
      'backgrounds': [
        for (final (i, (:number, :top)) in seen.indexed)
          _backgroundsOf(
            colorOf.colorAt,
            top: top,
            lineHeight: layout.getLineHeightForLineNumber(number),
            isFirst: i == 0,
            isLast: i == seen.length - 1,
            info: info,
          ),
      ],
      'decorations': decoratedNow,
      'whitespace': colorOf.signs,
      'guides': colorOf.guides,
      'ruler': _rulerOf(editor),
      'rulers': colorOf.rulers,
      'wraps': colorOf.wraps,
      'blocks': blocksNow,
      ...marginNow,
      'cursors': cursorsNow,
      if (more.isNotEmpty) 'more': more,
      'dots': _dotsOf(editor),
      'places': [
        for (final Position(:lineNumber, :column) in places)
          if (lineNumber > model.lineCount)
            null
          else
            _placeOf(
              editor,
              Position(
                lineNumber,
                math.min(column, model.getLineMaxColumn(lineNumber)),
              ),
            ),
      ],
      'targets': [
        for (final (i, point) in (input['points']! as List<Object?>).indexed)
          _targetLike(
            ((expected[results.length]! as _Json)['targets']!
                as List<Object?>)[i],
            editor,
            point,
            besides,
          ),
      ],
      'zones': _zonesOf(editor, zones),
      'widgets': ?widgets?.read(
        (expected[results.length]! as _Json)['widgets']! as _Json,
      ),
      if (hasOverview)
        'overview': [
          for (final (box, color) in await overview.read())
            if (!box.isEmpty)
              [
                _format(color),
                for (final side in [box.left, box.top, box.right, box.bottom])
                  side * 2,
              ],
        ],
      'mouse': ?mouse,
      if (other != null) 'other': _describe(other, texts.last),
    });
  }

  await read();
  final system = TestSystem(tester);
  final commands = TestCommands(editor);
  final clipboard = _Clipboard();
  for (final step in steps) {
    mouse = null;
    switch (step) {
      case {'scrollTop': final num top}:
        layout.setScrollPosition(.immediate, scrollTop: top.toDouble());
      case {'scrollLeft': final num left}:
        layout.setScrollPosition(.immediate, scrollLeft: left.toDouble());
      case {'reveal': final Object place}:
        editor.viewModel.revealRange(
          'api',
          editor.viewModel.coordinatesConverter.convertModelRangeToViewRange(
            Range.fromPositions(_position(place)),
          ),
        );
      case {'insert': {'at': final Object place, 'text': final String text}}:
        model.applyEdits([
          SingleEditOperation(
            range: Range.fromPositions(_position(place)),
            text: text,
          ),
        ]);
      case {
        'remove': [
          final int startLine,
          final int startColumn,
          final int endLine,
          final int endColumn,
        ],
      }:
        model.applyEdits([
          SingleEditOperation(
            range: Range(startLine, startColumn, endLine, endColumn),
            text: '',
          ),
        ]);
      case {'select': final List<Object?> selections}:
        editor.viewModel.setSelections('api', _selections(selections));
      case {'mouse': final List<Object?> steps}:
        // A click does not go on with one of the step before: the page counts them
        // anew, as it cannot stop the time between two steps.
        editor.now += 1000;
        mouse = [
          for (final step in steps)
            await _useMouse(tester, editor, step! as _Json, besides),
        ];
      case {'inject': final List<Object?> texts}:
        model.deltaDecorations(const [], [
          for (final text in texts.cast<Map<String, Object?>>())
            ModelDeltaDecoration(
              range: .fromPositions(_position(text['at'])),
              options: ModelDecorationOptions(
                description: 'injected',
                after: InjectedTextOptions(content: text['text']! as String),
                showIfCollapsed: true,
              ),
            ),
        ]);
      case {'decorate': final List<Object?> added}:
        decorations = model.deltaDecorations(decorations, [
          for (final it in added.cast<_Json>()) _decorationOf(it),
        ]);
      case {'zones': final List<Object?> added}:
        final old = zones;
        zones = [
          for (final (i, it) in added.cast<_Json>().indexed)
            ViewZone(
              afterLineNumber: it['line']! as int,
              afterColumn: it['column'] as int?,
              height: switch (it) {
                {'lines': final num lines} => .lines(lines.toDouble()),
                _ => .pixels((it['pixels']! as num).toDouble()),
              },
              minWidth: it['minWidth'] as int? ?? 0,
              ordinal: i,
              sendsClicksToText: it['sendsClicks']! as bool,
              width: .text,
              content: i,
            ),
        ];
        editor.view.zones.changeZones((change) {
          old.forEach(change.remove);
          zones.forEach(change.add);
        });
      case {
        'overview': {
          'width': final int width,
          'height': final int height,
          'zones': final List<Object?> zones,
        },
      }:
        hasOverview = true;
        await overview.show(
          editor.editor,
          [
            for (final [
                  start as int,
                  end as int,
                  lineCount as int,
                  color as String,
                ]
                in zones.cast<List<Object?>>())
              OverviewRulerZone(start, end, lineCount, color),
          ],
          width: width.toDouble(),
          height: height.toDouble(),
        );
      case {'widgets': final _Json added}:
        widgets!.replace(added);
      case {'place': final _Json moved}:
        widgets!.move(moved);
      case {'fold': final String command}:
        editor.editor.services.commands.execute(command, editor.editor);
      case {'focus': final bool hasFocus} when widgets != null:
        await widgets.focus(hasFocus);
      case {'focus': final bool hasFocus}:
        _setFocus(editor, hasFocus);
      case {'keys': final List<Object?> keys}:
        // What is composed goes on in the next step.
        await showInput(
          tester,
          editor,
          commands: commands,
          clipboard: clipboard,
        );
        for (final key in keys.cast<_Json>()) {
          if (key case {'clipboard': final String action}) {
            if (key case {'text': final String text}) {
              clipboard.content = ClipboardContent(text: text);
            }
            await pressKey(
              tester,
              switch (action) {
                'copy' => 'KeyC',
                'cut' => 'KeyX',
                _ => 'KeyV',
              },
              const ['ctrlCmd'],
            );
            await tester.idle();
          } else if (key case {'text': final String text}) {
            if (_looksLikeHome(text, system.value)) {
              commands.type(text);
            } else {
              await system.type(text);
            }
          } else if (key case {
            'compose': final String text,
            'selected': [final int start, final int end],
          }) {
            await system.compose(
              text,
              selected: TextRange(start: start, end: end),
            );
          } else if (key case {'commit': final String text}) {
            await system.commit(text);
          } else {
            await pressKey(
              tester,
              key['code']! as String,
              (key['modifiers']! as List<Object?>).cast(),
            );
          }
          await finishPauses();
          await nextFrame();
        }
      case {'options': final _Json options}:
        editor.configuration.updateOptions(EditorOptions.fromJson(options));
      case {'other': {'scrollTop': final num top}}:
        other!.layout.setScrollPosition(.immediate, scrollTop: top.toDouble());
      case {'other': {'select': final List<Object?> selections}}:
        other!.viewModel.setSelections('api', _selections(selections));
      case {'other': {'options': final _Json options}}:
        other!.configuration.updateOptions(EditorOptions.fromJson(options));
      case {'type': {'into': final String into, 'text': final String text}}:
        TestEditor find(Object? name) => name == 'first' ? editor : other!;
        final listener = switch (step) {
          {'reply': final _Json reply} => _replyOnce(find, reply),
          _ => null,
        };
        find(into).editor.type(text);
        listener?.dispose();
    }
    await read();
    if (step case {'keys': _}) {
      final ClipboardContent(:text, :metadata) = clipboard.content;
      results.last['clipboard'] = {
        'text': text,
        'isFromEmptySelection': metadata?.isFromEmptySelection ?? false,
        'isBlock': metadata?.isBlock ?? false,
        'multicursorText': metadata?.multicursorText,
      };
    }
  }
  final font = editor.configuration.options.get(.fontInfo);
  await tester.pumpWidget(const SizedBox());
  widgets?.dispose();
  other?.dispose();
  editor.dispose();
  return {
    'width': font.typicalHalfwidthCharacterWidth,
    'fullWidth': font.typicalFullwidthCharacterWidth - font.letterSpacing,
    'isMonospace': font.isMonospace,
    'results': results,
    'besides': besides.count,
  };
}

List<Selection> _selections(List<Object?> places) => [
  for (final it in places.cast<List<Object?>>())
    if (it.cast<int>() case [
      final startLine,
      final startColumn,
      final line,
      final column,
    ])
      Selection(startLine, startColumn, line, column),
];

/// Whether the engine for Linux tells of [text] as of a Home that no command took, so that
/// the editor cannot know that it is typed, see `port/notes/input.md`: several characters
/// in front of a line that has only the same ones, or in its place.
bool _looksLikeHome(String text, TextEditingValue value) =>
    operatingSystem == .linux &&
    text.characters.length > 1 &&
    text == value.text &&
    value.selection.start == 0;

/// Does what the field for the keyboard does when it gets or loses the focus.
void _setFocus(TestEditor editor, bool hasFocus) => editor.viewModel
  ..hasFocus = hasFocus
  ..hasWidgetFocus = hasFocus;

/// Adds a text the next time that the editor tells of what [reply] names, or scrolls
/// one of them.
IDisposable _replyOnce(TestEditor Function(Object? name) find, _Json reply) {
  final CodeEditor(
    :onDidChangeContentSize,
    :onDidChangeCursor,
    :onDidChangeContent,
    :text,
  ) = find(reply['from'])
      .editor;
  var isDone = false;
  void answer(Object? _) {
    if (isDone) {
      return;
    }
    isDone = true;
    switch (reply) {
      case {'scroll': final String name, 'top': final int top}:
        find(name).layout
            .setScrollPosition(.immediate, scrollTop: top.toDouble());
      case {'line': final int line, 'text': final String added}:
        final start = Position(math.min(line, text.lineCount), 1);
        text.applyEdits([
          SingleEditOperation(range: .fromPositions(start), text: added),
        ]);
    }
  }

  return switch (reply['on']) {
    'size' => onDidChangeContentSize.listen(answer),
    'cursor' => onDidChangeCursor.listen(answer),
    _ => onDidChangeContent.listen(answer),
  };
}

/// Where the text of an editor is painted. As on a screen, a picture stays until it
/// is painted again.
class _TextPicture(final TestEditor _editor) {
  Map<double, Set<double>>? _places;

  this {
    _editor.view.textLayer.addListener(() => _places = null);
  }

  Map<double, Set<double>> get places {
    if (_places case final places?) {
      return places;
    }
    final canvas = _TextPlaces();
    _editor.view.textLayer.paint(canvas, _editor.outerSize);
    return _places = canvas.places;
  }
}

/// What is compared of the second of two editors.
_Json _describe(TestEditor editor, _TextPicture text) {
  final (:lines, seen: _, :more) = _linesOf(editor, text.places);
  return {
    'selections': _describeSelections(editor.viewModel.selections),
    'scrollTop': editor.layout.currentScrollTop,
    'scrollHeight': editor.layout.scrollHeight,
    'lines': lines,
    if (more.isNotEmpty) 'more': more,
  };
}

List<List<int>> _describeSelections(List<Selection> selections) => [
  for (final it in selections)
    [
      it.selectionStartLineNumber,
      it.selectionStartColumn,
      it.positionLineNumber,
      it.positionColumn,
    ],
];

/// The lines that are [seen], what is said of them, and where something is [painted]
/// although no line is there.
({List<_Json> lines, List<({int number, int top})> seen, List<double> more})
_linesOf(TestEditor editor, Map<double, Set<double>> painted) {
  final layout = editor.layout;
  final rows = painted.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
  final data = layout.getLinesViewportData();
  final result = <_Json>[];
  final seen = <({int number, int top})>[];
  for (final (i, offset) in data.relativeVerticalOffset.indexed) {
    final number = data.startLineNumber + i;
    final top = offset + data.bigNumbersDelta - layout.currentScrollTop;
    final line = _lineOf(editor, number, top: top, rows: rows);
    // Nobody sees the one above the view behind which a zone is seen.
    if (top + layout.getLineHeightForLineNumber(number) > 0) {
      result.add(line);
      seen.add((number: number, top: top));
    }
  }
  return (lines: result, seen: seen, more: [for (final row in rows) row.key]);
}

/// Prepares the view, and measures its lines at once.
Future<void> _render(WidgetTester tester, TestEditor editor) async {
  editor.view.render();
  if (editor.layout.getLinesViewportData()
      case PartialViewLinesViewportData(
        :final startLineNumber,
        :final endLineNumber,
      )
      when _areLong(editor, startLineNumber, endLineNumber)) {
    // The width of such lines is known later.
    await tester.pump(const Duration(milliseconds: 200));
    editor.view.render();
  }
  if (tester.any(find.byType(EditorViewport))) {
    // The widgets
    await tester.pump();
  }
}

/// The widgets of an editor, which stands somewhere in the window with them.
class _Widgets(final WidgetTester _tester, final TestEditor _editor) {
  final FocusNode _textFocus = FocusNode();
  List<ContentWidget> _content = const [];
  List<OverlayWidget> _overlay = const [];
  List<GlyphMarginWidget> _margin = const [];

  late final Offset _corner;
  late final List<Object?> _window;

  /// Puts the editor with its corner at [corner] into a window as large as that of
  /// [expected].
  Future<void> show(_Json expected, Offset corner) async {
    _corner = corner;
    _window = expected['window']! as List<Object?>;
    _tester.view
      ..devicePixelRatio = 2
      ..physicalSize = switch (_window) {
        [final num width, final num height] =>
          Size(width.toDouble(), height.toDouble()) * 2,
        _ => throw StateError('No window'),
      };
    addTearDown(_tester.view.reset);
    Widget build(Object? content) {
      final (String name, _Json size) = content! as (String, _Json);
      return SizedBox(
        key: ValueKey(name),
        width: (size['width']! as num).toDouble(),
        height: (size['height']! as num).toDouble(),
      );
    }

    final EditorLayoutInfo(:width, :height) = _editor.view.layoutInfo;
    await _tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData.fromView(_tester.view),
        child: Directionality(
          textDirection: .ltr,
          child: Overlay.wrap(
            child: EditorInput(
              editor: TestCommandEditor(_editor),
              viewModel: _editor.viewModel,
              commands: TestCommands(_editor),
              view: _editor.view,
              keyBindings: kTestKeyBindings,
              focusNode: _textFocus,
              child: Align(
                alignment: .topLeft,
                child: Padding(
                  padding: .only(left: corner.dx, top: corner.dy),
                  child: SizedBox(
                    width: width.toDouble(),
                    height: height.toDouble(),
                    child: EditorViewport(
                      view: _editor.view,
                      configuration: _editor.configuration,
                      contentWidgetBuilder: (_, widget) =>
                          build(widget.content),
                      overlayWidgetBuilder: (_, widget) =>
                          build(widget.content),
                      glyphMarginWidgetBuilder: (_, widget) =>
                          SizedBox.expand(key: ValueKey(widget.content)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> focus(bool hasFocus) async {
    if (hasFocus) {
      _textFocus.requestFocus();
    } else {
      _textFocus.unfocus();
    }
    await _tester.pump();
    // A press on the text has set it by itself.
    _setFocus(_editor, hasFocus);
  }

  void dispose() => _textFocus.dispose();

  static ContentWidgetPosition? _placeInText(_Json it) => it['at'] == null
      ? null
      : ContentWidgetPosition(
          _position(it['at']),
          secondaryPosition: it['other'] == null
              ? null
              : _position(it['other']),
          preference: switch (it['preference']) {
            [1] => .above,
            [2] => .below,
            [1, 2] => .aboveElseBelow,
            [2, 1] => .belowElseAbove,
            [1, 0] => .aboveElseExact,
            [2, 0] => .belowElseExact,
            _ => .exact,
          },
          affinity: switch (it['affinity']) {
            final int index => PositionAffinity.values[index],
            _ => null,
          },
        );

  static OverlayWidgetPlace? _placeInEditor(Object? place) => switch (place) {
    {'left': final num left, 'top': final num top} => .at(
      left: left.toDouble(),
      top: top.toDouble(),
    ),
    {'corner': final int corner} => .corner(
      OverlayCorner.values[corner],
      stackOrdinal: place['stackOrdinal'] as int?,
    ),
    _ => null,
  };

  void replace(_Json added) {
    final EditorView(:contentWidgets, :overlayWidgets, :glyphMarginWidgets) =
        _editor.view;
    _margin.forEach(glyphMarginWidgets.remove);
    _content.forEach(contentWidgets.remove);
    _overlay.forEach(overlayWidgets.remove);
    _content = [
      for (final (i, it)
          in (added['content']! as List<Object?>).cast<_Json>().indexed)
        ContentWidget(
          position: _placeInText(it),
          focusesText: it['focusesText']! as bool,
          overflowsEditor: it['overflows'] as bool? ?? false,
          content: ('content $i', it),
        ),
    ];
    _overlay = [
      for (final (i, it)
          in (added['overlay']! as List<Object?>).cast<_Json>().indexed)
        OverlayWidget(
          place: _placeInEditor(it['place']),
          minContentWidth: (it['minWidth'] as int? ?? 0).toDouble(),
          overflowsEditor: it['overflows'] as bool? ?? false,
          content: ('overlay $i', it),
        ),
    ];
    _content.forEach(contentWidgets.add);
    _overlay.forEach(overlayWidgets.add);
    _margin = [
      for (final (i, it)
          in (added['margin']! as List<Object?>).cast<_Json>().indexed)
        GlyphMarginWidget(
          lineNumber: it['line']! as int,
          endLineNumber: (it['line']! as int) + (it['lineCount']! as int) - 1,
          lane: .values[(it['lane']! as int) - 1],
          zIndex: it['zIndex']! as int,
          content: 'margin $i',
        ),
    ];
    _margin.forEach(glyphMarginWidgets.add);
  }

  void move(_Json moved) {
    for (final it in (moved['content']! as List<Object?>).cast<_Json>()) {
      _content[it['index']! as int].position = _placeInText(it);
    }
    for (final it in (moved['overlay']! as List<Object?>).cast<_Json>()) {
      _overlay[it['index']! as int].place = _placeInEditor(it['place']);
    }
  }

  /// Where those are that are shown. `Widgets.read` of page.ts does the same.
  _Json read(_Json expected) {
    List<num>? rectOf(Object? content) {
      final name = switch (content) {
        (final String name, _) => name,
        _ => content,
      };
      final finder = find.byWidgetPredicate(
        (it) => switch (it.key) {
          ValueKey(:final value) => value == name,
          _ => false,
        },
      );
      if (!_tester.any(finder)) {
        return null;
      }
      final Rect(:left, :top, :width, :height) = _tester
          .getRect(finder)
          .shift(-_corner);
      return [left, top, width, height];
    }

    return {
      'window': _window,
      'content': _like(expected['content'], [
        for (final (i, widget) in _content.indexed)
          if (rectOf(widget.content) case final place?)
            [
              i,
              switch (widget.side) {
                .exact => 0,
                .above => 1,
                .below => 2,
                null => null,
              },
              if (_editor.view.layoutInfo.contentWidth > 0) ...place,
            ],
      ]),
      'overlay': _like(expected['overlay'], [
        for (final (i, widget) in _overlay.indexed)
          if (rectOf(widget.content) case [final left, ...final others])
            [
              i,
              if (widget.place case OverlayWidgetCorner(corner: .topCenter))
                null
              else
                left,
              ...others,
            ],
      ]),
      'margin': _like(expected['margin'], [
        for (final (i, widget) in _margin.indexed)
          if (rectOf(widget.content) case final place?) [i, ...place],
      ]),
    };
  }

  /// [actual] with each number of [expected] that is as good as the same. A browser
  /// has places in parts of 1/64 pixel.
  static Object? _like(Object? expected, Object? actual) =>
      switch ((expected, actual)) {
        (final num wanted, final num got) =>
          (wanted - got).abs() < 1 / 32 ? wanted : got,
        (final List<Object?> wanted, final List<Object?> got)
            when wanted.length == got.length =>
          [for (final (i, it) in wanted.indexed) _like(it, got[i])],
        _ => actual,
      };
}

/// Lets the mouse do a step, and tells what is selected and shown then.
Future<Object> _useMouse(
  WidgetTester tester,
  TestEditor editor,
  _Json step,
  _Besides besides,
) async {
  final mouse = editor.view.mouse!;
  double number(String name) => (step[name]! as num).toDouble();
  bool isHeld(String name) => step[name] == true;
  double readX() {
    final x = number('x');
    final reach = _widthBefore(editor, x) * _inexactness;
    return reach > 0 && _isAtBorder(editor, x, number('y'), reach)
        ? x + _widthBefore(editor, x) * besides.next()
        : x;
  }

  MouseInput read() => MouseInput(
    x: readX(),
    y: number('y'),
    button: step['button'] == 1 ? .middle : .left,
    altKey: isHeld('altKey'),
    ctrlKey: isHeld('ctrlKey'),
    metaKey: isHeld('metaKey'),
    shiftKey: isHeld('shiftKey'),
  );
  final after = step['after']! as int;
  Position? menu;
  if (step['kind'] == 'frame') {
    editor.nextFrame(after);
  } else {
    editor.now += after;
    switch (step['kind']) {
      case 'down'
          when editor.view.widgetAt(Offset(number('x'), number('y'))) != null:
        // They get it before the text.
        if (_isCompared(editor, number('x'), number('y')) &&
            !(operatingSystem == .macintosh &&
                step['button'] == 0 &&
                isHeld('ctrlKey'))) {
          final gesture = await tester.startGesture(
            tester.getTopLeft(find.byType(EditorViewport)) +
                Offset(number('x'), number('y')),
            kind: .mouse,
            buttons: step['button'] == 1
                ? kMiddleMouseButton
                : kPrimaryMouseButton,
          );
          await gesture.up();
          await gesture.removePointer();
        }
      case 'down':
        if (_isCompared(editor, number('x'), number('y')) &&
            mouse.onMouseDown(read())) {
          _setFocus(editor, true);
        }
      case 'move':
        if (_isDragCompared(editor, number('x'), number('y'))) {
          mouse.onMouseMove(read());
        }
      case 'up':
        mouse.stop();
      case final String kind
          when _isCompared(editor, number('x'), number('y')) &&
              number('x') >= editor.view.layoutInfo.contentLeft &&
              // A tap on one does another thing in VS Code, see port/notes/view.md.
              editor.view.widgetAt(Offset(number('x'), number('y'))) == null:
        switch (kind) {
          case 'tap':
            if (mouse.onTap(read(), count: 1)) {
              _setFocus(editor, true);
            }
          case 'drag':
            for (final by in step['by']! as List<Object?>) {
              final [dx as num, dy as num] = by! as List<Object?>;
              editor.view.wheel.dragBy(Offset(dx.toDouble(), dy.toDouble()));
            }
          case 'hold':
            final listener = mouse.events.onContextMenu.listen(
              (event) => menu = event.target.position,
            );
            mouse.onLongPress(read());
            listener.dispose();
        }
    }
  }
  besides.stepCount++;
  await _render(tester, editor);
  return [
    [
      for (final Selection(
            :selectionStartLineNumber,
            :selectionStartColumn,
            :positionLineNumber,
            :positionColumn,
          )
          in editor.viewModel.selections)
        [
          selectionStartLineNumber,
          selectionStartColumn,
          positionLineNumber,
          positionColumn,
        ],
    ],
    editor.layout.currentScrollTop,
    editor.layout.currentScrollLeft,
    if (menu case Position(:final lineNumber, :final column))
      [lineNumber, column]
    else
      null,
  ];
}

/// How far to the right [position] is, or -1 if it is not in view.
Object _placeOf(TestEditor editor, Position position) =>
    editor.view.getOffsetForColumn(position) ?? -1;

/// How far a place in the text can be from that of Chrome, for each pixel in front
/// of it. On Linux both take a character of 12 pixels for one of 11.99998, see
/// port/notes/view.md, but not always both.
final _inexactness = Platform.isLinux ? 1e-5 : 0.0;

/// How much of a line lies in front of the mouse at [x].
double _widthBefore(TestEditor editor, num x) {
  final inText =
      x + editor.layout.currentScrollLeft - editor.view.layoutInfo.contentLeft;
  return math.max(0, inText.toDouble());
}

/// Whether the text has another place a hair to the left of [x] than to the right.
/// Above and below the editor the nearest line in view counts.
bool _isAtBorder(TestEditor editor, double x, double y, double reach) {
  final top = editor.view.layoutInfo.height - 1.0;
  (Position?, String?) at(double x) {
    final target = editor.view.getTargetAt(Offset(x, y.clamp(0.0, top)));
    return (
      target.position,
      target is TextTarget ? target.injectedText?.content : null,
    );
  }

  return at(x - reach) != at(x + reach);
}

/// What is under the mouse. Exactly in the middle of a character or at the end of a
/// line it depends on that inexactness, and [expected] counts if it is that near.
Object? _targetLike(
  Object? expected,
  TestEditor editor,
  Object? point,
  _Besides besides,
) {
  final [x as num, y as num] = point! as List<Object?>;
  final target = _targetAt(editor, x.toDouble(), y.toDouble());
  final wanted = jsonEncode(expected);
  if (jsonEncode(target) == wanted) {
    return target;
  }
  final reach = _widthBefore(editor, x) * _inexactness;
  for (final beside in [
    if (reach > 0) ...[-reach, reach],
  ]) {
    final other = _targetAt(editor, x + beside, y.toDouble());
    for (final it in [
      other,
      // The nearest place is found by whole pixels, the injected text under the
      // mouse is not.
      if ((target, other) case (
        [...final place, _, final pointer],
        [_, _, _, _, final injectedText, _],
      ))
        [...place, injectedText, pointer],
    ]) {
      if (jsonEncode(it) == wanted) {
        besides.count++;
        return it;
      }
    }
  }
  return target;
}

/// Whether both sides can tell what is under the mouse.
bool _isCompared(TestEditor editor, num x, num y) {
  final EditorLayoutInfo(
    :width,
    :height,
    :contentLeft,
    :verticalScrollbarWidth,
    :horizontalScrollbarHeight,
    minimap: EditorMinimapLayoutInfo(:minimapLeft, :minimapWidth),
  ) = editor.view.layoutInfo;
  // Whether a scrollbar is seen depends on the time, and the minimap is not ported.
  // In the margin there is never one.
  return x <
          math.min(
            width,
            math.max(contentLeft, width - verticalScrollbarWidth),
          ) &&
      y < height - horizontalScrollbarHeight &&
      !(minimapLeft <= x && x < minimapLeft + minimapWidth);
}

/// The same for a drag. Past an edge it is only asked where the mouse is to the
/// side of it: below the text VS Code looks at what is straight above the mouse.
bool _isDragCompared(TestEditor editor, num x, num y) {
  final EditorLayoutInfo(
    :width,
    :height,
    :verticalScrollbarWidth,
    :horizontalScrollbarHeight,
    minimap: EditorMinimapLayoutInfo(:minimapLeft, :minimapWidth),
  ) = editor.view.layoutInfo;
  final isOnMinimap = minimapLeft <= x && x < minimapLeft + minimapWidth;
  final isOnRightScrollbar = width - verticalScrollbarWidth <= x && x <= width;
  final isOnLowerScrollbar =
      height - horizontalScrollbarHeight <= y && y <= height;
  return !isOnLowerScrollbar &&
      !(isOnMinimap && y >= 0) &&
      !(isOnRightScrollbar && y > height);
}

/// A place of the view in the text.
List<int>? _numbersOf(TestEditor editor, Position? position) {
  if (position == null) {
    return null;
  }
  final Position(:lineNumber, :column) = editor.viewModel.coordinatesConverter
      .convertViewPositionToModelPosition(position);
  return [lineNumber, column];
}

/// Where the zones are that are in view: in the text, then beside it in the margin.
List<Object?> _zonesOf(TestEditor editor, List<ViewZone> zones) {
  final places = editor.view.zonesInView;
  return [
    for (final (i, zone) in zones.indexed)
      if (places[zone] case final Rect place?)
        [
          i,
          ...[place.left, place.top, place.width, place.height],
          ...[0, place.top, editor.view.zoneContentArea.left, place.height],
        ],
  ];
}

/// What is under the mouse, in lines and columns of the text.
/// See `isOnRuler` of `parity/view/page.ts`.
bool _isOnRuler(TestEditor editor, double x, double y) {
  final TestEditor(:view, :configuration, :viewModel) = editor;
  final EditorLayoutInfo(
    :width,
    :height,
    :contentLeft,
    :verticalScrollbarWidth,
    :horizontalScrollbarHeight,
  ) = view.layoutInfo;
  final ViewLayout(:currentScrollTop, :getWhitespaceAtVerticalOffset) =
      viewModel.viewLayout;
  return configuration.options.get(.overviewRulerLanes) > 0 &&
      contentLeft <= x &&
      width - verticalScrollbarWidth <= x &&
      x < width &&
      y < height - horizontalScrollbarHeight &&
      getWhitespaceAtVerticalOffset(currentScrollTop + y) == null &&
      !view.isOnOverlayWidget(Offset(x, y));
}

Object? _targetAt(TestEditor editor, double x, double y) {
  if (!_isCompared(editor, x, y) && !_isOnRuler(editor, x, y)) {
    return null;
  }
  final target = editor.view.getTargetAt(Offset(x, y));
  final converter = editor.viewModel.coordinatesConverter;
  final position = switch (target.position) {
    final position? => converter.convertViewPositionToModelPosition(position),
    null => null,
  };
  final range = switch (target.range) {
    final range? => converter.convertViewRangeToModelRange(range),
    null => null,
  };
  return [
    switch (target) {
      UnknownTarget() => 'unknown',
      MarginTarget(:final part) => part.name,
      TextTarget() => 'text',
      EmptyTarget() => 'empty',
      ViewZoneTarget(:final isInMargin) => isInMargin ? 'zoneMargin' : 'zone',
      ContentWidgetTarget() => 'contentWidget',
      OverlayWidgetTarget() => 'overlayWidget',
      ScrollbarTarget() => 'scrollbar',
      OutsideTarget() => '$target',
    },
    target.mouseColumn,
    if (position == null) null else [position.lineNumber, position.column],
    if (range case Range(
      :final startLineNumber,
      :final startColumn,
      :final endLineNumber,
      :final endColumn,
    ))
      [startLineNumber, startColumn, endLineNumber, endColumn]
    else
      null,
    switch (target) {
      TextTarget(:final injectedText?) => injectedText.content,
      ViewZoneTarget(:final zone) => [
        editor.view.zones[zone.id]?.content,
        _numbersOf(editor, zone.positionBefore),
        _numbersOf(editor, zone.positionAfter),
      ],
      MarginTarget(:final lane?) => lane.index + 1,
      ContentWidgetTarget(:final widget) =>
        (widget.content! as (String, _Json)).$1,
      OverlayWidgetTarget(:final widget) =>
        (widget.content! as (String, _Json)).$1,
      _ => null,
    },
    switch (editor.view.getPointerPlaceAt(Offset(x, y))) {
      .onControl => 'pointer',
      final place =>
        place.styleFor(editor.configuration.options.get(.mouseStyle))?.id ??
            'default',
    },
  ];
}

/// Whether the view measures one of these lines later: one that shows more than
/// 200 characters. A sign for a space that is part of the text counts as two.
bool _areLong(TestEditor editor, int from, int to) => [
  for (var i = from; i <= to; i++) ?editor.view.lines.getLineInput(i)?.render(),
].any((line) => line.parts.fold(0, (sum, it) => sum + it.text.length) > 200);

/// The line at [lineNumber]. Where it is comes from the first of the [rows], which
/// are what was painted and is not taken yet; nothing is painted of an empty one,
/// which should be at [top].
_Json _lineOf(
  TestEditor editor,
  int lineNumber, {
  required num top,
  required List<MapEntry<double, Set<double>>> rows,
}) {
  final height = editor.layout.getLineHeightForLineNumber(lineNumber);
  final options = editor.configuration.options;
  final EditorLayoutInfo(:contentLeft, :contentWidth) = options.get(
    .layoutInfo,
  );
  final text = _textOf(editor, lineNumber);
  final expectedLeft = contentLeft - editor.layout.currentScrollLeft;
  var place = (left: expectedLeft.toDouble(), top: top.toDouble());
  // Lanes and wide numbers can leave no room for the text, of which nothing is
  // painted then.
  final isCovered =
      contentWidth <= 0 ||
      contentLeft >= editor.configuration.environment.width;
  if (isCovered && rows.isNotEmpty) {
    return {'left': 'painted without room for it', 'text': text};
  }
  if (text != '' && !isCovered) {
    if (rows.isEmpty) {
      return {'top': null, 'height': height, 'text': text};
    }
    final MapEntry(key: baseline, value: painted) = rows.removeAt(0);
    final typesetter = LineTypesetter(
      font: options.get(.fontInfo),
      defaultStyle: const PartStyle(),
      styleOf: (_) => null,
    );
    // The pieces that end left of the view are not painted, so it is not known
    // which one was the first.
    final pieces = editor.view.lines.getLineText(lineNumber)!.lefts.toList();
    final first = painted.reduce(math.min);
    final lefts = [for (final it in pieces) first - it]
      ..sort(
        (a, b) => (a - expectedLeft).abs().compareTo((b - expectedLeft).abs()),
      );
    for (final (i, it) in pieces.indexed) {
      final left = expectedLeft + it;
      final right = i + 1 < pieces.length
          ? expectedLeft + pieces[i + 1]
          : double.infinity;
      final isInView = left < contentLeft + contentWidth && right > contentLeft;
      if (isInView && !painted.any((it) => (it - left).abs() < 0.01)) {
        return {'left': 'without the piece at $it', 'text': text};
      }
    }
    place = (
      left: lefts.first,
      top: baseline - typesetter.baselineIn(height.toDouble()),
    );
  }
  return {
    'top': _rounded(place.top),
    'left': _rounded(place.left),
    'height': height,
    'text': text,
  };
}

/// To a 100th, as the engine adds up numbers with an error. A whole number has no
/// fraction in JSON.
num _rounded(double value) {
  final rounded = (value * 100).roundToDouble() / 100;
  return rounded == rounded.roundToDouble() ? rounded.toInt() : rounded;
}

/// What is drawn of a line, without the button behind a line that is too long. A
/// tab is room without a text.
String? _textOf(TestEditor editor, int lineNumber) => editor.view.lines
    .getLineText(lineNumber)
    ?.texts
    .expand((piece) => piece)
    .join()
    .replaceAll(RegExp(r'[\s·→￫\u200c\ufffc]+'), ' ');

/// The color that is painted at a pixel as in CSS, or null for the background of
/// the editor.
typedef _ColorAt = String? Function(int x, int y, {bool isExact});

/// From `#rrggbb`.
Color _color(Object? text) =>
    Color(0xFF000000 | int.parse((text! as String).substring(1), radix: 16));

DecorationStyle _lookOf(_Json look) {
  Color? color(String name) =>
      look.containsKey(name) ? _color(look[name]) : null;
  double number(String name) => (look[name] as num? ?? 0).toDouble();
  final sides = look['sides'] as List<Object?>? ?? const [];
  DecorationLine? line(String side) => sides.contains(side)
      ? DecorationLine(color('line')!, width: number('lineWidth'))
      : null;
  return DecorationStyle(
    background: color('background'),
    left: line('left'),
    top: line('top'),
    right: line('right'),
    bottom: line('bottom'),
    hasLinesOutside: look['hasLinesOutside'] == true,
    minWidth: number('minWidth'),
    width: look.containsKey('width') ? number('width') : null,
  );
}

/// [style] without what shines through and with whole lines in place of dots, in colors
/// that nothing else has. See `opaque` of `parity/view/page.ts`.
DecorationStyle _opaque(DecorationStyle style) {
  Color opaque(Color color) => color.a == 0
      ? color
      : .from(
          alpha: 1,
          red: color.r * color.a,
          green: color.g * color.a,
          blue: color.b * color.a,
        );
  DecorationLine? line(DecorationLine? line) => switch (line) {
    DecorationLine(:final color, :final width, style: .dotted) =>
      DecorationLine(
        .from(
          alpha: 1,
          red: 1 - color.r,
          green: 1 - color.g,
          blue: 1 - color.b,
        ),
        width: width,
      ),
    DecorationLine(:final color, :final width, :final style) => DecorationLine(
      opaque(color),
      width: width,
      style: style,
    ),
    null => null,
  };
  final DecorationStyle(:background, :withoutFocus) = style;
  return DecorationStyle(
    background: background == null ? null : opaque(background),
    left: line(style.left),
    top: line(style.top),
    right: line(style.right),
    bottom: line(style.bottom),
    hasLinesOutside: style.hasLinesOutside,
    arrow: style.arrow,
    showsArrowAlways: style.showsArrowAlways,
    withoutFocus: withoutFocus == null ? null : _opaque(withoutFocus),
  );
}

Iterable<Color> _colorsOf(Iterable<DecorationStyle> looks) => [
  for (final DecorationStyle(:background, :left, :bottom) in looks)
    ...[background, left?.color, bottom?.color].nonNulls,
];

ModelDeltaDecoration _decorationOf(_Json json) {
  final [startLine, startColumn, endLine, endColumn] =
      (json['range']! as List<Object?>).cast<int>();
  return ModelDeltaDecoration(
    range: Range(startLine, startColumn, endLine, endColumn),
    options: ModelDecorationOptions(
      description: 'compared',
      lineNumberClassName: json['lineNumberClassName'] as String?,
      className: json['className']! as String,
      marginClassName: json['marginClassName'] as String?,
      linesDecorationsClassName: json['linesDecorationsClassName'] as String?,
      firstLineDecorationClassName:
          json['firstLineDecorationClassName'] as String?,
      glyphMarginClassName: json['glyphMarginClassName'] as String?,
      glyphMargin: ModelDecorationGlyphMarginOptions(
        position: .values[(json['glyphMarginLane'] as int? ?? 2) - 1],
      ),
      isWholeLine: json['isWholeLine'] == true,
      showIfCollapsed: json['showIfCollapsed'] == true,
      shouldFillLineOnLineBreak: json['shouldFillLineOnLineBreak'] == true,
      zIndex: json['zIndex'] as int? ?? 0,
      blockClassName: json['blockClassName'] as String?,
      blockIsAfterEnd: json['blockIsAfterEnd'] == true,
      blockDoesNotCollapse: json['blockDoesNotCollapse'] == true,
      blockPadding: switch (json['blockPadding']) {
        [final int top, final int right, final int bottom, final int left] => (
          top: top.toDouble(),
          right: right.toDouble(),
          bottom: bottom.toDouble(),
          left: left.toDouble(),
        ),
        _ => null,
      },
      overviewRuler: switch (json['overviewRuler']) {
        {'color': final String color, 'position': final int position} =>
          ModelDecorationOverviewRulerOptions(
            color: FixedDecorationColor(.parse(color)!),
            position: switch (position) {
              1 => .left,
              2 => .center,
              4 => .right,
              _ => .full,
            },
          ),
        _ => null,
      },
      lineHeight: (json['lineHeight'] as num?)?.toDouble(),
    ),
  );
}

/// See `decorationsOf` of `parity/view/page.ts`.
List<Object?> _decorationsOf(_Painted painted, EditorLayoutInfo info) =>
    _rowsOf(
      painted.decorationAt,
      from: info.contentLeft,
      to: info.contentLeft + info.contentWidth,
      height: info.height,
    );

List<Object?> _rowsOf(
  String? Function(int x, int y) colorAt, {
  required int from,
  required int to,
  required int height,
}) {
  final rows = <({int from, int to, List<(int, int, String)> runs})>[];
  for (var y = 0; y < height; y++) {
    final runs = <(int, int, String)>[];
    for (var x = from; x < to; x++) {
      final color = colorAt(x, y);
      if (color == null) {
        continue;
      }
      if (runs.lastOrNull case (final from, final to, final last)
          when to == x && last == color) {
        runs.last = (from, x + 1, color);
      } else {
        runs.add((x, x + 1, color));
      }
    }
    if (rows.lastOrNull case (:final from, :final to, runs: final last)
        when to == y && listEquals(last, runs)) {
      rows.last = (from: from, to: y + 1, runs: runs);
    } else if (runs.isNotEmpty) {
      rows.add((from: y, to: y + 1, runs: runs));
    }
  }
  return [
    for (final (:from, :to, :runs) in rows)
      [
        from,
        to,
        [
          for (final (start, end, color) in runs) [start, end, color],
        ],
      ],
  ];
}

/// Paints what is behind the text. At a round corner a pixel counts as what it is
/// more of, but for the colors of the decorations, which have no such corners. With
/// `isExact` it has to have the color itself.
Future<_Painted> _paintBackground(
  TestEditor editor,
  Iterable<DecorationStyle> looks,
) async {
  final IColorTheme(:getColor) = editor.theme;
  final background = getColor(kEditorBackground)!.toUi();
  final colors = [
    background,
    for (final color in const [
      kEditorSelectionBackground,
      kEditorInactiveSelection,
      kEditorLineHighlight,
      kEditorInactiveLineHighlight,
      kEditorLineHighlightBorder,
    ])
      ?getColor(color)?.toUi(),
  ];
  final recorder = PictureRecorder();
  final canvas = SignCanvas(
    Canvas(recorder),
    getColor(kEditorWhitespaces)!.toUi(),
    rulerColors: {
      ?getColor(kEditorRuler)?.toUi(),
      for (final EditorRuler(:color) in editor.configuration.options.get(
        .rulers,
      ))
        ?color?.toUi(),
    },
    guideColors: {
      for (final color in const [
        ...[kEditorIndentGuide1, kEditorActiveIndentGuide1],
        ...[kEditorIndentGuide2, kEditorActiveIndentGuide2],
        kEditorBracketPairGuideBackground1,
        kEditorBracketPairGuideActiveBackground1,
      ])
        ?getColor(color)?.toUi(),
      for (final color in const [
        kEditorBracketHighlightingForeground1,
        kEditorBracketHighlightingForeground2,
        kEditorBracketHighlightingForeground3,
      ])
        if (getColor(color) case final color?) ...[
          color.toUi(),
          color.fade(0.3).toUi(),
        ],
    },
  );
  final EditorEnvironment(:width, :height) = editor.configuration.environment;
  final size = Size(width, height);
  editor.view.backgroundLayer.paint(canvas, size);
  final picture = await TestPicture.of(recorder, size);
  final ofDecorations = {
    for (final color in _colorsOf(looks)) color.toARGB32(): _format(color),
  };
  String? decorationAt(int x, int y) =>
      ofDecorations[picture.colorAt(x, y).toARGB32()];
  double distance(Color a, Color b) =>
      (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();
  String? colorAt(int x, int y, {bool isExact = false}) {
    if (decorationAt(x, y) case final color?) {
      return color;
    }
    final pixel = picture.colorAt(x, y);
    final color = colors.reduce(
      (a, b) => distance(pixel, b) < distance(pixel, a) ? b : a,
    );
    return isExact && _format(pixel) != _format(color)
        ? 'mixed ${_format(pixel)}'
        : color == background
        ? null
        : _format(color);
  }

  return (
    colorAt: colorAt,
    decorationAt: decorationAt,
    signs: _whitespaceOf(editor, canvas),
    rulers: _rulersOf(editor, canvas),
    wraps: _wrapsOf(editor, canvas),
    guides: _guidesOf(editor, canvas),
  );
}

/// The middle of the line that has its letters on [baseline].
double _middleOfLine(TestEditor editor, double baseline) {
  final typesetter = LineTypesetter(
    font: editor.configuration.options.get(.fontInfo),
    defaultStyle: const PartStyle(),
    styleOf: (_) => null,
  );
  final data = editor.layout.getLinesViewportData();
  for (final (i, offset) in data.relativeVerticalOffset.indexed) {
    final top = (offset + data.bigNumbersDelta - editor.layout.currentScrollTop)
        .toDouble();
    final height = editor.layout.getLineHeightForLineNumber(
      data.startLineNumber + i,
    );
    if ((top + typesetter.baselineIn(height.toDouble()) - baseline).abs() <
        0.01) {
      return top + height / 2;
    }
  }
  throw StateError('No line has its letters at $baseline');
}

/// See `rulerOf` of `parity/view/page.ts`.
List<Object?>? _rulerOf(TestEditor editor) {
  final options = editor.configuration.options;
  if (options.get(.overviewRulerLanes) == 0) {
    return null;
  }
  final canvas = _BoxCanvas();
  editor.view.overviewRulerLayer.paint(canvas, editor.outerSize);
  final EditorLayoutInfo(:width, :contentWidth, :overviewRuler) = options.get(
    .layoutInfo,
  );
  final FontInfo(:pixelRatio) = options.get(.fontInfo);
  final pixelWidth = (overviewRuler.width * pixelRatio).toInt();
  final pixelHeight = (overviewRuler.height * pixelRatio).toInt();
  // The two lines of the border lie half beside the canvas in VS Code.
  final borderColor = options.get(.overviewRulerBorder)
      ? editor.theme.getColor(kEditorOverviewRulerBorder)
      : null;
  final half = borderColor?.fade(0.5).toUi();
  final border = [
    if (half != null) ...[
      (Rect.fromLTWH(0, 0, 1, pixelHeight.toDouble()), half),
      (Rect.fromLTWH(1, 0, pixelWidth - 1, 1), half),
    ],
  ];
  final count = canvas.boxes.length - border.length;
  final hasBorder = listEquals(canvas.boxes.sublist(count), border);
  return [
    // With less than no room for the text the browser has it at a wrong place.
    if (contentWidth >= 0)
      width - overviewRuler.right - overviewRuler.width
    else
      null,
    overviewRuler.top,
    pixelWidth,
    pixelHeight,
    [
      for (final (box, color) in canvas.boxes.take(
        hasBorder ? count : canvas.boxes.length,
      ))
        [_format(color), box.left, box.top, box.width, box.height],
      if (borderColor != null && hasBorder)
        [_format(borderColor.toUi()), 'border'],
    ],
  ];
}

/// Keeps the boxes in the pixels of the canvas, wherever that is.
class _BoxCanvas() extends TextCanvas {
  final List<(Rect, Color)> boxes = [];

  @override
  void translate(double dx, double dy) {}

  @override
  void scale(double sx, [double? sy]) {}

  @override
  void drawRect(Rect rect, Paint paint) => boxes.add((rect, paint.color));
}

/// See `rulersOf` of `parity/view/page.ts`.
List<Object?> _rulersOf(TestEditor editor, SignCanvas canvas) {
  final EditorLayoutInfo(:contentLeft, :contentWidth) = editor
      .configuration
      .options
      .get(.layoutInfo);
  return [
    for (final (Rect(:left, :top, :bottom), color) in canvas.rulers)
      if (left >= contentLeft && left < contentLeft + contentWidth)
        [left, top, bottom, _format(color)],
  ];
}

/// See `wrapsOf` of `parity/view/page.ts`.
List<Object?> _wrapsOf(TestEditor editor, SignCanvas canvas) {
  final EditorLayoutInfo(:contentLeft, :contentWidth, :height) = editor
      .configuration
      .options
      .get(.layoutInfo);
  final texts = textsOf(editor.view.wordWrapIndicator.texts);
  double round(double value) => (value * 10).roundToDouble() / 10;
  final signs = [
    for (final (paragraph, offset) in canvas.paragraphs)
      if (texts.containsKey(paragraph))
        (
          left: round(offset.dx + paragraph.getBoxesForRange(0, 1).first.left),
          middle: round(
            _middleOfLine(editor, offset.dy + paragraph.paintedBaseline),
          ),
        ),
  ];
  return [
    for (final (:left, :middle) in signs)
      if (left >= contentLeft &&
          left < contentLeft + contentWidth &&
          middle > 0 &&
          middle < height)
        [left, middle],
  ];
}

/// The boxes around whole lines, as `_decorationsOf` has those behind the text.
/// With less than no room the browser gives them a wrong width.
Future<List<Object?>?> _blocksOf(
  TestEditor editor,
  Iterable<DecorationStyle> looks,
) async {
  final EditorLayoutInfo(:contentWidth, :verticalScrollbarWidth, :height) =
      editor.configuration.options.get(.layoutInfo);
  if (contentWidth < verticalScrollbarWidth) {
    return null;
  }
  // Without the scrollbars, which are in the same layer.
  final picture = await editor.drawPart(editor.view.blockDecorations);
  final colors = {
    for (final color in _colorsOf(looks)) color.toARGB32(): _format(color),
  };
  return _rowsOf(
    (x, y) => switch (picture.colorAt(x, y)) {
      Color(a: 0) => null,
      final color => colors[color.toARGB32()] ?? 'mixed ${_format(color)}',
    },
    from: 0,
    to: picture.width,
    height: height,
  );
}

/// The guides in view, each with its box and color. See `guidesOf` of
/// `parity/view/page.ts`.
List<Object?> _guidesOf(TestEditor editor, SignCanvas canvas) {
  final EditorLayoutInfo(:contentLeft, :contentWidth, :height) = editor
      .configuration
      .options
      .get(.layoutInfo);
  final view = Rect.fromLTWH(
    contentLeft.toDouble(),
    0,
    contentWidth.toDouble(),
    height.toDouble(),
  );
  // One box can go through several lines, and VS Code has one for each.
  final data = editor.layout.getLinesViewportData();
  final tops = [
    for (final offset in data.relativeVerticalOffset)
      offset.toDouble() + data.bigNumbersDelta - editor.layout.currentScrollTop,
  ];
  final boxes = [
    for (final (box, color) in canvas.guides)
      for (final top in [
        box.top,
        for (final top in tops)
          if (box.top < top && top < box.bottom) top,
      ])
        if ([
              for (final other in tops)
                if (top < other && other < box.bottom) other,
              box.bottom,
            ].first
            case final bottom)
          (Rect.fromLTRB(box.left, top, box.right, bottom), color),
  ];
  final guides = [
    for (final (box, color) in boxes)
      if (box.intersect(view)
          case Rect(:final left, :final top, :final right, :final bottom)
          when left < right && top < bottom)
        (places: [left, top, right, bottom], color: _format(color)),
  ];
  int compare(List<double> a, List<double> b) {
    for (final (i, value) in a.indexed) {
      if (value != b[i]) {
        return value.compareTo(b[i]);
      }
    }
    return 0;
  }

  guides.sort(
    (a, b) => switch (compare(a.places, b.places)) {
      0 => a.color.compareTo(b.color),
      final order => order,
    },
  );
  return [
    for (final (:places, :color) in guides) [...places, color],
  ];
}

/// The signs for spaces and tabs whose middle is in view. `whitespaceOf` of
/// `parity/view/page.ts` does the same.
List<Object?> _whitespaceOf(TestEditor editor, SignCanvas canvas) {
  final options = editor.configuration.options;
  final spaceWidth = options.get(.fontInfo).spaceWidth;
  final EditorLayoutInfo(:contentLeft, :contentWidth, :height) = options.get(
    .layoutInfo,
  );
  double round(double value) => (value * 10).roundToDouble() / 10;
  // A label does not tell its color.
  final color = _format(canvas.color);
  final texts = textsOf(editor.view.whitespace.texts);
  final found = [
    for (final it in canvas.dots)
      (
        '.',
        it.translate(-spaceWidth / 2, 0),
        _format(canvas.dotPaints.first.color),
      ),
    for (final it in canvas.arrows) ('>', it, color),
    if (canvas.paragraphs.isNotEmpty)
      for (final (paragraph, offset) in canvas.paragraphs)
        if (texts[paragraph] case final text?)
          (
            // Which arrow it is depends on the fonts of the machine.
            text.replaceAll('\u{FFEB}', '\u{2192}'),
            Offset(
              offset.dx + paragraph.getBoxesForRange(0, 1).first.left,
              _middleOfLine(editor, offset.dy + paragraph.paintedBaseline),
            ),
            color,
          ),
  ];
  final inView = [
    for (final (sign, Offset(:dx, :dy), color) in found)
      if ((round(dx), round(dy)) case (final x, final y)
          when x + spaceWidth / 2 > contentLeft &&
              x + spaceWidth / 2 < contentLeft + contentWidth &&
              y > 0 &&
              y < height)
        (sign, x: x, y: y, color: color),
  ]..sort((a, b) => a.y != b.y ? a.y.compareTo(b.y) : a.x.compareTo(b.x));
  return [
    for (final (sign, :x, :y, :color) in inView) [sign, x, y, color],
  ];
}

/// What the layer of the margin paints: the numbers with their places and colors,
/// what is behind them, and the signs beside them. See `numbersOf` of `parity/view/page.ts`.
Future<_Json> _marginOf(
  TestEditor editor,
  Color? numberBackground,
  Iterable<DecorationStyle> looks,
) async {
  final EditorView(:marginLayer, :lineNumbers, :glyphMargin) = editor.view;
  final options = editor.configuration.options;
  final EditorLayoutInfo(:contentLeft, :height) = options.get(.layoutInfo);
  final EditorEnvironment(width: fullWidth, height: fullHeight) =
      editor.configuration.environment;
  final size = Size(fullWidth, fullHeight);

  final texts = textsOf(lineNumbers.texts);
  final canvas = _ArrowCanvas();
  marginLayer.paint(canvas, size);
  final typesetter = LineTypesetter(
    font: options.get(.fontInfo),
    defaultStyle: const PartStyle(),
    styleOf: (_) => null,
  );
  final lineTops = [
    for (final offset
        in editor.layout.getLinesViewportData().relativeVerticalOffset)
      offset +
          editor.layout.getLinesViewportData().bigNumbersDelta -
          editor.layout.currentScrollTop,
  ];
  final startLineNumber = editor.layout.getLinesViewportData().startLineNumber;
  final numbers = <Object?>[];
  for (final (paragraph, offset) in canvas.paragraphs) {
    final baseline = offset.dy + paragraph.paintedBaseline;
    // The line in which it stands by its baseline
    final line = lineTops.lastIndexWhere((top) => top <= baseline);
    final lineHeight = editor.layout.getLineHeightForLineNumber(
      startLineNumber + math.max(line, 0),
    );
    if (line >= 0 && lineTops[line] + lineHeight <= 0) {
      continue;
    }
    final start = paragraph
        .getBoxesForRange(0, 1)
        .map((box) => box.left)
        .fold(double.infinity, math.min);
    numbers.add([
      texts[paragraph],
      _rounded(offset.dx + start),
      _rounded(baseline - typesetter.baselineIn(lineHeight.toDouble())),
      await _colorOf(paragraph),
    ]);
  }

  final IColorTheme(:getColor) = editor.theme;
  final colors = {
    for (final color in [
      for (final id in const [
        kEditorGutter,
        kEditorLineHighlight,
        kEditorInactiveLineHighlight,
        kEditorLineHighlightBorder,
      ])
        getColor(id)?.toUi(),
      numberBackground,
      ..._colorsOf(looks),
    ])
      if (color != null && color != getColor(kEditorBackground)?.toUi())
        color.toARGB32(): _format(color),
  };
  final recorder = PictureRecorder();
  final behindNumbers = _ArrowCanvas(Canvas(recorder));
  marginLayer.paint(behindNumbers, size);
  glyphMargin.paint(behindNumbers, size);
  final picture = await TestPicture.of(recorder, size);
  String? colorAt(int x, int y) {
    final color = picture.colorAt(x, y);
    return color.a == 0
        ? null
        : colors[color.toARGB32()] ??
              (color == getColor(kEditorBackground)?.toUi()
                  ? null
                  : 'mixed ${_format(color)}');
  }

  return {
    'numbers': numbers,
    'arrows': [
      for (final (:isCollapsed, :middle, :size, :color) in canvas.arrows)
        // Not those of a line above or below the view, see `lines`.
        if (_rounded(middle.dy + size / 2) > 0 &&
            _rounded(middle.dy - size / 2) < height)
          [
            isCollapsed,
            _rounded(middle.dx),
            _rounded(middle.dy),
            _rounded(size),
            _format(color),
          ],
    ],
    'margin': _rowsOf(
      colorAt,
      from: 0,
      // Its lanes can make it wider than the editor.
      to: math.min(contentLeft, picture.width),
      height: height,
    ),
  };
}

/// Keeps the arrows that fold lines, which are the only lines with open ends in the margin.
class _ArrowCanvas([super._canvas]) extends TextCanvas {
  /// The middle and the size are those of the square in which the arrow is.
  final List<({bool isCollapsed, Offset middle, double size, Color color})>
  arrows = [];

  @override
  void drawPath(Path path, Paint paint) {
    if (paint.style != .stroke) return super.drawPath(path, paint);
    // In sixteenths of its size it is 9.2 long and 4.5 high. It begins at 6.4 if it
    // points to the right, and at 5.45 if it points down.
    final Rect(:topLeft, :width, :height, :center) = path.getBounds();
    final isCollapsed = height > width;
    final unit = math.max(width, height) / 9.2;
    arrows.add((
      isCollapsed: isCollapsed,
      middle: isCollapsed
          ? Offset(topLeft.dx + 1.6 * unit, center.dy)
          : Offset(center.dx, topLeft.dy + 2.55 * unit),
      size: 16 * unit,
      color: paint.color,
    ));
  }
}

/// Where the dots behind a line are that stand for folded ones, with the room beside them:
/// the top of the line, and the pixels in whose middle the mouse is on them.
List<Object?> _dotsOf(TestEditor editor) {
  final EditorLayoutInfo(:contentLeft, :contentWidth) = editor
      .configuration
      .options
      .get(.layoutInfo);
  final data = editor.layout.getLinesViewportData();
  return [
    for (final (i, offset) in data.relativeVerticalOffset.indexed)
      if ([
            for (var x = 0; x < contentWidth; x++)
              if (editor.view.lines.hasPlaceholderAt(
                data.startLineNumber + i,
                x + 0.5 + editor.layout.currentScrollLeft,
              ))
                x,
          ]
          case [final first, ...] && [..., final last])
        [
          offset + data.bigNumbersDelta - editor.layout.currentScrollTop,
          contentLeft + first,
          contentLeft + last + 1,
        ],
  ];
}

/// The color of a text, which one of its pixels has when it is large enough.
Future<String> _colorOf(Paragraph paragraph) async {
  const scale = 8.0;
  final recorder = PictureRecorder();
  Canvas(recorder)
    ..scale(scale)
    ..drawParagraph(paragraph, .zero);
  final size = Size(paragraph.maxIntrinsicWidth, paragraph.height) * scale;
  final picture = await TestPicture.of(recorder, size);
  for (var y = 0; y < picture.height; y++) {
    if (!picture.isRowEmpty(y)) {
      for (var x = 0; x < picture.width; x++) {
        final color = picture.colorAt(x, y);
        if (color.a == 1) {
          return _format(color);
        }
      }
    }
  }
  return 'none';
}

/// See `cursorsOf` of `parity/view/page.ts`.
Future<List<Object?>> _cursorsOf(TestEditor editor) async {
  final EditorEnvironment(:pixelRatio) = editor.configuration.environment;
  final picture = await editor.drawLayer(
    editor.view.cursorLayer,
    scale: pixelRatio,
  );
  final rows = <({int from, int to, List<Object?> runs})>[];
  for (var y = 0; y < picture.height; y++) {
    final runs = <(int, int, String)>[];
    if (!picture.isRowEmpty(y)) {
      for (var x = 0; x < picture.width; x++) {
        final color = picture.colorAt(x, y);
        if (color.a == 0) {
          continue;
        }
        final text = _format(color);
        if (runs.lastOrNull case (final from, final to, final last)
            when to == x && last == text) {
          runs.last = (from, x + 1, text);
        } else {
          runs.add((x, x + 1, text));
        }
      }
    }
    if (rows.lastOrNull case (:final from, :final to, runs: final last)
        when to == y && listEquals(last, runs)) {
      rows.last = (from: from, to: y + 1, runs: runs);
    } else if (runs.isNotEmpty) {
      rows.add((from: y, to: y + 1, runs: runs));
    }
  }
  return [
    for (final (:from, :to, :runs) in rows)
      [
        from,
        to,
        [
          for (final (start, end, color) in runs.cast<(int, int, String)>())
            [start, end, color],
        ],
      ],
  ];
}

/// As a browser writes a color.
String _format(Color color) {
  int part(double value) => (value * 255).round();
  final rgb = '${part(color.r)}, ${part(color.g)}, ${part(color.b)}';
  // A browser has as many digits as tell the 256 values apart.
  final a = double.parse(color.a.toStringAsFixed(2));
  return color.a == 1
      ? 'rgb($rgb)'
      : part(a) == part(color.a)
      ? 'rgba($rgb, $a)'
      : 'rgba($rgb, ${double.parse(color.a.toStringAsFixed(3))})';
}

/// What is painted behind the text, and what of it are decorations.
typedef _Painted = ({
  _ColorAt colorAt,
  String? Function(int x, int y) decorationAt,
  List<Object?> signs,
  List<Object?> rulers,
  List<Object?> wraps,
  List<Object?> guides,
});

/// See `backgroundsOf` of `parity/view/page.ts`.
Object? _backgroundsOf(
  _ColorAt colorAt, {
  required int top,
  required int lineHeight,
  required bool isFirst,
  required bool isLast,
  required EditorLayoutInfo info,
}) {
  final EditorLayoutInfo(:contentLeft, :contentWidth, :height) = info;
  final bottom = top + lineHeight;
  // `~/` rounds towards 0.
  final middle = ((top + bottom) / 2).floor();
  if (middle < 0 || middle >= height) {
    return null;
  }
  final runs = <({String? color, int start, int end})>[];
  for (var x = contentLeft; x < contentLeft + contentWidth; x++) {
    final color = colorAt(x, middle, isExact: true);
    if (runs.lastOrNull case (color: final last, :final start, end: _)
        when last == color) {
      runs.last = (color: color, start: start, end: x + 1);
    } else {
      runs.add((color: color, start: x, end: x + 1));
    }
  }
  Object? describe(int i) {
    final (:color, :start, :end) = runs[i];
    if (color == null) {
      return [end, null];
    }
    final hasTop = !isFirst && top >= 0;
    final hasBottom = !isLast && bottom <= height;
    int reach(int x, int last) {
      var y = middle;
      final step = (last - y).sign;
      while (y != last && colorAt(x, y + step) == color) {
        y += step;
      }
      return y;
    }

    final (first, last) = (math.max(top, 0), math.min(bottom, height) - 1);
    final x = (start + end) ~/ 2;
    // Two selections can meet there, with their corners. This place is in none then.
    // Further away it could be in the corner at the end of a narrow one.
    final beside = math.min(x + 3, end - 1);
    final from = math.min(
      reach(x, first),
      hasTop ? middle : reach(beside, first),
    );
    final to = math.max(
      reach(x, last),
      hasBottom ? middle : reach(beside, last),
    );
    List<Object?> cornersAt(int y) => [
      if (i > 0 && runs[i - 1].color == null)
        [colorAt(start, y) == color, colorAt(start - 1, y) == color]
      else
        null,
      if (i + 1 < runs.length && runs[i + 1].color == null)
        [colorAt(end - 1, y) == color, colorAt(end, y) == color]
      else
        null,
    ];
    // The middle of so narrow a piece lies in its corners.
    final isNarrow = end - start < 6;
    return [
      ...[end, color],
      if (hasTop || !isNarrow) from else null,
      if (hasBottom || !isNarrow) to else null,
      if (hasTop) cornersAt(from) else null,
      if (hasBottom) cornersAt(to) else null,
    ];
  }

  return [for (var i = 0; i < runs.length; i++) describe(i)];
}

Position _position(Object? place) {
  final [line as int, column as int] = place! as List<Object?>;
  return Position(line, column);
}

/// A canvas that only notes where the text of the lines is painted: for each
/// baseline the places on the left.
class _TextPlaces() implements Canvas {
  final Map<double, Set<double>> places = {};
  final List<Offset> _saved = [];
  Offset _origin = .zero;

  @override
  void save() => _saved.add(_origin);

  @override
  void restore() => _origin = _saved.removeLast();

  @override
  void translate(double dx, double dy) => _origin += Offset(dx, dy);

  @override
  void drawPicture(Picture picture) => _add(_origin.dx);

  @override
  void drawParagraph(Paragraph paragraph, Offset offset) {
    // The button behind a line that is too long is put where it is by its offset.
    if ((offset.dy + paragraph.paintedBaseline).abs() < 1e-6) {
      // The engine puts half of the space between letters before the first.
      final start = paragraph
          .getBoxesForRange(0, 1 << 30)
          .map((box) => box.left)
          .fold(double.infinity, math.min);
      _add(_origin.dx + offset.dx + (start.isFinite ? start : 0));
    }
  }

  void _add(double left) => places.putIfAbsent(_origin.dy, () => {}).add(left);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
