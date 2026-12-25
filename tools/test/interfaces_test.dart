import 'package:code_studio_tools/interfaces.dart';
import 'package:code_studio_tools/ledger.dart';
import 'package:test/test.dart';

void main() {
  group('the figures suggest', () {
    test('a contract for methods with implementers', () {
      expect(
        InterfaceUse(methods: 1, implementers: ['A']).suggestion,
        InterfaceDecision.contract,
      );
      expect(InterfaceUse(methods: 1).suggestion, isNull);
    });

    test('a value for data without other types', () {
      expect(InterfaceUse(members: 2).suggestion, InterfaceDecision.value);
      expect(InterfaceUse(implementers: ['A']).suggestion, isNull);
      expect(InterfaceUse(others: {'Marker': 1}).suggestion, isNull);
    });

    test('merging for a class of the same name alone', () {
      expect(
        InterfaceUse(pair: {'Range': 1}).suggestion,
        InterfaceDecision.merged,
      );
      expect(
        InterfaceUse(pair: {'Range': 1}, others: {'Marker': 1}).suggestion,
        isNull,
      );
    });
  });

  test('figures survive a round trip and count listed places', () {
    final use = InterfaceUse.fromJson({
      'members': 4,
      'methods': 1,
      'anonymous': 2,
      'implementers': ['A'],
      'pair': {'Range': 3},
      'others': {
        'Marker': ['a.ts:1', 'b.ts:2'],
      },
    });
    expect(use.others, {'Marker': 2});
    expect(InterfaceUse.fromJson(use.toJson()).toJson(), use.toJson());
  });

  test('rows are read, and a wrong shape is refused', () {
    const header = 'upstream\tinterface\tdecision\tdart\treason\n';
    final row = parseInterfaceRows('${header}a.ts\tIA\tmerged\tA\twhy\n')
        .single;
    expect(row.upstream, 'a.ts');
    expect(row.name, 'IA');
    expect(row.decision, InterfaceDecision.merged);
    expect(row.dart, 'A');
    expect(row.reason, 'why');
    expect(() => parseInterfaceRows('a.ts\n'), throwsFormatException);
    expect(() => parseInterfaceRows('${header}a.ts\n'), throwsFormatException);
    expect(
      () => parseInterfaceRows('${header}a.ts\tIA\tmaybe\tA\t\n'),
      throwsArgumentError,
    );
  });

  test('reads the kind of each declared type', () {
    expect(
      readDeclarations('''
abstract interface class Contract {}
abstract class Base {}
sealed class Sealed {}
class Plain {}
final class Final {}
mixin Mixed {}
typedef Pair = ({int a, int b});
typedef Callback = void Function();
'''),
      {
        'Contract': DartKind.contract,
        'Base': DartKind.other,
        'Sealed': DartKind.other,
        'Plain': DartKind.value,
        'Final': DartKind.value,
        'Mixed': DartKind.other,
        'Pair': DartKind.value,
        'Callback': DartKind.other,
      },
    );
  });

  group('the check', () {
    final methods = InterfaceUse(methods: 1, implementers: ['A']);
    final data = InterfaceUse(members: 2);

    List<String> check({
      UnitStatus status = UnitStatus.verified,
      Map<String, InterfaceUse>? uses,
      List<InterfaceRow> rows = const [],
      Map<String, Map<String, DartKind>> declarations = const {},
      Namesakes namesakes = const {},
    }) => checkInterfaces(
      units: [
        Unit(upstream: 'a.ts', package: 'p', status: status, dart: 'a.dart'),
        Unit(
          upstream: 'b.ts',
          package: 'p',
          status: UnitStatus.todo,
          dart: 'b.dart',
        ),
      ],
      uses: {
        'a.ts': ?uses,
        'b.ts': {'IShared': data},
      },
      rows: rows,
      declarations: declarations,
      namesakes: namesakes,
    );

    InterfaceRow row(
      InterfaceDecision decision, {
      String name = 'IA',
      String dart = 'IA',
      String reason = '',
    }) => InterfaceRow(
      upstream: 'a.ts',
      name: name,
      decision: decision,
      dart: dart,
      reason: reason,
    );

    test('needs a row once a unit is started', () {
      for (final status in [UnitStatus.verified, UnitStatus.partial]) {
        expect(check(status: status, uses: {'IA': data}), [
          'a.ts IA: has no row in interfaces.tsv',
        ]);
      }
      expect(check(status: UnitStatus.todo, uses: {'IA': data}), isEmpty);
      expect(check().single, contains('not in interfaces.json'));
    });

    test('refuses unknown and doubled rows', () {
      expect(
        check(
          uses: {},
          rows: [row(InterfaceDecision.open, reason: 'why')],
        ).single,
        contains('no such interface'),
      );
      final open = row(InterfaceDecision.open, reason: 'why');
      expect(
        check(uses: {'IA': data}, rows: [open, open]).single,
        contains('two rows'),
      );
    });

    test('needs a reason unless the figures agree', () {
      const declarations = {
        'a.dart': {'A': DartKind.value},
      };
      List<String> value(InterfaceUse use, [String reason = '']) => check(
        uses: {'IA': use},
        rows: [row(InterfaceDecision.value, dart: 'A', reason: reason)],
        declarations: declarations,
      );
      expect(value(data), isEmpty);
      expect(value(methods).single, contains('say contract'));
      expect(value(methods, 'why'), isEmpty);
      final unclear = InterfaceUse(others: {'Marker': 1});
      expect(value(unclear).single, contains('do not decide'));
      expect(
        check(uses: {'IA': data}, rows: [row(InterfaceDecision.open)]).single,
        contains('needs a reason'),
      );
    });

    test('compares the kind of the Dart type', () {
      List<String> of(
        InterfaceDecision decision,
        DartKind? kind, [
        UnitStatus status = UnitStatus.verified,
      ]) => check(
        status: status,
        uses: {'IA': decision == InterfaceDecision.contract ? methods : data},
        rows: [row(decision, dart: decision == .contract ? 'IA' : 'A')],
        declarations: {
          'a.dart': {(decision == .contract ? 'IA' : 'A'): ?kind},
        },
      );
      const contract = InterfaceDecision.contract;
      const value = InterfaceDecision.value;
      expect(of(contract, DartKind.contract), isEmpty);
      expect(of(contract, DartKind.other).single, contains('must be'));
      expect(of(contract, DartKind.value).single, contains('must be'));
      expect(of(value, DartKind.value), isEmpty);
      expect(of(value, DartKind.contract).single, contains('must be'));
      expect(of(value, null).single, contains('not declared'));
      expect(of(value, null, UnitStatus.partial), isEmpty);
    });

    test('keeps the old name of a renamed interface away', () {
      List<String> renamed(Map<String, DartKind> types) => check(
        uses: {'IA': data},
        rows: [row(InterfaceDecision.value, dart: 'A')],
        declarations: {'a.dart': types},
      );
      expect(renamed({'A': DartKind.value}), isEmpty);
      expect(
        renamed({'A': DartKind.value, 'IA': DartKind.value}).single,
        contains('a.dart declares IA'),
      );
    });

    test('accepts the old name only for a class of its own upstream file', () {
      List<String> renamed(String path, Namesakes namesakes) => check(
        uses: {'Edit': data},
        rows: [row(.value, name: 'Edit', dart: 'Change', reason: 'why')],
        declarations: {
          'a.dart': {'Change': .value},
          path: {'Edit': .value, if (path == 'a.dart') 'Change': .value},
        },
        namesakes: namesakes,
      );
      const inB = {
        'b.ts': {'Edit'},
      };
      expect(renamed('b.dart', inB), isEmpty);
      // Nobody owns the name, or not this file, or it is another name.
      expect(renamed('b.dart', {}).single, contains('b.dart declares Edit'));
      expect(renamed('c.dart', inB).single, contains('c.dart declares Edit'));
      expect(renamed('a.dart', inB).single, contains('a.dart declares Edit'));
      expect(
        renamed('b.dart', {
          'b.ts': {'Other'},
        }).single,
        contains('b.dart declares Edit'),
      );
    });

    test('keeps a merged interface away', () {
      List<String> merged(
        Map<String, Map<String, DartKind>> declarations, {
        String name = 'IA',
      }) => check(
        uses: {
          name: InterfaceUse(pair: {'A': 1}),
        },
        rows: [row(InterfaceDecision.merged, name: name, dart: 'A')],
        declarations: declarations,
      );
      const a = {'A': DartKind.value};
      expect(merged({'a.dart': a}), isEmpty);
      expect(merged({'other.dart': a}), isEmpty);
      expect(merged({}).single, contains('takes its place'));
      expect(
        merged({
          'a.dart': {...a, 'IA': DartKind.contract},
        }).single,
        contains('a.dart declares IA'),
      );
      expect(
        merged({
          'a.dart': a,
          'c.dart': {'IA': DartKind.value},
        }).single,
        contains('c.dart declares IA'),
      );
      // `b.ts` has an interface of that name too.
      const shared = {'IShared': DartKind.value};
      expect(merged({'a.dart': a, 'b.dart': shared}, name: 'IShared'), isEmpty);
    });

    test('keeps an omitted interface away', () {
      List<String> omitted(Map<String, Map<String, DartKind>> declarations) =>
          check(
            uses: {'Space.IA': data},
            rows: [
              row(
                InterfaceDecision.omitted,
                name: 'Space.IA',
                dart: '',
                reason: 'why',
              ),
            ],
            declarations: declarations,
          );
      expect(omitted({}), isEmpty);
      expect(
        omitted({
          'c.dart': {'IA': DartKind.other},
        }).single,
        contains('declares IA'),
      );
    });
  });

  test('only an interface has the prefix I', () {
    List<String> named(String name, DartKind kind) => checkInterfaceNames({
      'a.dart': {name: kind},
    });
    for (final name in ['IA', '_IA', 'IModel']) {
      expect(named(name, DartKind.contract), isEmpty);
      expect(named(name, DartKind.value).single, contains('no interface'));
      expect(named(name, DartKind.other).single, contains('no interface'));
    }
    for (final name in ['A', 'Item', 'UIElement', 'InlineProvider']) {
      expect(named(name, DartKind.value), isEmpty);
      expect(named(name, DartKind.contract).single, contains('needs'));
    }
  });
}
