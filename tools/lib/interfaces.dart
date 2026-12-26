/// How each upstream interface is expressed in Dart.
///
/// `port/ledger/interfaces.json` has what upstream does with an interface,
/// `port/ledger/interfaces.tsv` what the port decided.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import 'ledger.dart';

/// What an upstream interface becomes.
enum InterfaceDecision {
  /// An `abstract interface class`: several classes implement it.
  contract,

  /// A class or a record: upstream only writes object literals of it.
  value,

  /// No type of its own: an existing class takes its place.
  merged,

  /// Not ported.
  omitted,

  /// Waits for the owner.
  open,
}

/// How upstream uses an interface, as `parity/interfaces.mjs` measured it.
class InterfaceUse {
  InterfaceUse({
    this.members = 0,
    this.methods = 0,
    this.anonymous = 0,
    this.implementers = const [],
    this.pair = const {},
    this.others = const {},
  });

  /// Reads the counts, or the lists of places that the scanner writes.
  InterfaceUse.fromJson(Map<String, Object?> json)
    : members = json['members']! as int,
      methods = json['methods']! as int,
      anonymous = json['anonymous']! as int,
      implementers = (json['implementers']! as List<Object?>).cast<String>(),
      pair = _counts(json['pair']),
      others = _counts(json['others']);

  final int members;
  final int methods;

  /// Places where an object literal or another unnamed type is used as it.
  final int anonymous;

  /// Classes that declare it, themselves or through a supertype.
  final List<String> implementers;

  /// Places where the class of the same name is used as it, such as `Range`
  /// for `IRange`, by class. Its subclasses are included.
  final Map<String, int> pair;

  /// Places where another type is used as it without declaring it. Dart does
  /// not accept that.
  final Map<String, int> others;

  Map<String, Object?> toJson() => {
    'members': members,
    'methods': methods,
    'anonymous': anonymous,
    'implementers': implementers,
    'pair': pair,
    'others': others,
  };

  /// What the figures alone say, or null when someone has to look.
  InterfaceDecision? get suggestion {
    if (methods > 0) {
      return implementers.isEmpty ? null : InterfaceDecision.contract;
    }
    if (implementers.isNotEmpty || others.isNotEmpty) return null;
    return pair.isEmpty ? InterfaceDecision.value : InterfaceDecision.merged;
  }
}

Map<String, int> _counts(Object? json) => {
  for (final MapEntry(:key, :value) in (json! as Map<String, Object?>).entries)
    key: value is List<Object?> ? value.length : value! as int,
};

/// Interfaces by upstream file and name.
typedef InterfaceUses = Map<String, Map<String, InterfaceUse>>;

InterfaceUses parseInterfaceUses(Map<String, Object?> json) => {
  for (final MapEntry(key: path, value: interfaces) in json.entries)
    path: {
      for (final MapEntry(key: name, value: use)
          in (interfaces! as Map<String, Object?>).entries)
        name: InterfaceUse.fromJson(use! as Map<String, Object?>),
    },
};

/// The classes that have the name of an interface of another upstream file, by
/// their own file. `port/ledger/namesakes.json` has them.
typedef Namesakes = Map<String, Set<String>>;

Namesakes parseNamesakes(Map<String, Object?> json) => {
  for (final MapEntry(key: path, value: names) in json.entries)
    path: {...(names! as List<Object?>).cast<String>()},
};

/// One row of `port/ledger/interfaces.tsv`.
class InterfaceRow {
  InterfaceRow({
    required this.upstream,
    required this.name,
    required this.decision,
    this.dart = '',
    this.reason = '',
  });

  /// The upstream file that declares the interface.
  final String upstream;

  /// Its name, with the namespace in front if it has one.
  final String name;
  final InterfaceDecision decision;

  /// The Dart type that takes its place.
  final String dart;
  final String reason;
}

const _header = 'upstream\tinterface\tdecision\tdart\treason';

List<InterfaceRow> parseInterfaceRows(String content) {
  final lines = content.split('\n').where((line) => line.isNotEmpty).toList();
  if (lines.isEmpty || lines.first != _header) {
    throw const FormatException('interfaces.tsv has an unexpected header');
  }
  return [
    for (final line in lines.skip(1))
      switch (line.split('\t')) {
        [
          final upstream,
          final name,
          final decision,
          final dart,
          final reason,
        ] =>
          InterfaceRow(
            upstream: upstream,
            name: name,
            decision: InterfaceDecision.values.byName(decision),
            dart: dart,
            reason: reason,
          ),
        final cells => throw FormatException(
          'Expected 5 cells, found ${cells.length}',
          line,
        ),
      },
  ];
}

/// What kind of type a Dart file declares.
enum DartKind { contract, value, other }

/// The classes and type aliases that [source] declares.
Map<String, DartKind> readDeclarations(String source) => {
  for (final declaration in parseString(content: source).unit.declarations)
    if (declaration is ClassDeclaration)
      declaration.namePart.typeName.lexeme: switch (declaration) {
        ClassDeclaration(abstractKeyword: _?, interfaceKeyword: _?) =>
          DartKind.contract,
        ClassDeclaration(abstractKeyword: null, sealedKeyword: null) =>
          DartKind.value,
        _ => DartKind.other,
      }
    else if (declaration is GenericTypeAlias)
      declaration.name.lexeme: declaration.type is RecordTypeAnnotation
          ? DartKind.value
          : DartKind.other
    else if (declaration is MixinDeclaration)
      declaration.name.lexeme: DartKind.other,
};

/// Compares the decisions with upstream's interfaces and the Dart code.
///
/// Every interface of a unit that is `partial` or `verified` needs a row.
/// [declarations] has the types of each Dart file by path.
List<String> checkInterfaces({
  required List<Unit> units,
  required InterfaceUses uses,
  required List<InterfaceRow> rows,
  required Map<String, Map<String, DartKind>> declarations,
  Namesakes namesakes = const {},
}) {
  final problems = <String>[];
  final decided = <(String, String), InterfaceRow>{};
  for (final row in rows) {
    final key = (row.upstream, row.name);
    void report(String problem) =>
        problems.add('interfaces.tsv: ${row.upstream} ${row.name}: $problem');
    if (decided.containsKey(key)) report('has two rows');
    decided[key] = row;
    final use = uses[row.upstream]?[row.name];
    if (use == null) {
      report('no such interface; was `tools/scan_interfaces.dart` run?');
      continue;
    }
    if (row.decision != use.suggestion && row.reason.trim().isEmpty) {
      report(
        'needs a reason: the figures '
        '${use.suggestion == null ? 'do not decide it' : 'say ${use.suggestion!.name}'}',
      );
    }
  }

  for (final unit in units) {
    if (unit.status != UnitStatus.partial &&
        unit.status != UnitStatus.verified) {
      continue;
    }
    final interfaces = uses[unit.upstream];
    if (interfaces == null) {
      problems.add(
        '${unit.upstream}: not in interfaces.json: '
        'run `dart run tools/scan_interfaces.dart`',
      );
      continue;
    }
    for (final name in interfaces.keys) {
      final row = decided[(unit.upstream, name)];
      final problem = row == null
          ? 'has no row in interfaces.tsv'
          : _compare(unit, row, units, uses, namesakes, declarations);
      if (problem != null) problems.add('${unit.upstream} $name: $problem');
    }
  }
  return problems;
}

/// The prefix that tells an interface from a class: `IModel` and `_IModel`,
/// but not `Item`.
final _interfaceName = RegExp('^_?I[A-Z]');

/// Finds interfaces without the prefix `I`, and other types that have it.
List<String> checkInterfaceNames(
  Map<String, Map<String, DartKind>> declarations,
) => [
  for (final MapEntry(key: path, value: types) in declarations.entries)
    for (final MapEntry(key: name, value: kind) in types.entries)
      if (_interfaceName.hasMatch(name) != (kind == DartKind.contract))
        kind == DartKind.contract
            ? '$path: the interface $name needs the prefix I'
            : '$path: $name is no interface and may not have the prefix I',
];

/// What is wrong with the Dart code of [row], or null.
String? _compare(
  Unit unit,
  InterfaceRow row,
  List<Unit> units,
  InterfaceUses uses,
  Namesakes namesakes,
  Map<String, Map<String, DartKind>> declarations,
) {
  final own = declarations[unit.dart]?[row.dart];
  final name = row.name.split('.').last;
  if (row.decision != InterfaceDecision.open && row.dart != name) {
    for (final MapEntry(key: path, value: types) in declarations.entries) {
      if (types.containsKey(name) &&
          !_ownsName(path, name, unit, units, uses, namesakes)) {
        return '$path declares $name, but the decision is '
            '${row.decision.name}${row.dart.isEmpty ? '' : ' as ${row.dart}'}';
      }
    }
  }
  switch (row.decision) {
    case InterfaceDecision.open:
      return null;
    case InterfaceDecision.contract || InterfaceDecision.value:
      if (own == null) {
        // A half-finished unit may not have it yet.
        return unit.status == UnitStatus.partial && row.dart.isNotEmpty
            ? null
            : '"${row.dart}" is not declared in ${unit.dart}';
      }
      if (row.decision == InterfaceDecision.contract) {
        return own == DartKind.contract
            ? null
            : '${row.dart} must be an abstract interface class';
      }
      return own == DartKind.value
          ? null
          : '${row.dart} must be a concrete class or a record';
    case InterfaceDecision.omitted:
      return null;
    case InterfaceDecision.merged:
      return declarations.values.any(
            (types) => types[row.dart] == DartKind.value,
          )
          ? null
          : 'no concrete class "${row.dart}" takes its place';
  }
}

/// Whether the Dart file [path] ports an interface or a class called [name] of
/// another upstream file than [current]: some names occur in several.
bool _ownsName(
  String path,
  String name,
  Unit current,
  List<Unit> units,
  InterfaceUses uses,
  Namesakes namesakes,
) => units.any(
  (unit) =>
      unit.upstream != current.upstream &&
      unit.dart == path &&
      ((uses[unit.upstream]?.keys.any((key) => key.split('.').last == name) ??
              false) ||
          (namesakes[unit.upstream]?.contains(name) ?? false)),
);
