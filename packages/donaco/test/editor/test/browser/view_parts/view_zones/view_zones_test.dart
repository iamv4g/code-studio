import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/view_parts/view_zones/view_zones.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../../platform/theme/test/common/test_theme_service.dart';
import '../../test_code_editor.dart';

/// Counts how often the options are read, once for each zone that is placed.
class _CountingConfiguration(final IEditorConfiguration _configuration)
    implements IEditorConfiguration {
  int count = 0;

  @override
  ComputedEditorOptions get options {
    count++;
    return _configuration.options;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// An editor with zones between its lines.
class _Zones(final TestCodeEditor editor) {
  late final _configuration = _CountingConfiguration(editor.configuration);
  late final ViewZones zones = ViewZones(
    ViewContext(_configuration, TestColorTheme(), editor.viewModel),
  );

  /// The lines of the view with the heights of the zones between them.
  List<Object> get picture {
    final viewModel = editor.viewModel;
    final whitespaces = viewModel.viewLayout.whitespaces;
    return [
      for (var line = 0; line <= viewModel.lineCount; line++) ...[
        if (line > 0) viewModel.getLineContent(line),
        for (final it in whitespaces)
          if (it.afterLineNumber == line) it.height,
      ],
    ];
  }

  ViewZone add(ViewZone zone) {
    zones.changeZones((change) => change.add(zone));
    return zone;
  }

  void edit(Range range, String text) => editor.executeEdits('test', [
    SingleEditOperation(range: range, text: text),
  ]);

  /// How many zones are placed by [action].
  int countPlaced(void Function() action) {
    final before = _configuration.count;
    action();
    return _configuration.count - before;
  }

  /// How many events of zones [action] makes.
  int countEvents(void Function() action) {
    final events = editor.viewModel.viewEvents;
    final before = events.length;
    action();
    return events.skip(before).whereType<ViewZonesChangedEvent>().length;
  }
}

void _withZones(
  String text,
  void Function(_Zones zones) callback, {
  EditorOptions? options,
}) => withTestCodeEditor(text, options: options, (editor) {
  final zones = _Zones(editor);
  try {
    callback(zones);
  } finally {
    zones.zones.dispose();
  }
});

/// Wraps lines after five characters.
final _wrapped = EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 5);

void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  group('a zone', () {
    test('has what is not given in the usual way', () {
      _withZones('one\ntwo', (it) {
        final zone = ViewZone(afterLineNumber: 1);
        expect((zone.width, zone.keepsWidget), (ViewZoneWidth.view, false));
        expect(
          (zone.ordinal, zone.minWidth, zone.isHidden, zone.afterColumn),
          (10000, 0, false, null),
        );
        expect(
          (zone.sendsClicksToText, zone.showsInHiddenArea),
          (false, false),
        );
        it.add(zone);
        expect(it.picture, ['one', 19, 'two']);
      });
    });

    test(
      'is known by its room to the editor that it is in, and to no other',
      () {
        _withZones('one', (it) {
          _withZones('one', (other) {
            final zone = ViewZone(afterLineNumber: 1);
            expect(it.zones.idOf(zone), isNull);
            it.add(zone);
            other.add(ViewZone(afterLineNumber: 1));
            final id = it.zones.idOf(zone);
            expect(id, it.editor.viewModel.viewLayout.whitespaces.single.id);
            expect(it.zones[id!], same(zone));
            expect(other.zones.idOf(zone), isNull);
            it.zones.changeZones((change) => change.remove(zone));
            expect(it.zones.idOf(zone), isNull);
          });
        });
      },
    );

    test('stands behind its line, or in front of the first one', () {
      _withZones('one\ntwo\nthree', (it) {
        it
          ..add(ViewZone(afterLineNumber: 0, height: const .pixels(3)))
          ..add(ViewZone(afterLineNumber: 2, height: const .pixels(20)));
        expect(it.picture, [3, 'one', 'two', 20, 'three']);
        // Behind the last one if there are not that many
        it.add(ViewZone(afterLineNumber: 99, height: const .pixels(7)));
        expect(it.picture, [3, 'one', 'two', 20, 'three', 7]);
      });
    });

    test('is as high as one line, or as many as it says', () {
      _withZones('one', (it) {
        final lineHeight = it.editor.configuration.options
            .get(.lineHeight)
            .toInt();
        it
          ..add(ViewZone(afterLineNumber: 1))
          ..add(ViewZone(afterLineNumber: 1, height: const .lines(2.5)));
        expect(it.picture, ['one', lineHeight, (2.5 * lineHeight).toInt()]);
        it.editor.configuration.lineHeight = 40;
        expect(it.picture, ['one', 40, 100]);
      });
    });

    test('makes the text as wide as it needs', () {
      _withZones('one', (it) {
        final layout = it.editor.viewModel.viewLayout;
        final zone = it.add(ViewZone(afterLineNumber: 1, minWidth: 5000));
        expect(layout.scrollWidth, 5000);
        it.zones.changeZones((change) => change.update(zone, minWidth: 6000));
        expect(layout.scrollWidth, 6000);
        it.zones.changeZones((change) => change.update(zone, minWidth: 0));
        expect(layout.scrollWidth, lessThan(5000));
      });
    });

    test('of a column stands in the line where that is shown', () {
      _withZones('abcdefghijklm\nnext', options: _wrapped, (it) {
        expect(it.picture, ['abcde', 'fghij', 'klm', 'next']);
        for (final (column, affinity, height) in const [
          (3, null, 1),
          (6, PositionAffinity.left, 2),
          (6, PositionAffinity.right, 3),
          (12, null, 4),
          (null, null, 5),
        ]) {
          it.add(
            ViewZone(
              afterLineNumber: 1,
              afterColumn: column,
              affinity: affinity,
              height: .pixels(height.toDouble()),
            ),
          );
        }
        expect(it.picture, ['abcde', 1, 2, 'fghij', 3, 'klm', 4, 5, 'next']);
      });
    });

    test('comes in the order of the ordinal, then of the column', () {
      _withZones('abcdef', (it) {
        for (final (column, ordinal, height) in const [
          (null, null, 1.0),
          (4, null, 2.0),
          (2, null, 3.0),
          (null, 3, 4.0),
          (null, 20000, 5.0),
        ]) {
          it.add(
            ViewZone(
              afterLineNumber: 1,
              afterColumn: column,
              ordinal: ordinal,
              height: .pixels(height),
            ),
          );
        }
        expect(it.picture, ['abcdef', 3, 4, 2, 1, 5]);
      });
    });

    test('goes with its line when that is folded away, unless it stays', () {
      _withZones('one\ntwo\nthree\nfour', (it) {
        final hidden = it.add(
          ViewZone(afterLineNumber: 2, height: const .pixels(20)),
        );
        final kept = it.add(
          ViewZone(
            afterLineNumber: 2,
            height: const .pixels(30),
            showsInHiddenArea: true,
          ),
        );
        it.editor.viewModel.setHiddenAreas(const [Range(2, 1, 3, 1)]);
        expect(it.picture, ['one', 0, 30, 'four']);
        expect([hidden.isHidden, kept.isHidden], [true, false]);
        it.editor.viewModel.setHiddenAreas(const []);
        expect(it.picture, ['one', 'two', 20, 30, 'three', 'four']);
        expect(hidden.isHidden, isFalse);

        it.editor.viewModel.setHiddenAreas(const [Range(2, 1, 3, 1)]);
        expect(hidden.isHidden, isTrue);
        it.zones.changeZones((change) => change.remove(hidden));
        expect(hidden.isHidden, isFalse, reason: 'it is in no text');
      });
    });
  });

  group('a change of the zones', () {
    test('is one event, and none if there is nothing to do', () {
      _withZones('one\ntwo', (it) {
        final first = ViewZone(afterLineNumber: 1);
        late final ViewZone second;
        expect(
          it.countEvents(() {
            final hasChanged = it.zones.changeZones((change) {
              change.add(first);
              second = change.add(ViewZone(afterLineNumber: 2));
              change.remove(first);
              change.update(second, height: const .pixels(5));
            });
            expect(hasChanged, isTrue);
          }),
          1,
        );
        expect(it.picture, ['one', 'two', 5]);
        expect(
          it.countEvents(() {
            // Those that are not in the editor
            final hasChanged = it.zones.changeZones(
              (change) => change
                ..remove(first)
                ..update(first, minWidth: 5)
                ..move(first, afterLineNumber: 2),
            );
            expect(hasChanged, isFalse);
          }),
          0,
        );
        expect(first.afterLineNumber, 1);
        expect(first.minWidth, 0);
      });
    });

    test('can give a zone another place, height and order', () {
      _withZones('one\ntwo', (it) {
        final zone = it.add(
          ViewZone(afterLineNumber: 1, height: const .pixels(1)),
        );
        it.add(ViewZone(afterLineNumber: 1, height: const .pixels(2)));
        void change(void Function(IViewZoneChanges change) callback) =>
            it.zones.changeZones(callback);

        change((it) => it.update(zone, ordinal: 20000));
        expect(it.picture, ['one', 2, 1, 'two']);
        change((it) => it.update(zone, height: const .pixels(9)));
        expect(it.picture, ['one', 2, 9, 'two']);
        change((it) => it.move(zone, afterLineNumber: 2));
        expect(it.picture, ['one', 2, 'two', 9]);
        change((it) => it.move(zone, afterLineNumber: 0));
        expect(it.picture, [9, 'one', 2, 'two']);
        expect(zone.ordinal, 20000);
      });
    });

    test('gives a zone the order of its new column', () {
      _withZones('abcdef', (it) {
        final zone = it.add(
          ViewZone(
            afterLineNumber: 1,
            afterColumn: 2,
            height: const .pixels(1),
          ),
        );
        it.add(
          ViewZone(
            afterLineNumber: 1,
            afterColumn: 4,
            height: const .pixels(2),
          ),
        );
        expect(it.picture, ['abcdef', 1, 2]);
        it.zones.changeZones(
          (change) => change.move(zone, afterLineNumber: 1, afterColumn: 5),
        );
        expect(it.picture, ['abcdef', 2, 1]);
      });
    });

    test('changes the order also together with other changes', () {
      _withZones('one', (it) {
        final [first, second] = [
          for (final height in const [1.0, 2.0])
            it.add(ViewZone(afterLineNumber: 1, height: .pixels(height))),
        ];
        it.zones.changeZones(
          (change) => change
            ..update(first, ordinal: 20000, minWidth: 5000)
            ..update(second, height: const .pixels(3)),
        );
        expect(it.picture, ['one', 3, 1]);
        expect(it.editor.viewModel.viewLayout.scrollWidth, 5000);
      });
    });

    test('that fails is reported, and what it did before holds', () {
      _withZones('one', (it) {
        final zone = ViewZone(afterLineNumber: 1, height: const .pixels(4));
        late final IViewZoneChanges kept;
        final errors = expectReportedErrors();
        final hasChanged = it.zones.changeZones((change) {
          kept = change;
          change.add(zone);
          // The same one again
          change.add(zone);
        });
        expect(hasChanged, isTrue);
        expect(it.picture, ['one', 4]);

        for (final action in [
          () => kept.add(ViewZone(afterLineNumber: 1)),
          () => kept.remove(zone),
          () => kept.move(zone, afterLineNumber: 0),
          () => kept.update(zone),
        ]) {
          expect(action, throwsStateError, reason: 'after the callback');
        }
        expect(it.picture, ['one', 4]);
        expect(errors, [isA<StateError>()]);
      });
    });

    test('can put a zone back that was taken away, where it was', () {
      _withZones('one\ntwo', (it) {
        final zone = it.add(
          ViewZone(afterLineNumber: 1, height: const .pixels(4)),
        );
        it.edit(const Range(1, 1, 1, 1), 'new\n');
        it.zones.changeZones((change) => change.remove(zone));
        expect(it.picture, ['new', 'one', 'two']);
        expect(zone.afterLineNumber, 2);
        // It does not follow the text meanwhile.
        it.edit(const Range(1, 1, 2, 1), '');
        expect(zone.afterLineNumber, 2);
        it.add(zone);
        expect(it.picture, ['one', 'two', 4]);
      });
      _withZones('a', options: _wrapped, (it) {
        final zone = it.add(
          ViewZone(afterLineNumber: 1, height: const .pixels(4)),
        );
        it.zones.changeZones((change) => change.remove(zone));
        it.edit(const Range(1, 2, 1, 2), 'bcdefg');
        it.add(zone);
        expect(it.picture, ['abcde', 'fg', 4], reason: 'the new end');
      });
    });
  });

  group('follows its text', () {
    void check(
      String name,
      String text,
      ViewZone zone,
      Range range,
      String newText,
      List<Object> expected, {
      EditorOptions? options,
    }) => test(name, () {
      _withZones(text, options: options, (it) {
        it
          ..add(zone)
          ..edit(range, newText);
        expect(it.picture, expected);
        // Nor does it jump when all zones are placed anew.
        it.editor.configuration.lineHeight = 40;
        expect(it.picture, expected);
      });
    });

    ViewZone behind(int line, [int? column]) => ViewZone(
      afterLineNumber: line,
      afterColumn: column,
      height: const .pixels(9),
    );

    check(
      'when a line comes above it',
      'one\ntwo\nthree',
      behind(2),
      const Range(1, 4, 1, 4),
      '\nnew',
      ['one', 'new', 'two', 9, 'three'],
    );
    check(
      'when its line is pushed down',
      'one\ntwo\nthree',
      behind(2),
      const Range(2, 1, 2, 1),
      '\n',
      ['one', '', 'two', 9, 'three'],
    );
    check(
      'when its line is parted',
      'one\ntwo\nthree',
      behind(2),
      const Range(2, 2, 2, 2),
      '\n',
      ['one', 't', 'wo', 9, 'three'],
    );
    check(
      'and stays with it when a line comes behind it',
      'one\ntwo\nthree',
      behind(2),
      const Range(2, 4, 2, 4),
      '\n',
      ['one', 'two', 9, '', 'three'],
    );
    check(
      'and goes to the line above when its own is deleted',
      'one\ntwo\nthree',
      behind(2),
      const Range(1, 4, 2, 4),
      '',
      ['one', 9, 'three'],
    );
    check(
      'and goes behind a line that takes the next one in',
      'one\ntwo\nthree',
      behind(2),
      const Range(2, 4, 3, 1),
      '',
      ['one', 'twothree', 9],
    );
    check(
      'and stays in front of the first line',
      'one\ntwo',
      behind(0),
      const Range(1, 1, 1, 1),
      'new\n',
      [9, 'new', 'one', 'two'],
    );
    check(
      'also by its column',
      'abcdefgh\nnext',
      behind(1, 3),
      const Range(1, 1, 1, 1),
      '12345',
      ['12345', 'abcde', 9, 'fgh', 'next'],
      options: _wrapped,
    );
    check(
      'when a new line above and the wrapping of its own come together',
      'one\nabcdefgh\nnext',
      behind(2),
      const Range(1, 4, 2, 1),
      '\n12345',
      ['one', '12345', 'abcde', 'fgh', 9, 'next'],
      options: _wrapped,
    );

    check(
      'by the number when its lines are replaced',
      '1\n2\n3\n4',
      behind(2),
      const Range(1, 1, 3, 1),
      'one\ntwo\n',
      ['one', 'two', 9, '3', '4'],
    );
    check(
      'and does not leave the lines that were replaced',
      '1\n2\n3\n4\n5',
      behind(3),
      const Range(1, 1, 4, 2),
      'one\ntwo',
      ['one', 'two', 9, '5'],
    );
    check(
      'and does not pass over the next line when its own is deleted',
      '1\n2\n3\n4',
      behind(2),
      const Range(2, 1, 3, 1),
      '',
      ['1', 9, '3', '4'],
    );
    check(
      'nor when fewer lines take the place of its own',
      '1\n2\n3\n4',
      behind(2),
      const Range(1, 1, 3, 1),
      'x\n',
      ['x', 9, '3', '4'],
    );
    check(
      'and does not go in front of the text with the first line',
      '1\n2\n3',
      behind(1),
      const Range(1, 1, 2, 1),
      '',
      ['2', 9, '3'],
    );
    check(
      'by its column to the end of the line above when its own is deleted',
      '1\nabcdefgh\n3',
      behind(2, 3),
      const Range(2, 1, 3, 1),
      '',
      ['1', 9, '3'],
      options: _wrapped,
    );
    check(
      'by its column to the start of what was deleted in its line',
      'abcdefghijklmnopqrst',
      behind(1, 9),
      const Range(1, 3, 1, 10),
      '',
      ['abjkl', 9, 'mnopq', 'rst'],
      options: _wrapped,
    );
    check(
      'by its column to the end of the shorter text in place of its own',
      'abcdefghijklmnopqrst',
      behind(1, 13),
      const Range(1, 1, 1, 16),
      'xyz',
      ['xyzpq', 9, 'rst'],
      options: _wrapped,
    );
    check(
      'by its column in a line whose start is deleted',
      '1\nabcdefgh\n3',
      behind(2, 3),
      const Range(2, 1, 2, 4),
      '',
      ['1', 'defgh', 9, '3'],
      options: _wrapped,
    );

    test('through many changes at once', () {
      _withZones('1\n2\n3\n4\n5\n6\n7', (it) {
        final zones = [
          for (var line = 1; line <= 7; line++)
            it.add(
              ViewZone(afterLineNumber: line, height: .pixels(line * 10.0)),
            ),
        ];
        it.editor.executeEdits('test', const [
          SingleEditOperation(range: Range(1, 1, 1, 1), text: 'a\nb\n'),
          SingleEditOperation(range: Range(3, 1, 4, 1), text: ''),
          SingleEditOperation(range: Range(5, 2, 5, 2), text: '\nc'),
          SingleEditOperation(range: Range(7, 1, 7, 2), text: 'd'),
        ]);
        expect(it.picture, [
          ...['a', 'b', '1', 10, '2', 20, 30, '4', 40],
          ...['5', 50, 'c', '6', 60, 'd', 70],
        ]);
        expect(
          [for (final zone in zones) zone.afterLineNumber],
          [3, 4, 4, 5, 6, 8, 9],
        );
      });
    });

    test('and takes the order of its column with it', () {
      _withZones('abcdefgh', (it) {
        final first = it.add(
          ViewZone(
            afterLineNumber: 1,
            afterColumn: 4,
            height: const .pixels(4),
          ),
        );
        it.edit(const Range(1, 1, 1, 1), '0123456789');
        expect((first.afterColumn, first.ordinal), (14, 14));
        final second = it.add(
          ViewZone(
            afterLineNumber: 1,
            afterColumn: 8,
            height: const .pixels(8),
          ),
        );
        expect(it.picture, ['0123456789abcdefgh', 8, 4]);
        // Behind the first one now.
        it.edit(const Range(1, 9, 1, 9), 'x' * 9);
        expect([second.ordinal, first.ordinal], [8, 23]);
        it.zones.changeZones(
          (change) => change.update(first, height: const .pixels(5)),
        );
        expect(it.picture.skip(1), [8, 5]);
      });
    });

    test('also when it is changed while the zones are', () {
      _withZones('one\ntwo', (it) {
        final zone = ViewZone(afterLineNumber: 2, height: const .pixels(9));
        final other = it.add(
          ViewZone(afterLineNumber: 1, height: const .pixels(4)),
        );
        it.zones.changeZones((change) {
          change
            ..add(zone)
            ..update(other, height: const .pixels(5));
          it.edit(const Range(1, 1, 1, 1), 'new\n');
        });
        expect(it.picture, ['new', 'one', 5, 'two', 9]);
        it.edit(const Range(1, 1, 1, 1), 'more\n');
        expect(it.picture, ['more', 'new', 'one', 5, 'two', 9]);
      });
    });

    check(
      'by its column also when its line has as many parts as before',
      'abcdef\nnext',
      behind(1, 4),
      const Range(1, 1, 1, 1),
      'xxx',
      ['xxxab', 'cdef', 9, 'next'],
      options: _wrapped,
    );

    test('by its column when a text that is only shown moves it', () {
      _withZones('abcdef\nnext', options: _wrapped, (it) {
        it.add(behind(1, 4));
        expect(it.picture, ['abcde', 9, 'f', 'next']);
        it.editor.model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(1, 1, 1, 1),
            options: ModelDecorationOptions(
              description: 'test',
              showIfCollapsed: true,
              after: const InjectedTextOptions(content: '123'),
            ),
          ),
        ]);
        expect(it.picture, ['123ab', 'cdef', 9, 'next']);
      });
    });

    test('also while it is typed behind its end', () {
      _withZones('one\ntwo\nthree', (it) {
        final zone = it.add(behind(1));
        for (final (column, text) in const [(4, 'a'), (5, 'b'), (6, '\n')]) {
          it.edit(Range(1, column, 1, column), text);
        }
        expect(it.picture, ['oneab', 9, '', 'two', 'three']);
        // From there on it is the end of the line again.
        it.edit(const Range(1, 5, 1, 5), '\n');
        expect(it.picture, ['onea', 'b', 9, '', 'two', 'three']);
        expect(zone.afterLineNumber, 2);
      });
    });

    test('and says where it is', () {
      _withZones('one\ntwo', (it) {
        final zone = it.add(behind(2, 3));
        it.edit(const Range(2, 1, 2, 1), 'new\nab');
        expect((zone.afterLineNumber, zone.afterColumn), (3, 5));
        expect(it.add(behind(1)).afterColumn, isNull);
      });
    });

    test('and keeps its number when all of the text is new', () {
      _withZones('one\ntwo\nthree\nfour', (it) {
        it.add(behind(3));
        it.editor.model.setValue('1\n2\n3\n4\n5');
        expect(it.picture, ['1', '2', '3', 9, '4', '5']);
        it.edit(const Range(1, 1, 1, 1), 'new\n');
        expect(it.picture, ['new', '1', '2', '3', 9, '4', '5']);
        it.editor.model.setValue('1');
        expect(it.picture, ['1', 9]);
        // It keeps only a number that there is.
        it.editor.model.setValue('1\n2\n3');
        expect(it.picture, ['1', 9, '2', '3']);
      });
      _withZones('a\nb', options: _wrapped, (it) {
        it
          ..add(behind(2))
          ..editor.model.setValue('a\nabcdefg');
        expect(it.picture, ['a', 'abcde', 'fg', 9], reason: 'the new end');
      });
    });

    test('also when its line is folded away', () {
      _withZones('one\ntwo\nthree\nfour', (it) {
        it
          ..add(
            ViewZone(
              afterLineNumber: 3,
              height: const .pixels(9),
              showsInHiddenArea: true,
            ),
          )
          ..editor.viewModel.setHiddenAreas(const [Range(3, 1, 3, 1)]);
        expect(it.picture, ['one', 'two', 9, 'four']);
        it.edit(const Range(2, 2, 2, 2), '\n');
        expect(it.picture, ['one', 't', 'wo', 9, 'four']);
      });
    });
  });

  test('zones cost nothing while a line is typed', () {
    _withZones('one\ntwo', (it) {
      it.add(ViewZone(afterLineNumber: 1));
      expect(it.countEvents(() => it.edit(const Range(1, 1, 1, 1), 'x')), 0);
      // The room has moved along by itself.
      expect(it.countEvents(() => it.edit(const Range(2, 4, 2, 4), '\n')), 0);
      expect(it.countEvents(() => it.edit(const Range(1, 5, 1, 5), '\n')), 0);
    });
  });

  test('only the zones at a change are placed again', () {
    _withZones([for (var i = 1; i <= 1000; i++) '$i'].join('\n'), (it) {
      late final ViewZone some;
      final added = it.countPlaced(
        () => it.zones.changeZones((change) {
          for (var line = 0; line <= 1000; line++) {
            final zone = change.add(ViewZone(afterLineNumber: line));
            if (line == 700) {
              some = zone;
            }
          }
        }),
      );
      expect(added, 1001);
      int edit(Range range, String text) =>
          it.countPlaced(() => it.edit(range, text));

      // The one in front of the line, and the one behind it, which is placed twice
      // when the line itself has changed in the view
      expect(edit(const Range(500, 1, 500, 1), 'x'), 3);
      expect(edit(const Range(500, 1, 500, 1), '\n'), 2);
      expect(edit(const Range(500, 1, 501, 1), ''), 3);
      expect(
        it.countPlaced(
          () => it.editor.executeEdits('test', const [
            SingleEditOperation(range: Range(100, 1, 100, 1), text: 'x'),
            SingleEditOperation(range: Range(200, 1, 200, 1), text: '\n'),
            SingleEditOperation(range: Range(300, 1, 300, 1), text: 'x'),
          ]),
        ),
        3 + 2 + 3,
      );
      expect(some.afterLineNumber, 701);
      expect(
        it.countPlaced(
          () => it.zones.changeZones(
            (change) => change.update(some, height: const .pixels(9)),
          ),
        ),
        1,
      );
      // Nothing of the text has changed.
      expect(it.countPlaced(() => it.editor.model.setEol(.crlf)), 0);
    });
  });

  test('lines can be folded while the zones are changed', () {
    _withZones('1\n2\n3\n4\n5', (it) {
      final old = it.add(
        ViewZone(afterLineNumber: 4, height: const .pixels(4)),
      );
      it.zones.changeZones((change) {
        change
          ..update(old, height: const .pixels(5))
          ..add(ViewZone(afterLineNumber: 5, height: const .pixels(9)));
        it.editor.viewModel.setHiddenAreas(const [Range(2, 1, 3, 1)]);
      });
      expect(it.picture, ['1', '4', 5, '5', 9]);
      // The next change has nothing to do with it.
      expect(it.countPlaced(() => it.zones.changeZones((_) {})), 0);
    });
  });

  test('rooms that belong to somebody else stay as they are', () {
    _withZones('one\ntwo\nthree', (it) {
      it.editor.viewModel.changeWhitespace(
        (accessor) =>
            accessor.insertWhitespace(1, ordinal: 0, height: 7, minWidth: 0),
      );
      it
        ..add(ViewZone(afterLineNumber: 2, height: const .pixels(9)))
        ..edit(const Range(1, 1, 1, 1), 'x')
        ..edit(const Range(1, 1, 2, 4), '');
      it.editor.configuration.lineHeight = 40;
      expect(it.picture, ['', 7, 9, 'three']);
    });
  });

  group('zones that are thrown away', () {
    test('leave no room and do not follow the text any more', () {
      withTestCodeEditor('one\ntwo', (editor) {
        final it = _Zones(editor);
        editor.viewModel.changeWhitespace(
          (accessor) =>
              accessor.insertWhitespace(2, ordinal: 0, height: 5, minWidth: 0),
        );
        final zone = it.add(ViewZone(afterLineNumber: 1));
        it.add(ViewZone(afterLineNumber: 0));
        editor.viewModel.setHiddenAreas(const [Range(2, 1, 2, 1)]);
        expect(zone.isHidden, true);
        expect(it.countEvents(it.zones.dispose), 1);
        expect(zone.isHidden, false);
        editor.viewModel.setHiddenAreas(const []);
        expect(it.picture, ['one', 'two', 5], reason: 'only that of others');
        it.edit(const Range(1, 1, 1, 1), 'new\n');
        expect(zone.afterLineNumber, 1);
      });
    });

    test('make place for those of another view', () {
      withTestCodeEditor('one\ntwo', (editor) {
        final first = _Zones(editor);
        final zone = ViewZone(afterLineNumber: 1, height: const .pixels(4));
        first
          ..add(zone)
          ..add(ViewZone(afterLineNumber: 2, height: const .pixels(6)));
        final second = _Zones(editor)
          ..add(ViewZone(afterLineNumber: 1, height: const .pixels(8)));
        expect(second.picture, ['one', 4, 8, 'two', 6]);
        first.zones.dispose();
        expect(second.picture, ['one', 8, 'two']);
        second.add(zone);
        expect(second.picture, ['one', 8, 4, 'two']);
        second.zones.dispose();
        expect(second.picture, ['one', 'two']);
      });
    });

    test('inside of a callback leave none of what it adds', () {
      withTestCodeEditor('one\ntwo', (editor) {
        final it = _Zones(editor)..add(ViewZone(afterLineNumber: 1));
        final before = ViewZone(afterLineNumber: 1);
        final after = ViewZone(afterLineNumber: 2);
        it.zones.changeZones((change) {
          change.add(before);
          it.zones
            ..changeZones((_) {})
            ..dispose()
            ..changeZones((_) {});
          change.add(after);
        });
        expect(it.picture, ['one', 'two']);
        final other = _Zones(editor)
          ..add(before)
          ..add(after);
        expect(other.picture, ['one', 19, 'two', 19]);
        other.zones.dispose();
      });
    });
  });
}
