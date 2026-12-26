import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

/// What counts for all editors, before anything has set it. No test of this file
/// may change it: that is why it is a file of its own.
void main() {
  test('the Tab key belongs to the editor', () {
    expect(tabFocus.isEnabled, isFalse);
  });

  test('the text is as large as the settings say', () {
    expect(editorZoom.level, 0);
    expect(editorZoom.factor, 1);
  });
}
