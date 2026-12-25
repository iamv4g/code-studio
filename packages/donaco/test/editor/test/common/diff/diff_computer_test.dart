// Upstream: src/vs/editor/test/common/diff/diffComputer.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/uint.dart';
import 'package:donaco/src/editor/common/diff/legacy_lines_diff_computer.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../test_text_model.dart';

void main() {
  group('Editor Diff - DiffComputer', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    // ---- insertions

    test('one inserted line below', () {
      final original = ['line'];
      final modified = ['line', 'new line'];
      final expected = [_lineInsertion(2, 2, 1)];
      _assertDiff(original, modified, expected);
    });

    test('two inserted lines below', () {
      final original = ['line'];
      final modified = ['line', 'new line', 'another new line'];
      final expected = [_lineInsertion(2, 3, 1)];
      _assertDiff(original, modified, expected);
    });

    test('one inserted line above', () {
      final original = ['line'];
      final modified = ['new line', 'line'];
      final expected = [_lineInsertion(1, 1, 0)];
      _assertDiff(original, modified, expected);
    });

    test('two inserted lines above', () {
      final original = ['line'];
      final modified = ['new line', 'another new line', 'line'];
      final expected = [_lineInsertion(1, 2, 0)];
      _assertDiff(original, modified, expected);
    });

    test('one inserted line in middle', () {
      final original = ['line1', 'line2', 'line3', 'line4'];
      final modified = ['line1', 'line2', 'new line', 'line3', 'line4'];
      final expected = [_lineInsertion(3, 3, 2)];
      _assertDiff(original, modified, expected);
    });

    test('two inserted lines in middle', () {
      final original = ['line1', 'line2', 'line3', 'line4'];
      final modified = [
        'line1',
        'line2',
        'new line',
        'another new line',
        'line3',
        'line4',
      ];
      final expected = [_lineInsertion(3, 4, 2)];
      _assertDiff(original, modified, expected);
    });

    test('two inserted lines in middle interrupted', () {
      final original = ['line1', 'line2', 'line3', 'line4'];
      final modified = [
        'line1',
        'line2',
        'new line',
        'line3',
        'another new line',
        'line4',
      ];
      final expected = [_lineInsertion(3, 3, 2), _lineInsertion(5, 5, 3)];
      _assertDiff(original, modified, expected);
    });

    // ---- deletions

    test('one deleted line below', () {
      final original = ['line', 'new line'];
      final modified = ['line'];
      final expected = [_lineDeletion(2, 2, 1)];
      _assertDiff(original, modified, expected);
    });

    test('two deleted lines below', () {
      final original = ['line', 'new line', 'another new line'];
      final modified = ['line'];
      final expected = [_lineDeletion(2, 3, 1)];
      _assertDiff(original, modified, expected);
    });

    test('one deleted lines above', () {
      final original = ['new line', 'line'];
      final modified = ['line'];
      final expected = [_lineDeletion(1, 1, 0)];
      _assertDiff(original, modified, expected);
    });

    test('two deleted lines above', () {
      final original = ['new line', 'another new line', 'line'];
      final modified = ['line'];
      final expected = [_lineDeletion(1, 2, 0)];
      _assertDiff(original, modified, expected);
    });

    test('one deleted line in middle', () {
      final original = ['line1', 'line2', 'new line', 'line3', 'line4'];
      final modified = ['line1', 'line2', 'line3', 'line4'];
      final expected = [_lineDeletion(3, 3, 2)];
      _assertDiff(original, modified, expected);
    });

    test('two deleted lines in middle', () {
      final original = [
        'line1',
        'line2',
        'new line',
        'another new line',
        'line3',
        'line4',
      ];
      final modified = ['line1', 'line2', 'line3', 'line4'];
      final expected = [_lineDeletion(3, 4, 2)];
      _assertDiff(original, modified, expected);
    });

    test('two deleted lines in middle interrupted', () {
      final original = [
        'line1',
        'line2',
        'new line',
        'line3',
        'another new line',
        'line4',
      ];
      final modified = ['line1', 'line2', 'line3', 'line4'];
      final expected = [_lineDeletion(3, 3, 2), _lineDeletion(5, 5, 3)];
      _assertDiff(original, modified, expected);
    });

    // ---- changes

    test('one line changed: chars inserted at the end', () {
      final original = ['line'];
      final modified = ['line changed'];
      final expected = [
        _lineChange(1, 1, 1, 1, [_charChange(1, 5, 1, 5, 1, 5, 1, 13)]),
      ];
      _assertDiff(original, modified, expected);
    });

    test('one line changed: chars inserted at the beginning', () {
      final original = ['line'];
      final modified = ['my line'];
      final expected = [
        _lineChange(1, 1, 1, 1, [_charChange(1, 1, 1, 1, 1, 1, 1, 4)]),
      ];
      _assertDiff(original, modified, expected);
    });

    test('one line changed: chars inserted in the middle', () {
      final original = ['abba'];
      final modified = ['abzzba'];
      final expected = [
        _lineChange(1, 1, 1, 1, [_charChange(1, 3, 1, 3, 1, 3, 1, 5)]),
      ];
      _assertDiff(original, modified, expected);
    });

    test('one line changed: chars inserted in the middle (two spots)', () {
      final original = ['abba'];
      final modified = ['abzzbzza'];
      final expected = [
        _lineChange(1, 1, 1, 1, [
          _charChange(1, 3, 1, 3, 1, 3, 1, 5),
          _charChange(1, 4, 1, 4, 1, 6, 1, 8),
        ]),
      ];
      _assertDiff(original, modified, expected);
    });

    test('one line changed: chars deleted 1', () {
      final original = ['abcdefg'];
      final modified = ['abcfg'];
      final expected = [
        _lineChange(1, 1, 1, 1, [_charChange(1, 4, 1, 6, 1, 4, 1, 4)]),
      ];
      _assertDiff(original, modified, expected);
    });

    test('one line changed: chars deleted 2', () {
      final original = ['abcdefg'];
      final modified = ['acfg'];
      final expected = [
        _lineChange(1, 1, 1, 1, [
          _charChange(1, 2, 1, 3, 1, 2, 1, 2),
          _charChange(1, 4, 1, 6, 1, 3, 1, 3),
        ]),
      ];
      _assertDiff(original, modified, expected);
    });

    test('two lines changed 1', () {
      final original = ['abcd', 'efgh'];
      final modified = ['abcz'];
      final expected = [
        _lineChange(1, 2, 1, 1, [_charChange(1, 4, 2, 5, 1, 4, 1, 5)]),
      ];
      _assertDiff(original, modified, expected);
    });

    test('two lines changed 2', () {
      final original = ['foo', 'abcd', 'efgh', 'BAR'];
      final modified = ['foo', 'abcz', 'BAR'];
      final expected = [
        _lineChange(2, 3, 2, 2, [_charChange(2, 4, 3, 5, 2, 4, 2, 5)]),
      ];
      _assertDiff(original, modified, expected);
    });

    test('two lines changed 3', () {
      final original = ['foo', 'abcd', 'efgh', 'BAR'];
      final modified = ['foo', 'abcz', 'zzzzefgh', 'BAR'];
      final expected = [
        _lineChange(2, 3, 2, 3, [
          _charChange(2, 4, 2, 5, 2, 4, 2, 5),
          _charChange(3, 1, 3, 1, 3, 1, 3, 5),
        ]),
      ];
      _assertDiff(original, modified, expected);
    });

    test('two lines changed 4', () {
      final original = ['abc'];
      final modified = ['', '', 'axc', ''];
      final expected = [
        _lineChange(1, 1, 1, 4, [
          _charChange(1, 1, 1, 1, 1, 1, 3, 1),
          _charChange(1, 2, 1, 3, 3, 2, 3, 3),
          _charChange(1, 4, 1, 4, 3, 4, 4, 1),
        ]),
      ];
      _assertDiff(original, modified, expected);
    });

    test('empty original sequence in char diff', () {
      final original = ['abc', '', 'xyz'];
      final modified = ['abc', 'qwe', 'rty', 'xyz'];
      final expected = [_lineChange(2, 2, 2, 3)];
      _assertDiff(original, modified, expected);
    });

    test('three lines changed', () {
      final original = ['foo', 'abcd', 'efgh', 'BAR'];
      final modified = ['foo', 'zzzefgh', 'xxx', 'BAR'];
      final expected = [
        _lineChange(2, 3, 2, 3, [
          _charChange(2, 1, 3, 1, 2, 1, 2, 4),
          _charChange(3, 5, 3, 5, 2, 8, 3, 4),
        ]),
      ];
      _assertDiff(original, modified, expected);
    });

    test('big change part 1', () {
      final original = ['foo', 'abcd', 'efgh', 'BAR'];
      final modified = ['hello', 'foo', 'zzzefgh', 'xxx', 'BAR'];
      final expected = [
        _lineInsertion(1, 1, 0),
        _lineChange(2, 3, 3, 4, [
          _charChange(2, 1, 3, 1, 3, 1, 3, 4),
          _charChange(3, 5, 3, 5, 3, 8, 4, 4),
        ]),
      ];
      _assertDiff(original, modified, expected);
    });

    test('big change part 2', () {
      final original = ['foo', 'abcd', 'efgh', 'BAR', 'RAB'];
      final modified = ['hello', 'foo', 'zzzefgh', 'xxx', 'BAR'];
      final expected = [
        _lineInsertion(1, 1, 0),
        _lineChange(2, 3, 3, 4, [
          _charChange(2, 1, 3, 1, 3, 1, 3, 4),
          _charChange(3, 5, 3, 5, 3, 8, 4, 4),
        ]),
        _lineDeletion(5, 5, 5),
      ];
      _assertDiff(original, modified, expected);
    });

    test('char change postprocessing merges', () {
      final original = ['abba'];
      final modified = ['azzzbzzzbzzza'];
      final expected = [
        _lineChange(1, 1, 1, 1, [_charChange(1, 2, 1, 4, 1, 2, 1, 13)]),
      ];
      _assertDiff(original, modified, expected, postProcessCharChanges: true);
    });

    test('ignore trim whitespace', () {
      final original = ['\t\t foo ', 'abcd', 'efgh', '\t\t BAR\t\t'];
      final modified = [
        '  hello\t',
        '\t foo   \t',
        'zzzefgh',
        'xxx',
        '   BAR   \t',
      ];
      final expected = [
        _lineInsertion(1, 1, 0),
        _lineChange(2, 3, 3, 4, [
          _charChange(2, 1, 2, 5, 3, 1, 3, 4),
          _charChange(3, 5, 3, 5, 4, 1, 4, 4),
        ]),
      ];
      _assertDiff(original, modified, expected, ignoreTrimWhitespace: true);
    });

    test('issue #12122 r.hasOwnProperty is not a function', () {
      final original = ['hasOwnProperty'];
      final modified = ['hasOwnProperty', 'and another line'];
      final expected = [_lineInsertion(2, 2, 1)];
      _assertDiff(original, modified, expected);
    });

    test('empty diff 1', () {
      final original = [''];
      final modified = ['something'];
      final expected = [_lineChange(1, 1, 1, 1, null)];
      _assertDiff(original, modified, expected, ignoreTrimWhitespace: true);
    });

    test('empty diff 2', () {
      final original = [''];
      final modified = ['something', 'something else'];
      final expected = [_lineChange(1, 1, 1, 2, null)];
      _assertDiff(original, modified, expected, ignoreTrimWhitespace: true);
    });

    test('empty diff 3', () {
      final original = ['something', 'something else'];
      final modified = [''];
      final expected = [_lineChange(1, 2, 1, 1, null)];
      _assertDiff(original, modified, expected, ignoreTrimWhitespace: true);
    });

    test('empty diff 4', () {
      final original = ['something'];
      final modified = [''];
      final expected = [_lineChange(1, 1, 1, 1, null)];
      _assertDiff(original, modified, expected, ignoreTrimWhitespace: true);
    });

    test('empty diff 5', () {
      final original = [''];
      final modified = [''];
      const expected = <DetailedLineRangeMapping>[];
      _assertDiff(original, modified, expected, ignoreTrimWhitespace: true);
    });

    test('pretty diff 1', () {
      final original = [
        'group(function () {',
        '\ttest1() {',
        '\t\tassert.ok(true);',
        '\t}',
        '',
        '\ttest2() {',
        '\t\tassert.ok(true);',
        '\t}',
        '});',
        '',
      ];
      final modified = [
        '// An insertion',
        'group(function () {',
        '\ttest1() {',
        '\t\tassert.ok(true);',
        '\t}',
        '',
        '\ttest2() {',
        '\t\tassert.ok(true);',
        '\t}',
        '',
        '\ttest3() {',
        '\t\tassert.ok(true);',
        '\t}',
        '});',
        '',
      ];
      final expected = [_lineInsertion(1, 1, 0), _lineInsertion(10, 13, 8)];
      _assertDiff(original, modified, expected, ignoreTrimWhitespace: true);
    });

    test('pretty diff 2', () {
      final original = [
        '// Just a comment',
        '',
        'function compute(a, b, c, d) {',
        '\tif (a) {',
        '\t\tif (b) {',
        '\t\t\tif (c) {',
        '\t\t\t\treturn 5;',
        '\t\t\t}',
        '\t\t}',
        '\t\t// These next lines will be deleted',
        '\t\tif (d) {',
        '\t\t\treturn -1;',
        '\t\t}',
        '\t\treturn 0;',
        '\t}',
        '}',
      ];
      final modified = [
        '// Here is an inserted line',
        '// and another inserted line',
        '// and another one',
        '// Just a comment',
        '',
        'function compute(a, b, c, d) {',
        '\tif (a) {',
        '\t\tif (b) {',
        '\t\t\tif (c) {',
        '\t\t\t\treturn 5;',
        '\t\t\t}',
        '\t\t}',
        '\t\treturn 0;',
        '\t}',
        '}',
      ];
      final expected = [_lineInsertion(1, 3, 0), _lineDeletion(10, 13, 12)];
      _assertDiff(original, modified, expected, ignoreTrimWhitespace: true);
    });

    test('pretty diff 3', () {
      final original = [
        'class A {',
        '\t/**',
        '\t * m1',
        '\t */',
        '\tmethod1() {}',
        '',
        '\t/**',
        '\t * m3',
        '\t */',
        '\tmethod3() {}',
        '}',
      ];
      final modified = [
        'class A {',
        '\t/**',
        '\t * m1',
        '\t */',
        '\tmethod1() {}',
        '',
        '\t/**',
        '\t * m2',
        '\t */',
        '\tmethod2() {}',
        '',
        '\t/**',
        '\t * m3',
        '\t */',
        '\tmethod3() {}',
        '}',
      ];
      final expected = [_lineInsertion(7, 11, 6)];
      _assertDiff(original, modified, expected, ignoreTrimWhitespace: true);
    });

    test('issue #23636', () {
      final original = [
        'if(!TextDrawLoad[playerid])',
        '{',
        '',
        '\tTextDrawHideForPlayer(playerid,TD_AppleJob[3]);',
        '\tTextDrawHideForPlayer(playerid,TD_AppleJob[4]);',
        '\tif(!AppleJobTreesType[AppleJobTreesPlayerNum[playerid]])',
        '\t{',
        '\t\tfor(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[5+i]);',
        '\t}',
        '\telse',
        '\t{',
        '\t\tfor(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[15+i]);',
        '\t}',
        '}',
        'else',
        '{',
        '\tTextDrawHideForPlayer(playerid,TD_AppleJob[3]);',
        '\tTextDrawHideForPlayer(playerid,TD_AppleJob[27]);',
        '\tif(!AppleJobTreesType[AppleJobTreesPlayerNum[playerid]])',
        '\t{',
        '\t\tfor(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[28+i]);',
        '\t}',
        '\telse',
        '\t{',
        '\t\tfor(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[38+i]);',
        '\t}',
        '}',
      ];
      final modified = [
        '\tif(!TextDrawLoad[playerid])',
        '\t{',
        '\t',
        '\t\tTextDrawHideForPlayer(playerid,TD_AppleJob[3]);',
        '\t\tTextDrawHideForPlayer(playerid,TD_AppleJob[4]);',
        '\t\tif(!AppleJobTreesType[AppleJobTreesPlayerNum[playerid]])',
        '\t\t{',
        '\t\t\tfor(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[5+i]);',
        '\t\t}',
        '\t\telse',
        '\t\t{',
        '\t\t\tfor(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[15+i]);',
        '\t\t}',
        '\t}',
        '\telse',
        '\t{',
        '\t\tTextDrawHideForPlayer(playerid,TD_AppleJob[3]);',
        '\t\tTextDrawHideForPlayer(playerid,TD_AppleJob[27]);',
        '\t\tif(!AppleJobTreesType[AppleJobTreesPlayerNum[playerid]])',
        '\t\t{',
        '\t\t\tfor(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[28+i]);',
        '\t\t}',
        '\t\telse',
        '\t\t{',
        '\t\t\tfor(new i=0;i<10;i++) if(StatusTD_AppleJobApples[playerid][i]) TextDrawHideForPlayer(playerid,TD_AppleJob[38+i]);',
        '\t\t}',
        '\t}',
      ];
      final expected = [
        _lineChange(1, 27, 1, 27, [
          _charChange(1, 1, 1, 1, 1, 1, 1, 2),
          _charChange(2, 1, 2, 1, 2, 1, 2, 2),
          _charChange(3, 1, 3, 1, 3, 1, 3, 2),
          _charChange(4, 1, 4, 1, 4, 1, 4, 2),
          _charChange(5, 1, 5, 1, 5, 1, 5, 2),
          _charChange(6, 1, 6, 1, 6, 1, 6, 2),
          _charChange(7, 1, 7, 1, 7, 1, 7, 2),
          _charChange(8, 1, 8, 1, 8, 1, 8, 2),
          _charChange(9, 1, 9, 1, 9, 1, 9, 2),
          _charChange(10, 1, 10, 1, 10, 1, 10, 2),
          _charChange(11, 1, 11, 1, 11, 1, 11, 2),
          _charChange(12, 1, 12, 1, 12, 1, 12, 2),
          _charChange(13, 1, 13, 1, 13, 1, 13, 2),
          _charChange(14, 1, 14, 1, 14, 1, 14, 2),
          _charChange(15, 1, 15, 1, 15, 1, 15, 2),
          _charChange(16, 1, 16, 1, 16, 1, 16, 2),
          _charChange(17, 1, 17, 1, 17, 1, 17, 2),
          _charChange(18, 1, 18, 1, 18, 1, 18, 2),
          _charChange(19, 1, 19, 1, 19, 1, 19, 2),
          _charChange(20, 1, 20, 1, 20, 1, 20, 2),
          _charChange(21, 1, 21, 1, 21, 1, 21, 2),
          _charChange(22, 1, 22, 1, 22, 1, 22, 2),
          _charChange(23, 1, 23, 1, 23, 1, 23, 2),
          _charChange(24, 1, 24, 1, 24, 1, 24, 2),
          _charChange(25, 1, 25, 1, 25, 1, 25, 2),
          _charChange(26, 1, 26, 1, 26, 1, 26, 2),
          _charChange(27, 1, 27, 1, 27, 1, 27, 2),
        ]),
        // _lineInsertion(7, 11, 6)
      ];
      _assertDiff(original, modified, expected, postProcessCharChanges: true);
    });

    test('issue #43922', () {
      final original = [
        ' * `yarn [install]` -- Install project NPM dependencies. This is automatically done when you first create the project. You should only need to run this if you add dependencies in `package.json`.',
      ];
      final modified = [
        ' * `yarn` -- Install project NPM dependencies. You should only need to run this if you add dependencies in `package.json`.',
      ];
      final expected = [
        _lineChange(1, 1, 1, 1, [
          _charChange(1, 9, 1, 19, 1, 9, 1, 9),
          _charChange(1, 58, 1, 120, 1, 48, 1, 48),
        ]),
      ];
      _assertDiff(original, modified, expected, postProcessCharChanges: true);
    });

    test('issue #42751', () {
      final original = ['    1', '  2'];
      final modified = ['    1', '   3'];
      final expected = [
        _lineChange(2, 2, 2, 2, [_charChange(2, 3, 2, 4, 2, 3, 2, 5)]),
      ];
      _assertDiff(original, modified, expected, postProcessCharChanges: true);
    });

    test('does not give character changes', () {
      final original = ['    1', '  2', 'A'];
      final modified = ['    1', '   3', ' A'];
      final expected = [_lineChange(2, 3, 2, 3)];
      _assertDiff(original, modified, expected, computeCharChanges: false);
    });

    test('issue #44422: Less than ideal diff results', () {
      final original = [
        'export class C {',
        '',
        '\tpublic m1(): void {',
        '\t\t{',
        '\t\t//2',
        '\t\t//3',
        '\t\t//4',
        '\t\t//5',
        '\t\t//6',
        '\t\t//7',
        '\t\t//8',
        '\t\t//9',
        '\t\t//10',
        '\t\t//11',
        '\t\t//12',
        '\t\t//13',
        '\t\t//14',
        '\t\t//15',
        '\t\t//16',
        '\t\t//17',
        '\t\t//18',
        '\t\t}',
        '\t}',
        '',
        '\tpublic m2(): void {',
        '\t\tif (a) {',
        '\t\t\tif (b) {',
        '\t\t\t\t//A1',
        '\t\t\t\t//A2',
        '\t\t\t\t//A3',
        '\t\t\t\t//A4',
        '\t\t\t\t//A5',
        '\t\t\t\t//A6',
        '\t\t\t\t//A7',
        '\t\t\t\t//A8',
        '\t\t\t}',
        '\t\t}',
        '',
        '\t\t//A9',
        '\t\t//A10',
        '\t\t//A11',
        '\t\t//A12',
        '\t\t//A13',
        '\t\t//A14',
        '\t\t//A15',
        '\t}',
        '',
        '\tpublic m3(): void {',
        '\t\tif (a) {',
        '\t\t\t//B1',
        '\t\t}',
        '\t\t//B2',
        '\t\t//B3',
        '\t}',
        '',
        '\tpublic m4(): boolean {',
        '\t\t//1',
        '\t\t//2',
        '\t\t//3',
        '\t\t//4',
        '\t}',
        '',
        '}',
      ];
      final modified = [
        'export class C {',
        '',
        '\tconstructor() {',
        '',
        '',
        '',
        '',
        '\t}',
        '',
        '\tpublic m1(): void {',
        '\t\t{',
        '\t\t//2',
        '\t\t//3',
        '\t\t//4',
        '\t\t//5',
        '\t\t//6',
        '\t\t//7',
        '\t\t//8',
        '\t\t//9',
        '\t\t//10',
        '\t\t//11',
        '\t\t//12',
        '\t\t//13',
        '\t\t//14',
        '\t\t//15',
        '\t\t//16',
        '\t\t//17',
        '\t\t//18',
        '\t\t}',
        '\t}',
        '',
        '\tpublic m4(): boolean {',
        '\t\t//1',
        '\t\t//2',
        '\t\t//3',
        '\t\t//4',
        '\t}',
        '',
        '}',
      ];
      final expected = [_lineChange(2, 0, 3, 9), _lineChange(25, 55, 31, 0)];
      _assertDiff(original, modified, expected, computeCharChanges: false);
    });

    test('gives preference to matching longer lines', () {
      final original = ['A', 'A', 'BB', 'C'];
      final modified = ['A', 'BB', 'A', 'D', 'E', 'A', 'C'];
      final expected = [_lineChange(2, 2, 1, 0), _lineChange(3, 0, 3, 6)];
      _assertDiff(original, modified, expected, computeCharChanges: false);
    });

    test('issue #119051: gives preference to fewer diff hunks', () {
      final original = ['1', '', '', '2', ''];
      final modified = ['1', '', '1.5', '', '', '2', '', '3', ''];
      final expected = [_lineChange(2, 0, 3, 4), _lineChange(5, 0, 8, 9)];
      _assertDiff(original, modified, expected, computeCharChanges: false);
    });

    test('issue #121436: Diff chunk contains an unchanged line part 1', () {
      final original = ['if (cond) {', '    cmd', '}'];
      final modified = [
        'if (cond) {',
        '    if (other_cond) {',
        '        cmd',
        '    }',
        '}',
      ];
      final expected = [_lineChange(1, 0, 2, 2), _lineChange(2, 0, 4, 4)];
      _assertDiff(
        original,
        modified,
        expected,
        computeCharChanges: false,
        ignoreTrimWhitespace: true,
      );
    });

    test('issue #121436: Diff chunk contains an unchanged line part 2', () {
      final original = ['if (cond) {', '    cmd', '}'];
      final modified = [
        'if (cond) {',
        '    if (other_cond) {',
        '        cmd',
        '    }',
        '}',
      ];
      final expected = [
        _lineChange(1, 0, 2, 2),
        _lineChange(2, 2, 3, 3),
        _lineChange(2, 0, 4, 4),
      ];
      _assertDiff(original, modified, expected, computeCharChanges: false);
    });

    test('issue #169552: Assertion error when having both leading and trailing whitespace diffs', () {
      final original = ['if True:', '    print(2)'];
      final modified = ['if True:', '\tprint(2) '];
      final expected = [
        _lineChange(2, 2, 2, 2, [
          _charChange(2, 1, 2, 5, 2, 1, 2, 2),
          _charChange(2, 13, 2, 13, 2, 10, 2, 11),
        ]),
      ];
      _assertDiff(original, modified, expected);
    });
  });
}

/// As in upstream's `ILineChange`, an empty part ends at the line 0 and starts
/// at the line before it.
DetailedLineRangeMapping _lineChange(
  int originalStart,
  int originalEnd,
  int modifiedStart,
  int modifiedEnd, [
  List<RangeMapping>? charChanges,
]) {
  LineRange range(int start, int end) =>
      end == 0 ? LineRange(start + 1, start + 1) : LineRange(start, end + 1);
  return DetailedLineRangeMapping(
    range(originalStart, originalEnd),
    range(modifiedStart, modifiedEnd),
    charChanges,
  );
}

DetailedLineRangeMapping _lineDeletion(int start, int end, int modified) =>
    _lineChange(start, end, modified, 0);

DetailedLineRangeMapping _lineInsertion(int start, int end, int original) =>
    _lineChange(original, 0, start, end);

RangeMapping _charChange(
  int originalStartLineNumber,
  int originalStartColumn,
  int originalEndLineNumber,
  int originalEndColumn,
  int modifiedStartLineNumber,
  int modifiedStartColumn,
  int modifiedEndLineNumber,
  int modifiedEndColumn,
) => RangeMapping(
  Range(
    originalStartLineNumber,
    originalStartColumn,
    originalEndLineNumber,
    originalEndColumn,
  ),
  Range(
    modifiedStartLineNumber,
    modifiedStartColumn,
    modifiedEndLineNumber,
    modifiedEndColumn,
  ),
);

void _assertDiff(
  List<String> original,
  List<String> modified,
  List<DetailedLineRangeMapping> expected, {
  bool computeCharChanges = true,
  bool postProcessCharChanges = false,
  bool ignoreTrimWhitespace = false,
}) {
  final (:changes, quitEarly: _) = const LegacyLinesDiffComputer()
      .computeLineChanges(
        original,
        modified,
        computeCharChanges: computeCharChanges,
        postProcessCharChanges: postProcessCharChanges,
        ignoreTrimWhitespace: ignoreTrimWhitespace,
      );
  List<Object?> parts(List<DetailedLineRangeMapping> changes) => [
    for (final change in changes)
      [
        '${change.original} -> ${change.modified}',
        change.innerChanges?.map((inner) => '$inner').toList(),
      ],
  ];
  expect(parts(changes), parts(expected));
  if (ignoreTrimWhitespace) {
    return;
  }

  // The diffs should describe how to apply edits to the original text model to
  // get to the modified text model.
  final modifiedTextModel = createTextModel(modified.join('\n'));
  SingleEditOperation lineEdit(DetailedLineRangeMapping change) {
    final (range, modifiedRange) = _diffFromLineRanges(
      change.original,
      change.modified,
    );
    return SingleEditOperation(
      range: range,
      text: modifiedTextModel.getValueInRange(modifiedRange),
    );
  }

  void apply(List<SingleEditOperation> edits) {
    final originalTextModel = createTextModel(original.join('\n'));
    originalTextModel.applyEdits(edits);
    expect(originalTextModel.getValue(), modifiedTextModel.getValue());
    originalTextModel.dispose();
  }

  apply([for (final change in changes) lineEdit(change)]);
  if (computeCharChanges) {
    apply([
      for (final change in changes)
        if (change.innerChanges case final inner?)
          for (final RangeMapping(:originalRange, :modifiedRange) in inner)
            SingleEditOperation(
              range: originalRange,
              text: modifiedTextModel.getValueInRange(modifiedRange),
            )
        else
          lineEdit(change),
    ]);
  }
  modifiedTextModel.dispose();
}

(Range, Range) _diffFromLineRanges(LineRange original, LineRange modified) {
  const max = kMaxSafeSmallInteger;
  final Range Function(LineRange range) toRange;
  if (original.startLineNumber == 1 || modified.startLineNumber == 1) {
    // When one of them starts at line 1 and one of them is empty, the other
    // cannot have the last line of the document.
    toRange = !original.isEmpty && !modified.isEmpty
        ? (range) => Range(
            range.startLineNumber,
            1,
            range.endLineNumberExclusive - 1,
            max,
          )
        : (range) =>
              Range(range.startLineNumber, 1, range.endLineNumberExclusive, 1);
  } else {
    toRange = (range) => Range(
      range.startLineNumber - 1,
      max,
      range.endLineNumberExclusive - 1,
      max,
    );
  }
  return (toRange(original), toRange(modified));
}
