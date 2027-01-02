import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/word_distance.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import 'suggest_items.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  test('Suggest locality bonus can boost current word #90515', () async {
    final services = createTestServices();
    services.languages.registerLanguage(
      const LanguageExtensionPoint(id: 'bracketMode'),
    );
    services.languageConfigurations.register(
      'bracketMode',
      const LanguageConfiguration(
        brackets: [
          (open: '{', close: '}'),
          (open: '[', close: ']'),
          (open: '(', close: ')'),
        ],
      ),
    );
    const position = Position(2, 2);
    final editor = createWholeEditor(
      'function abc(aa, ab){\na\n}',
      services: services,
      language: 'bracketMode',
      options: EditorOptions(
        suggest: const EditorSuggestOptions(localityBonus: true),
      ),
    )..position = position;

    final distance = await WordDistance.around(editor);
    int of(String label) => distance.of(
      position,
      createSuggestItem(label, 1, position: position, kind: .method).completion,
    );
    expect(of('a'), greaterThan(of('aa')));
    expect(of('aa'), of('ab'));
  });
}
