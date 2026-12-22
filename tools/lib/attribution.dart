/// Finds lines that credit an AI assistant, which this repository forbids in
/// commits and pull requests.
library;

final _patterns = <RegExp>[
  RegExp(
    r'^\s*(co-authored-by|signed-off-by|author|assisted-by)\s*:.*\b(claude|anthropic|copilot|codex|chatgpt|openai|gemini|cursor)\b',
    caseSensitive: false,
  ),
  RegExp(
    r'\b(generated|written|created|authored|made)\s+(with|by|using)\s+\W*(claude|anthropic|copilot|codex|chatgpt|openai|gemini|an? ai\b|ai\b)',
    caseSensitive: false,
  ),
  RegExp('\u{1F916}', unicode: true),
];

/// Returns the lines of [message] that carry an AI attribution.
List<String> findAttributions(String message) => [
  for (final line in message.split('\n'))
    if (_patterns.any((pattern) => pattern.hasMatch(line))) line.trim(),
];
