import 'package:code_studio_tools/hanging.dart';
import 'package:test/test.dart';

void main() {
  group('a fault', () {
    // The seconds that a scenario takes with it, and the two limits.
    const shortLimit = 20;
    const longLimit = 200;
    late List<String> steps;
    setUp(() => steps = []);

    Future<Tried<String>> attempt(num seconds, {required String? proven}) =>
        tryFault(
          proven: proven,
          hangsAgain: (scenario) async {
            steps.add('$scenario alone');
            return seconds > shortLimit;
          },
          ordinary: () async {
            steps.add('ordinary');
            return seconds > longLimit
                ? (outcome: 'timeout', hungIn: 'words')
                : (outcome: 'survived', hungIn: null);
          },
          hanging: 'timeout',
        );

    test('that loops is waited for and comes onto the list', () async {
      final result = await attempt(double.infinity, proven: null);
      expect(result, (outcome: 'timeout', hungIn: 'words', isFromList: false));
      expect(steps, ['ordinary']);
    });

    test('that loops and is on the list needs only the short try', () async {
      final result = await attempt(double.infinity, proven: 'words');
      expect(result, (outcome: 'timeout', hungIn: 'words', isFromList: true));
      expect(steps, ['words alone']);
    });

    test(
      'that is only slow survives, although it passes the short limit',
      () async {
        final result = await attempt(100, proven: null);
        expect(result, (outcome: 'survived', hungIn: null, isFromList: false));
        expect(steps, ['ordinary']);
      },
    );

    test('that is slow now, within the short limit, leaves the list', () async {
      final result = await attempt(10, proven: 'words');
      expect(result, (outcome: 'survived', hungIn: null, isFromList: false));
      expect(steps, ['words alone', 'ordinary']);
    });

    test('that has become slow since then passes for one that hangs', () async {
      // The limit of the proof. The run that takes no list finds it.
      final result = await attempt(100, proven: 'words');
      expect(result, (outcome: 'timeout', hungIn: 'words', isFromList: true));
    });

    test('that hangs only in the ordinary steps leaves the list too', () async {
      final result = await tryFault(
        proven: 'words',
        hangsAgain: (_) async => false,
        ordinary: () async => (outcome: 'timeout', hungIn: 'glob'),
        hanging: 'timeout',
      );
      expect(result, (outcome: 'timeout', hungIn: null, isFromList: false));
    });
  });

  test('knows the line with which parity/bin/replay.dart begins', () {
    // `parity/test/replay_test.dart` expects the same.
    expect(kScenarioBegins, 'begins: ');
  });

  group('the list', () {
    const fault = HangingFault(
      file: 'packages/a.dart',
      id: r'f: 1 => 2; $(rm x) #1',
      source: '12ab',
      scenario: 'words',
      isFromList: false,
    );
    List<HangingFault> parse(String content) => HangingFault.parse(
      content,
      files: {'packages/a.dart'},
      scenarios: {'words'},
    );

    test('comes back as it was written', () {
      const again = HangingFault(
        file: 'packages/a.dart',
        id: 'g: true => false #1',
        source: '12ab',
        scenario: 'words',
        isFromList: true,
      );
      final read = parse('$fault\n$again\n');
      expect(read.join('\n'), '$fault\n$again');
      expect([for (final it in read) it.isFromList], [false, true]);
    });

    test('leaves out what is no line of it', () {
      expect(
        parse(
          [
            '',
            'packages/a.dart',
            'packages/a.dart\tf\t1\twords',
            'packages/a.dart\tf\t1\twords\tso I say',
            'packages/a.dart\tf\t1\twords\tproven in this run\tmore',
            '../gone.dart\tf\t1\twords\tproven in this run',
            'packages/a.dart\tf\t1\t--first=words\tproven in this run',
            '\u0000\ufffd<html>',
          ].join('\n'),
        ),
        isEmpty,
      );
    });

    test('knows whether a file has changed', () {
      expect(HangingFault.hashOf('a'), HangingFault.hashOf('a'));
      expect(HangingFault.hashOf('a'), isNot(HangingFault.hashOf('a ')));
    });
  });
}
