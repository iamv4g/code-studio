// Upstream: src/vs/platform/notification/test/common/notificationMessage.test.ts
import 'package:donaco/src/platform/notification/common/notification_message.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

void main() {
  group('NotificationText', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    NotificationTextPart text(String text) => (text: text, link: null);
    List<NotificationTextPart> format(
      String template, [
      List<NotificationTextPart> args = const [],
    ]) => NotificationText.format(template, args).parts;

    test('formats literal arguments and explicit links without interpreting markup', () {
      const filename = 'README.md [Open](command:unexpected "Open README")';
      const link = (
        text: '[Show logs](command:unexpected)',
        link: 'command:showLogs?%5B%22file%22%5D',
      );
      expect(format('Failed to open {0}. {1}', [text(filename), link]), [
        text('Failed to open '),
        text(filename),
        text('. '),
        link,
      ]);
    });

    test('formats reordered, repeated and missing placeholders without expanding arguments recursively', () {
      const link = (text: 'Details', link: 'https://example.com');
      expect(format('{1}: {0}, {1}, {2}', [text('{1}'), link]), [
        link,
        text(': '),
        text('{1}'),
        text(', '),
        link,
        text(', '),
        text('{2}'),
      ]);
    });

    test('formats empty and literal templates', () {
      expect(format(''), isEmpty);
      expect(format('[Open](command:unexpected)'), [
        text('[Open](command:unexpected)'),
      ]);
    });
  });
}
