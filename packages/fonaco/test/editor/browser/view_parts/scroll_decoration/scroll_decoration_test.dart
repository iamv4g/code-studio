@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/scroll_decoration/scroll_decoration.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  late ScrollDecoration shadow;
  tearDown(() {
    shadow.dispose();
    editor.dispose();
  });

  void create({EditorMinimapOptions minimap = const EditorMinimapOptions()}) {
    editor = TestEditor(
      List.filled(100, '').join('\n'),
      options: EditorOptions(minimap: minimap),
      hasOnlyLines: true,
    );
    shadow = ScrollDecoration(editor.context)..onDidRender();
  }

  void scrollTo(double top) =>
      editor.layout.setScrollPosition(.immediate, scrollTop: top);

  /// Whether the shadow wants to be painted since the last time.
  bool hasChanged() {
    final result = shadow.shouldRender;
    shadow.onDidRender();
    return result;
  }

  group('ScrollDecoration', () {
    test('is there as long as there are lines above', () async {
      create();
      expect(await editor.drawPart(shadow).then((it) => it.inkIn(_kAll)), null);

      scrollTo(1);
      expect(hasChanged(), isTrue);
      final picture = await editor.drawPart(shadow);
      expect(picture.inkIn(_kAll)!.bottom, 6);

      scrollTo(2);
      expect(hasChanged(), isFalse);
      scrollTo(0);
      expect(hasChanged(), isTrue);
      expect(await editor.drawPart(shadow).then((it) => it.inkIn(_kAll)), null);
    });

    test('is there at once in a view of a text that was scrolled', () {
      create();
      scrollTo(1);
      final other = ScrollDecoration(editor.context);
      addTearDown(other.dispose);
      expect(other.isShown, isTrue);
    });

    test('becomes weaker from the top', () async {
      create();
      scrollTo(1);
      final picture = await editor.drawPart(shadow);
      expect(
        [for (var y = 0; y < 6; y++) picture.colorAt(100, y).a],
        [
          for (final strength in [0.435, 0.311, 0.206, 0.125, 0.07, 0.036])
            closeTo(strength, 0.01),
        ],
      );
    });

    test('reaches over the scrollbar only without a minimap', () async {
      const right = 400.0;
      for (final (minimap, end) in const [
        (EditorMinimapOptions(enabled: false), right),
        (EditorMinimapOptions(side: .left), right),
        (EditorMinimapOptions(), right - 14),
      ]) {
        create(minimap: minimap);
        scrollTo(1);
        final ink = (await editor.drawPart(shadow)).inkIn(_kAll)!;
        expect((ink.left, ink.right), (0, end));
      }
    });

    test(
      'is painted again for another size or theme, and for nothing else',
      () {
        create();
        editor.configuration.updateOptions(
          EditorOptions(lineNumbersMinChars: 9),
        );
        expect(hasChanged(), isTrue);
        editor.configuration.updateOptions(
          EditorOptions(renderWhitespace: .all),
        );
        expect(hasChanged(), isFalse);
        editor.changeTheme(.light);
        expect(hasChanged(), isTrue);
        editor.viewModel.setSelections('api', const [Selection(2, 1, 2, 1)]);
        expect(hasChanged(), isFalse);
      },
    );

    test('goes and comes with its option', () async {
      create();
      scrollTo(1);
      hasChanged();
      for (final useShadows in [false, true]) {
        editor.configuration.updateOptions(
          EditorOptions(
            scrollbar: EditorScrollbarOptions(useShadows: useShadows),
          ),
        );
        expect(hasChanged(), isTrue);
        expect(shadow.isShown, useShadows);
      }
    });
  });
}

const _kAll = Rect.fromLTWH(0, 0, 400, 240);
