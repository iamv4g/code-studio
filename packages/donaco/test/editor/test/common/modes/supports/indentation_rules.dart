import 'package:donaco/src/editor/common/languages/language_configuration.dart';

// Upstream has the rules of more languages, for tests that it skips.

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

final rubyIndentationRules = IndentationRule(
  decreaseIndentPattern: RegExp(
    r'^\s*([}\]]([,)]?\s*(#|$)|\.[a-zA-Z_]\w*\b)|(end|rescue|ensure|else|elsif)\b|(in|when)\s)',
  ),
  increaseIndentPattern: RegExp(
    r'^\s*((begin|class|(private|protected)\s+def|def|else|elsif|ensure|for|if|module|rescue|unless|until|when|in|while|case)|([^#]*\sdo\b)|([^#]*=\s*(case|if|unless)))\b([^#\{;]|(\"|'
    "'"
    r'|\/).*\4)*(#.*)?$',
  ),
);

final phpIndentationRules = IndentationRule(
  increaseIndentPattern: RegExp(
    r'({(?!.*}).*|\(|\[|((else(\s)?)?if|else|for(each)?|while|switch|case).*:)\s*((\/[/*].*|)?$|\?>)',
  ),
  decreaseIndentPattern: RegExp(
    r'^(.*\*\/)?\s*((\})|(\)+[;,])|(\]\)*[;,])|\b(else:)|\b((end(if|for(each)?|while|switch));))',
  ),
);

final vbIndentationRules = IndentationRule(
  // Decrease indent when line starts with End <keyword>, Else, ElseIf, Case, Catch, Finally, Loop, Next, Wend, Until
  decreaseIndentPattern: RegExp(
    r'^\s*((End\s+(If|Sub|Function|Class|Module|Enum|Structure|Interface|Namespace|With|Select|Try|While|For|Property|Get|Set|SyncLock|Using|AddHandler|RaiseEvent|RemoveHandler|Event|Operator))|Else|ElseIf|Case|Catch|Finally|Loop|Next|Wend|Until)\b',
    caseSensitive: false,
  ),
  // Increase indent after lines with block-starting keywords (Sub, Function, Class, Module, If...Then, etc.)
  // Both alternatives are anchored to start of line with ^\s*
  increaseIndentPattern: RegExp(
    r"^\s*((If|ElseIf).*Then(?!.*End\s+If)\s*(('|REM).*)?|(Else|While|For|Do|Select\s+Case|Case|Sub|Function|Class|Module|Enum|Structure|Interface|Namespace|With|Try|Catch|Finally|SyncLock|Using|Property|Get|Set|AddHandler|RaiseEvent|RemoveHandler|Event|Operator)\b(?!.*\bEnd\s+(If|Sub|Function|Class|Module|Enum|Structure|Interface|Namespace|With|Select|Try|While|For|Property|Get|Set|SyncLock|Using|AddHandler|RaiseEvent|RemoveHandler|Event|Operator)\b).*(('|REM).*)?)$",
    caseSensitive: false,
  ),
);
