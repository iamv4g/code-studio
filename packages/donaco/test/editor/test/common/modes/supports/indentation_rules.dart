import 'package:donaco/src/editor/common/languages/language_configuration.dart';

// Upstream has the rules of more languages, for tests that are not ported yet.

final javascriptIndentationRules = IndentationRule(
  decreaseIndentPattern: RegExp(r'^((?!.*?\/\*).*\*\/)?\s*[\}\]\)].*$'),
  increaseIndentPattern: RegExp(
    r'^((?!\/\/).)*(\{([^}"'
    "'"
    r'`]*|(\t|[ ])*\/\/.*)|\([^)"'
    "'"
    r'`]*|\[[^\]"'
    "'"
    r'`]*)$',
  ),
  // e.g.  * ...| or */| or *-----*/|
  unIndentedLinePattern: RegExp(
    r'^(\t|[ ])*[ ]\*[^/]*\*\/\s*$|^(\t|[ ])*[ ]\*\/\s*$|'
    r'^(\t|[ ])*[ ]\*([ ]([^\*]|\*(?!\/))*)?$',
  ),
  indentNextLinePattern: RegExp(
    r'^((.*=>\s*)|((.*[^\w]+|\s*)(if|while|for)\s*\(.*\)\s*))$',
  ),
);
