import 'package:donaco/src/base/common/platform.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/config/editor_zoom.dart';
import 'package:donaco/src/editor/common/config/font_info.dart';
import 'package:test/test.dart';

import '../test_font_info.dart';

void main() {
  tearDown(() {
    editorZoom.level = 0;
    operatingSystem = .linux;
  });

  BareFontInfo create({
    EditorOptions? options,
    double pixelRatio = 1,
    bool ignoreEditorZoom = false,
  }) => BareFontInfo.fromOptions(
    (options ?? EditorOptions()).validate(),
    pixelRatio: pixelRatio,
    ignoreEditorZoom: ignoreEditorZoom,
  );

  test('the font of the options', () {
    expect(
      create(
        options: EditorOptions(
          fontFamily: 'Fira Code',
          fontWeight: '300',
          fontSize: 20,
          fontLigatures: .on,
          fontVariations: const EditorFontVariations("'wdth' 80"),
          lineHeight: 31,
          letterSpacing: 0.5,
        ),
        pixelRatio: 2,
      ),
      BareFontInfo(
        pixelRatio: 2,
        fontFamily: 'Fira Code',
        fontWeight: '300',
        fontSize: 20,
        fontFeatureSettings: EditorFontLigatures.on.settings,
        fontVariationSettings: "'wdth' 80",
        lineHeight: 31,
        letterSpacing: 0.5,
      ),
    );
  });

  test('the height of a line', () {
    int read(double lineHeight, double fontSize) => create(
      options: EditorOptions(lineHeight: lineHeight, fontSize: fontSize),
    ).lineHeight;

    for (final (lineHeight, fontSize, expected) in <(double, double, int)>[
      (0, 14, 19),
      (0, 10, 14),
      (0, 6, 8),
      // Times the size of the font
      (1.5, 14, 21),
      (7.9, 10, 79),
      (0.1, 14, 8),
      // In pixels
      (8, 14, 8),
      (20.4, 14, 20),
      (20.5, 14, 21),
    ]) {
      expect(read(lineHeight, fontSize), expected);
    }
    operatingSystem = .macintosh;
    expect(read(0, 12), 18);
    operatingSystem = .windows;
    expect(read(0, 14), 19);
  });

  test('the zoom of the editors', () {
    final options = EditorOptions(fontSize: 14, lineHeight: 19);
    editorZoom.level = 1;
    expect(create(options: options).fontSize, closeTo(15.4, 1e-9));
    // Not rounded up
    expect(create(options: options).lineHeight, 20);
    // Also if nothing is said about it
    expect(
      BareFontInfo.fromOptions(options.validate(), pixelRatio: 1).fontSize,
      closeTo(15.4, 1e-9),
    );
    final font = create(options: options, ignoreEditorZoom: true);
    expect((font.fontSize, font.lineHeight), (14, 19));
    editorZoom.level = -5;
    expect(create(options: options).fontSize, 7);
    expect(create(options: options).lineHeight, 9);
  });

  test('the axis of a variable font for its weight', () {
    (String, String) read(String weight, EditorFontVariations variations) {
      final font = create(
        options: EditorOptions(fontWeight: weight, fontVariations: variations),
      );
      return (font.fontWeight, font.fontVariationSettings);
    }

    expect(read('300', .translate), ('normal', "'wght' 300"));
    expect(read('normal', .translate), ('normal', 'normal'));
    expect(read('bold', .translate), ('bold', 'normal'));
    expect(read('300', .off), ('300', 'normal'));
  });

  test('the names of the fonts to look for', () {
    for (final (family, expected) in <(String, List<String>)>[
      ('Menlo', ['Menlo']),
      (
        '''Fira Code , "JetBrains, Mono", 'It is "x"',,monospace''',
        ['Fira Code', 'JetBrains, Mono', 'It is "x"', 'monospace'],
      ),
      ('', []),
      (' , ""', []),
    ]) {
      expect(
        create(options: EditorOptions(fontFamily: family)).fontFamilies,
        // Each once, in this order.
        [
          ...{...expected, 'Droid Sans Mono', 'monospace'},
        ],
        reason: family,
      );
    }
    operatingSystem = .macintosh;
    expect(create().fontFamilies, [
      'Menlo',
      'Monaco',
      'Courier New',
      'monospace',
    ]);
  });

  test('a font that is written into a file and read again', () {
    final font = createTestFontInfo();
    expect(font.isTrusted, true);
    final json = font.toJson();
    expect(json['version'], 2);
    final read = FontInfo.fromJson(json)!;
    expect(read.isTrusted, false);
    expect(read.toBare(), font.toBare());
    expect(
      read,
      FontInfo.measured(
        font.toBare(),
        isMonospace: font.isMonospace,
        typicalHalfwidthCharacterWidth: font.typicalHalfwidthCharacterWidth,
        typicalFullwidthCharacterWidth: font.typicalFullwidthCharacterWidth,
        canUseHalfwidthRightwardsArrow: font.canUseHalfwidthRightwardsArrow,
        spaceWidth: font.spaceWidth,
        middotWidth: font.middotWidth,
        wsmiddotWidth: font.wsmiddotWidth,
        maxDigitWidth: font.maxDigitWidth,
        isTrusted: false,
      ),
    );
    expect(FontInfo.fromJson({...json, 'version': 1}), isNull);
    for (final name in json.keys) {
      expect(FontInfo.fromJson({...json}..remove(name)), isNull, reason: name);
    }
  });

  test('a font that has to be measured again', () {
    final font = createTestFontInfo();
    // As small as a font can be drawn
    final small = FontInfo.measured(
      font.toBare(),
      isMonospace: false,
      typicalHalfwidthCharacterWidth: 0.5,
      typicalFullwidthCharacterWidth: 6,
      canUseHalfwidthRightwardsArrow: true,
      spaceWidth: 0.25,
      middotWidth: 0.125,
      wsmiddotWidth: 0,
      maxDigitWidth: 0.75,
      isTrusted: true,
    );
    List<double> widthsOf(FontInfo font) => [
      font.typicalHalfwidthCharacterWidth,
      font.typicalFullwidthCharacterWidth,
      font.spaceWidth,
      font.middotWidth,
      font.wsmiddotWidth,
      font.maxDigitWidth,
    ];
    expect(small.untrusted().isTrusted, false);
    expect(widthsOf(small.untrusted()), widthsOf(small));
    expect(widthsOf(small.untrusted(minimumWidth: 5)), [5, 6, 5, 5, 5, 5]);
  });
}
