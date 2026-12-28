// Measures how upstream uses the interfaces it declares.
//
// Usage: node parity/interfaces.mjs < request.json
//
// The request has `root`, the directory of the sources, `units`, the files
// whose interfaces are measured, and `skipped`, files that do not count as
// users. `tools/scan_interfaces.dart` writes it.
//
// TypeScript accepts any value with the right members, declared or not, so a
// search for `implements` misses most of what an interface accepts. This asks
// the compiler for every expression where an interface is expected. It does
// not see a type that only reaches the interface inside another named type.

import { readFileSync } from 'node:fs';
import { join, relative, sep } from 'node:path';
import ts from 'typescript';

const { root, units, skipped } = JSON.parse(readFileSync(0, 'utf8'));
// As TypeScript names the files, also on Windows
const absolute = (path) => join(root, path).replaceAll(sep, '/');
const inScope = new Set(units.map(absolute));
const ignored = new Set(skipped.map(absolute));

const program = ts.createProgram([...inScope], {
  target: ts.ScriptTarget.ES2024,
  module: ts.ModuleKind.NodeNext,
  moduleResolution: ts.ModuleResolutionKind.NodeNext,
  lib: ['lib.es2024.d.ts', 'lib.esnext.disposable.d.ts', 'lib.dom.d.ts', 'lib.dom.iterable.d.ts'],
  strict: true,
  experimentalDecorators: true,
  useDefineForClassFields: false,
  skipLibCheck: true,
  noEmit: true,
  types: [],
});
const checker = program.getTypeChecker();

for (const file of inScope) {
  if (!program.getSourceFile(file)) throw new Error(`Cannot read ${file}`);
}

/** symbol -> what is known about the interface */
const interfaces = new Map();

/** path -> the names of the classes that the file declares at its top */
const classes = new Map();

function visit(file, callback) {
  const walk = (node) => {
    callback(node, file);
    ts.forEachChild(node, walk);
  };
  walk(file);
}

const resolve = (symbol) =>
  symbol && symbol.flags & ts.SymbolFlags.Alias
    ? checker.getAliasedSymbol(symbol)
    : symbol;

for (const path of units) {
  classes.set(
    path,
    program.getSourceFile(absolute(path)).statements
      .filter((node) => ts.isClassDeclaration(node) && node.name)
      .map((node) => node.name.text),
  );
  visit(program.getSourceFile(absolute(path)), (node) => {
    if (!ts.isInterfaceDeclaration(node)) return;
    const symbol = checker.getSymbolAtLocation(node.name);
    if (interfaces.has(symbol)) return;
    let name = node.name.text;
    for (let p = node.parent; p; p = p.parent) {
      if (ts.isModuleDeclaration(p)) name = `${p.name.text}.${name}`;
    }
    const type = checker.getDeclaredTypeOfSymbol(symbol);
    const members = type.getProperties();
    const methods = members.filter((m) => m.flags & ts.SymbolFlags.Method);
    interfaces.set(symbol, {
      path,
      name,
      members: members.length,
      methods: methods.length + type.getCallSignatures().length,
      implementers: new Set(),
      anonymous: 0,
      pair: new Map(),
      others: new Map(),
    });
  });
}

const known = new Map();

/** Every class and interface that `symbol` names after extends or implements. */
function ancestors(symbol) {
  if (known.has(symbol)) return known.get(symbol);
  const result = new Set();
  known.set(symbol, result);
  for (const declaration of symbol.declarations ?? []) {
    for (const clause of declaration.heritageClauses ?? []) {
      for (const entry of clause.types) {
        const direct = resolve(checker.getTypeAtLocation(entry).symbol);
        if (!direct) continue;
        result.add(direct);
        for (const further of ancestors(direct)) result.add(further);
      }
    }
  }
  return result;
}

const isAnonymous = (symbol) => !symbol || symbol.name.startsWith('__');

function location(node) {
  const file = node.getSourceFile();
  const { line } = file.getLineAndCharacterOfPosition(node.getStart());
  return `${relative(root, file.fileName)}:${line + 1}`;
}

const parts = (type) => (type.isUnion() ? type.types : [type]);

/** The arguments of generic types such as the element type of an array. */
const argumentsOf = (type) =>
  type.flags & ts.TypeFlags.Object && type.objectFlags & ts.ObjectFlags.Reference
    ? checker.getTypeArguments(type)
    : [];

const isArray = (type) => checker.isArrayType(type) || checker.isTupleType(type);

function record(source, expected, node, depth = 0) {
  if (depth > 3) return;
  for (const target of parts(expected)) {
    const entry = interfaces.get(resolve(target.symbol));
    for (let actual of parts(source)) {
      if (actual.flags & ts.TypeFlags.TypeParameter) {
        actual = checker.getBaseConstraintOfType(actual) ?? actual;
      }
      if (entry) add(entry, resolve(target.symbol), target, actual, node);
      if (actual === target) continue;
      const [have, want] = [argumentsOf(actual), argumentsOf(target)];
      if (isArray(actual) && want.length === 1) {
        for (const element of have) record(element, want[0], node, depth + 1);
      } else if (actual.target && actual.target === target.target) {
        want.forEach((type, i) => record(have[i], type, node, depth + 1));
      }
    }
  }
}

function add(entry, symbol, target, actual, node) {
  if (!(actual.flags & (ts.TypeFlags.Object | ts.TypeFlags.Intersection))) return;
  if (!checker.isTypeAssignableTo(actual, target)) return;
  const members = actual.isIntersection() ? actual.types : [actual];
  const symbols = members.map((member) => resolve(member.symbol));
  if (symbols.some((s) => s && (s === symbol || ancestors(s).has(symbol)))) return;
  if (symbols.every(isAnonymous)) {
    entry.anonymous++;
    return;
  }
  const named = symbols.find((s) => !isAnonymous(s));
  const isPair = (s) =>
    s.flags & ts.SymbolFlags.Class && `I${s.name}` === symbol.name;
  const group = [named, ...ancestors(named)].some(isPair) ? entry.pair : entry.others;
  if (!group.has(named.name)) group.set(named.name, new Set());
  group.get(named.name).add(location(node));
}

/** Expressions that only pass on the value of an expression inside them. */
const passesOn = (node) =>
  ts.isParenthesizedExpression(node) ||
  ts.isNonNullExpression(node) ||
  ts.isConditionalExpression(node) ||
  ts.isSpreadElement(node) ||
  (ts.isBinaryExpression(node) &&
    [
      ts.SyntaxKind.BarBarToken,
      ts.SyntaxKind.QuestionQuestionToken,
      ts.SyntaxKind.CommaToken,
    ].includes(node.operatorToken.kind));

for (const file of program.getSourceFiles()) {
  if (file.isDeclarationFile || ignored.has(file.fileName)) continue;
  visit(file, (node) => {
    if (ts.isClassLike(node)) {
      const symbol = checker.getTypeAtLocation(node).symbol;
      for (const ancestor of ancestors(symbol)) {
        interfaces.get(ancestor)?.implementers.add(node.name?.text ?? '(anonymous)');
      }
    }
    if (!ts.isExpression(node) || passesOn(node)) return;
    const expected = checker.getContextualType(node);
    if (expected) record(checker.getTypeAtLocation(node), expected, node);
  });
}

const sorted = (values) => [...values].sort();
const places = (group) =>
  Object.fromEntries(sorted(group.keys()).map((k) => [k, sorted(group.get(k))]));
const result = Object.fromEntries(units.map((path) => [path, {}]));
for (const { path, name, implementers, pair, others, ...counts } of interfaces.values()) {
  result[path][name] = {
    ...counts,
    implementers: sorted(implementers),
    pair: places(pair),
    others: places(others),
  };
}
// A class that merges with an interface of its own file is that interface.
const names = new Set([...interfaces.values()].map(({ name }) => name.split('.').at(-1)));
const namesakes = Object.fromEntries(
  [...classes]
    .map(([path, own]) => [
      path,
      sorted(own.filter((name) => names.has(name) && !(name in result[path]))),
    ])
    .filter(([, own]) => own.length > 0),
);
process.stdout.write(JSON.stringify({ interfaces: result, namesakes }));
