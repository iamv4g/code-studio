// Upstream: src/vs/editor/test/common/model/editableTextModelAuto.test.ts
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import 'editable_text_model_test_utils.dart';

void main() {
  group('EditorModel Auto Tests', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    SingleEditOperation editOp(
      int startLineNumber,
      int startColumn,
      int endLineNumber,
      int endColumn,
      List<String> text,
    ) => SingleEditOperation(
      range: Range(startLineNumber, startColumn, endLineNumber, endColumn),
      text: text.join('\n'),
    );

    test('auto1', () {
      testApplyEditsWithSyncedModels(
        ['ioe', '', 'yjct', '', ''],
        [
          editOp(1, 2, 1, 2, ['b', 'r', 'fq']),
          editOp(1, 4, 2, 1, ['', '']),
        ],
        ['ib', 'r', 'fqoe', '', 'yjct', '', ''],
      );
    });

    test('auto2', () {
      testApplyEditsWithSyncedModels(
        ['f', 'littnhskrq', 'utxvsizqnk', 'lslqz', 'jxn', 'gmm'],
        [
          editOp(1, 2, 1, 2, ['', 'o']),
          editOp(2, 4, 2, 4, ['zaq', 'avb']),
          editOp(2, 5, 6, 2, ['jlr', 'zl', 'j']),
        ],
        ['f', 'o', 'litzaq', 'avbtjlr', 'zl', 'jmm'],
      );
    });

    test('auto3', () {
      testApplyEditsWithSyncedModels(
        [
          'ofw',
          'qsxmziuvzw',
          'rp',
          'qsnymek',
          'elth',
          'wmgzbwudxz',
          'iwsdkndh',
          'bujlbwb',
          'asuouxfv',
          'xuccnb',
        ],
        [
          editOp(4, 3, 4, 3, ['']),
        ],
        [
          'ofw',
          'qsxmziuvzw',
          'rp',
          'qsnymek',
          'elth',
          'wmgzbwudxz',
          'iwsdkndh',
          'bujlbwb',
          'asuouxfv',
          'xuccnb',
        ],
      );
    });

    test('auto4', () {
      testApplyEditsWithSyncedModels(
        ['fefymj', 'qum', 'vmiwxxaiqq', 'dz', 'lnqdgorosf'],
        [
          editOp(1, 3, 1, 5, ['hp']),
          editOp(1, 7, 2, 1, ['kcg', '', 'mpx']),
          editOp(2, 2, 2, 2, ['', 'aw', '']),
          editOp(2, 2, 2, 2, ['vqr', 'mo']),
          editOp(4, 2, 5, 3, ['xyc']),
        ],
        [
          'fehpmjkcg',
          '',
          'mpxq',
          'aw',
          'vqr',
          'moum',
          'vmiwxxaiqq',
          'dxycqdgorosf',
        ],
      );
    });
  });
}
