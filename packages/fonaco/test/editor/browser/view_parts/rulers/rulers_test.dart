@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

/// The width of a character in [TestEditor].
const _kCell = 12;

const _kRed = Color(0xFFFF0000);
const _kBlue = Color(0xFF0000FF);

// Upstream has no tests of its rulers.
void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  var paints = 0;

  /// As on the screen, they stay until their layer asks for others.
  final pictures = <double, TestPicture>{};

  void create({
    List<EditorRuler> rulers = const [],
    String text = 'text',
    double pixelRatio = 1,
  }) {
    final own = editor = TestEditor(
      text,
      pixelRatio: pixelRatio,
      options: EditorOptions(
        rulers: rulers,
        renderLineHighlight: .none,
        minimap: const EditorMinimapOptions(enabled: false),
      ),
    );
    addTearDown(own.dispose);
    own.changeTheme(.dark, colors: {'editorRuler.foreground': '#ff0000'});
    own.view.render();
    own.view.backgroundLayer.addListener(() {
      paints++;
      pictures.clear();
    });
    pictures.clear();
    paints = 0;
  }

  /// The pixels from the start of the text that are red or blue, in each row.
  Future<Map<int, Color>> draw({double scale = 1}) async {
    editor.view.render();
    final picture = pictures[scale] ??= await editor.drawLayer(
      editor.view.backgroundLayer,
      scale: scale,
    );
    final EditorLayoutInfo(:contentLeft) = editor.configuration.options.get(
      .layoutInfo,
    );
    final start = (contentLeft * scale).round();
    Map<int, Color> row(int y) => {
      for (var x = 0; x < picture.width; x++)
        if (picture.colorAt(x, y) case final color
            when color == _kRed || color == _kBlue)
          x - start: color,
    };
    final first = row(0);
    for (final y in [picture.height ~/ 2, picture.height - 1]) {
      expect(row(y), first);
    }
    return first;
  }

  test('stand behind their columns, from the top to the bottom', () async {
    create(
      rulers: [
        const EditorRuler(3),
        EditorRuler(10, color: EditorColor.fromHex('#0000ff')),
      ],
    );
    expect(await draw(), {3 * _kCell: _kRed, 10 * _kCell: _kBlue});
  });

  test('are one pixel wide on a screen with more of them', () async {
    create(rulers: const [EditorRuler(3)], pixelRatio: 2);
    expect(await draw(scale: 2), {6 * _kCell: _kRed, 6 * _kCell + 1: _kRed});
  });

  test('go with the text to the side, and not into the margin', () async {
    create(rulers: const [EditorRuler(3), EditorRuler(10)], text: 'x' * 100);
    expect(await draw(), {3 * _kCell: _kRed, 10 * _kCell: _kRed});
    editor.layout.setScrollPosition(.immediate, scrollLeft: 5.0 * _kCell);
    expect(await draw(), {5 * _kCell: _kRed});
  });

  test('come, change and go with the option', () async {
    create();
    expect(await draw(), isEmpty);
    void set(List<EditorRuler> rulers) =>
        editor.configuration.updateOptions(EditorOptions(rulers: rulers));
    paints = 0;
    set(const [EditorRuler(3)]);
    expect(await draw(), {3 * _kCell: _kRed});
    set(const [EditorRuler(4)]);
    expect(await draw(), {4 * _kCell: _kRed});
    expect(paints, 2);
    set(const [EditorRuler(4)]);
    editor.view.render();
    expect(paints, 2);
    set(const []);
    expect(await draw(), isEmpty);
    expect(paints, 3);
  });

  test('take the color of a new theme', () async {
    create(rulers: const [EditorRuler(3)]);
    expect(await draw(), {3 * _kCell: _kRed});
    editor.changeTheme(.dark, colors: {'editorRuler.foreground': '#0000ff'});
    expect(await draw(), {3 * _kCell: _kBlue});
  });
}
