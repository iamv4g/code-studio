import 'package:donaco/src/editor/common/languages/language_configuration.dart';

// Upstream has the rules of more languages, for tests that are not ported yet.

final javascriptOnEnterRules = [
  OnEnterRule(
    // e.g. /** | */
    beforeText: RegExp(r'^\s*\/\*\*(?!\/)([^\*]|\*(?!\/))*$'),
    afterText: RegExp(r'^\s*\*\/$'),
    action: const EnterAction(indentAction: .indentOutdent, appendText: ' * '),
  ),
  OnEnterRule(
    // e.g. /** ...|
    beforeText: RegExp(r'^\s*\/\*\*(?!\/)([^\*]|\*(?!\/))*$'),
    action: const EnterAction(indentAction: .none, appendText: ' * '),
  ),
  OnEnterRule(
    // e.g.  * ...|
    beforeText: RegExp(r'^(\t|[ ])*[ ]\*([ ]([^\*]|\*(?!\/))*)?$'),
    previousLineText: RegExp(r'(?=^(\s*(\/\*\*|\*)).*)(?=(?!(\s*\*\/)))'),
    action: const EnterAction(indentAction: .none, appendText: '* '),
  ),
  OnEnterRule(
    // e.g.  */|
    beforeText: RegExp(r'^(\t|[ ])*[ ]\*\/\s*$'),
    action: const EnterAction(indentAction: .none, removeText: 1),
  ),
  OnEnterRule(
    // e.g.  *-----*/|
    beforeText: RegExp(r'^(\t|[ ])*[ ]\*[^/]*\*\/\s*$'),
    action: const EnterAction(indentAction: .none, removeText: 1),
  ),
  OnEnterRule(
    beforeText: RegExp(r'^\s*(\bcase\s.+:|\bdefault:)$'),
    afterText: RegExp(r'^(?!\s*(\bcase\b|\bdefault\b))'),
    action: const EnterAction(indentAction: .indent),
  ),
  OnEnterRule(
    previousLineText: RegExp(
      r'^\s*(((else ?)?if|for|while)\s*\(.*\)\s*|else\s*)$',
    ),
    beforeText: RegExp(r'^\s+([^{i\s]|i(?!f\b))'),
    action: const EnterAction(indentAction: .outdent),
  ),
  // Indent when pressing enter from inside ()
  OnEnterRule(
    beforeText: RegExp(r'^.*\([^\)]*$'),
    afterText: RegExp(r'^\s*\).*$'),
    action: const EnterAction(indentAction: .indentOutdent, appendText: '\t'),
  ),
  // Indent when pressing enter from inside {}
  OnEnterRule(
    beforeText: RegExp(r'^.*\{[^\}]*$'),
    afterText: RegExp(r'^\s*\}.*$'),
    action: const EnterAction(indentAction: .indentOutdent, appendText: '\t'),
  ),
  // Indent when pressing enter from inside []
  OnEnterRule(
    beforeText: RegExp(r'^.*\[[^\]]*$'),
    afterText: RegExp(r'^\s*\].*$'),
    action: const EnterAction(indentAction: .indentOutdent, appendText: '\t'),
  ),
];
