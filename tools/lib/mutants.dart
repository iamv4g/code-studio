/// Creates small faults in Dart source, to test whether the tests notice.
library;

import 'dart:math';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';

/// One fault.
class Mutant {
  Mutant({
    required this.offset,
    required this.length,
    required this.replacement,
    required this.id,
    required this.line,
    required this.memberLines,
  });

  final int offset;
  final int length;
  final String replacement;

  /// Identifies the fault without line numbers, so that it survives edits
  /// elsewhere in the file.
  final String id;
  final int line;

  /// The first and the last line of the method, constructor, function or
  /// variable with the fault. Null if it is in none of them, for example in the
  /// value of an enum.
  final (int, int)? memberLines;

  String apply(String source) =>
      source.replaceRange(offset, offset + length, replacement);
}

const _operators = {
  '<': '<=',
  '<=': '<',
  '>': '>=',
  '>=': '>',
  '==': '!=',
  '!=': '==',
  '&&': '||',
  '||': '&&',
  '+': '-',
  '-': '+',
  '*': '~/',
  '~/': '*',
  '%': '~/',
  '&': '|',
  '|': '&',
  '<<': '>>',
  '>>': '<<',
  '>>>': '<<',
};

/// Calls that only matter for large values, which tests easily forget.
const _wraps = {'toSigned', 'toUnsigned'};

const _calls = {'min': 'max', 'max': 'min'};

/// Returns the faults that can be made in [source], in source order.
List<Mutant> createMutants(String source) {
  final result = parseString(content: source);
  final visitor = _MutantVisitor(source, result.lineInfo);
  result.unit.accept(visitor);
  final seen = <String, int>{};
  return [
    for (final (offset, length, replacement, id, line, memberLines)
        in visitor.found..sort((a, b) => a.$1.compareTo(b.$1)))
      Mutant(
        offset: offset,
        length: length,
        replacement: replacement,
        id: '$id #${seen.update(id, (n) => n + 1, ifAbsent: () => 1)}',
        line: line,
        memberLines: memberLines,
      ),
  ];
}

/// The faults of [mutants] in a member with one of the [changed] lines.
///
/// One that is in no member counts as changed with each change of its file.
List<Mutant> inChangedMembers(List<Mutant> mutants, Set<int> changed) => [
  for (final mutant in mutants)
    if (changed.isNotEmpty)
      if (mutant.memberLines case (final first, final last)?) ...[
        if (changed.any((line) => first <= line && line <= last)) mutant,
      ] else
        mutant,
];

/// The lines that a diff of one file, made with `--unified=0`, changes in its
/// new version.
///
/// Where it only removes lines, those are the lines before and after the gap.
Set<int> parseChangedLines(String diff) {
  final hunk = RegExp(r'^@@ -\S+ \+(\d+)(?:,(\d+))? @@', multiLine: true);
  return {
    for (final match in hunk.allMatches(diff))
      if ((int.parse(match[1]!), int.parse(match[2] ?? '1')) case (
        final start,
        final count,
      ))
        if (count == 0) ...[
          start,
          start + 1,
        ] else
          for (var line = start; line < start + count; line++) line,
  };
}

/// Whether a diff of a test file, made with `--unified=0`, takes away something
/// that a test may have checked: any line but an import, a comment or an empty
/// one.
bool removesFromTests(String diff) {
  final ignored = RegExp(r"^-\s*($|//|import ')");
  return diff
      .split('\n')
      .skipWhile((line) => !line.startsWith('@@'))
      .any((line) => line.startsWith('-') && !ignored.hasMatch(line));
}

/// Reads `port/ledger/equivalent_mutants.tsv`: the file and the [Mutant.id] of
/// each fault that cannot change the behavior.
List<(String, String)> parseExplainedMutants(String content) => [
  for (final line in content.split('\n').skip(1))
    if (line.isNotEmpty)
      switch (line.split('\t')) {
        [final file, final id, final reason] when reason.trim().isNotEmpty => (
          file,
          id,
        ),
        _ => throw FormatException('Expected file, fault and reason', line),
      },
];

/// The faults of [file] in [mutants] that have no row in [explained].
List<Mutant> withoutExplained(
  String file,
  List<Mutant> mutants,
  Set<(String, String)> explained,
) => [
  for (final mutant in mutants)
    if (!explained.contains((file, mutant.id))) mutant,
];

/// Finds the rows of [explained] that match no fault of their file, for example
/// because the code has changed or its member has another name.
///
/// [read] returns the source of a file, or null if there is no such file.
List<String> checkExplainedMutants(
  List<(String, String)> explained,
  String? Function(String file) read,
) {
  final faults = <String, Set<String>?>{};
  Set<String>? faultsOf(String file) => switch (read(file)) {
    final source? => {for (final mutant in createMutants(source)) mutant.id},
    null => null,
  };
  return [
    for (final (file, id) in explained)
      if (faults.putIfAbsent(file, () => faultsOf(file)) case final ids?) ...[
        if (!ids.contains(id))
          '$file: equivalent_mutants.tsv explains "$id", which is no fault of '
              'this file',
      ] else
        '$file: equivalent_mutants.tsv explains "$id", but there is no such '
            'file',
  ];
}

class _MutantVisitor extends RecursiveAstVisitor<void> {
  _MutantVisitor(this._source, this._lineInfo);

  final String _source;
  final LineInfo _lineInfo;
  final found = <(int, int, String, String, int, (int, int)?)>[];

  @override
  void visitBinaryExpression(BinaryExpression node) {
    final operator = node.operator;
    if (_operators[operator.lexeme] case final replacement?) {
      _add(node, operator.offset, operator.length, replacement);
    }
    super.visitBinaryExpression(node);
  }

  @override
  void visitBooleanLiteral(BooleanLiteral node) {
    _add(node, node.offset, node.length, '${!node.value}');
  }

  @override
  void visitIntegerLiteral(IntegerLiteral node) {
    if (node.value case final value?) {
      _add(node, node.offset, node.length, '${value + 1}');
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName;
    if (_calls[name.name] case final replacement?) {
      _add(node, name.offset, name.length, replacement);
    }
    final target = node.target;
    if (target != null && _wraps.contains(name.name)) {
      _add(node, target.end, node.end - target.end, '');
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    if (node.operator.lexeme == '!') {
      _add(node, node.operator.offset, 1, '');
    }
    super.visitPrefixExpression(node);
  }

  @override
  void visitIfStatement(IfStatement node) {
    if (node.caseClause == null) _negate(node.expression);
    super.visitIfStatement(node);
  }

  @override
  void visitConditionalExpression(ConditionalExpression node) {
    _negate(node.condition);
    super.visitConditionalExpression(node);
  }

  void _negate(Expression condition) {
    final text = _source.substring(condition.offset, condition.end);
    _add(condition, condition.offset, condition.length, '!($text)');
  }

  void _add(AstNode node, int offset, int length, String replacement) {
    final before = _source.substring(node.offset, node.end);
    final start = offset - node.offset;
    final after = before.replaceRange(start, start + length, replacement);
    String oneLine(String text) => text.replaceAll(RegExp(r'\s+'), ' ');
    int lineOf(int offset) => _lineInfo.getLocation(offset).lineNumber;
    final member = _memberOf(node);
    found.add((
      offset,
      length,
      replacement,
      '${member?.$1 ?? '?'}: ${oneLine(before)} => ${oneLine(after)}',
      lineOf(offset),
      member == null ? null : (lineOf(member.$2.offset), lineOf(member.$2.end)),
    ));
  }

  /// The name and the node of the member with [node].
  (String, AstNode)? _memberOf(AstNode node) {
    for (AstNode? at = node; at != null; at = at.parent) {
      switch (at) {
        case MethodDeclaration(:final name):
          return (name.lexeme, at);
        case ConstructorDeclaration(:final name):
          return (
            name == null ? 'constructor' : 'constructor.${name.lexeme}',
            at,
          );
        case FunctionDeclaration(:final name, parent: CompilationUnit()):
          return (name.lexeme, at);
        case VariableDeclaration(
          :final name,
          parent: VariableDeclarationList(
            parent: FieldDeclaration() || TopLevelVariableDeclaration(),
          ),
        ):
          return (name.lexeme, at);
      }
    }
    return null;
  }
}

/// Selects a share of the faults, so that several machines can try them.
///
/// `2/4` is the second quarter of the list. The parts `1/4` to `4/4` have each
/// fault once, and their sizes differ by one at most.
class Part {
  Part(this.number, this.count) {
    if (number < 1 || number > count) {
      throw ArgumentError('There is no part $number of $count');
    }
  }

  factory Part.parse(String text) {
    final [number, count] = text.split('/');
    return Part(int.parse(number), int.parse(count));
  }

  /// The parts for a list of [faults] faults: none for an empty list, and as
  /// many as give each about [_faultsPerPart], up to [_maximumParts].
  static List<Part> forFaults(int faults) {
    final count = min((faults / _faultsPerPart).ceil(), _maximumParts);
    return [
      for (var number = 1; number <= count; number++) Part(number, count),
    ];
  }

  /// A fault takes 10 to 19 seconds in CI, so that these take about 5 minutes.
  static const _faultsPerPart = 20;

  /// As many jobs as GitHub runs at the same time for this repository.
  static const _maximumParts = 20;

  final int number;
  final int count;

  @override
  String toString() => '$number/$count';

  /// The items of [all] in this part: neighbors, whose [cost] is about the same
  /// in each part. Without [cost] each item counts the same.
  ///
  /// The part of an item follows from the cost up to its end, so that each item
  /// is in exactly one part, whatever the costs are.
  List<T> of<T>(List<T> all, {int Function(T item)? cost}) {
    final costs = [for (final item in all) cost?.call(item) ?? 1];
    if (costs.any((cost) => cost < 1)) {
      throw ArgumentError('An item costs less than 1');
    }
    final total = costs.fold(0, (sum, cost) => sum + cost);
    final items = <T>[];
    var end = 0;
    for (final (index, item) in all.indexed) {
      end += costs[index];
      // Rounded up, so that the parts are 1 to [count].
      if ((end * count + total - 1) ~/ total == number) items.add(item);
    }
    return items;
  }
}
