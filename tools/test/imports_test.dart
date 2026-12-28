import 'package:code_studio_tools/imports.dart';
import 'package:test/test.dart';

void main() {
  test('names the tests that import a file and are not in its row', () {
    const dart = 'packages/donaco/lib/src/editor/a.dart';
    expect(
      testsBeside(
        dart,
        {
          'z_test.dart': "import 'package:donaco/src/editor/a.dart';",
          'known_test.dart': "import 'package:donaco/src/editor/a.dart';",
          'some_test.dart': "import 'package:donaco/src/editor/a.dart' show A;",
          'other_test.dart': "import 'package:donaco/src/editor/aa.dart';",
          'package_test.dart': "import 'package:fonaco/src/editor/a.dart';",
          'whole_test.dart': "import 'package:donaco/donaco.dart';",
        },
        known: ['known_test.dart'],
      ),
      ['some_test.dart', 'z_test.dart'],
    );
  });
}
