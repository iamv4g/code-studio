/// JavaScript's `Number.MAX_SAFE_INTEGER`, which upstream passes for "as far as
/// possible".
const int kMaxSafeInteger = 9007199254740991; // 2^53 - 1

/// Writes [value] as JavaScript does: `1`, not `1.0`.
///
/// `double.toString` differs between the VM and the web for whole numbers.
String formatJsNumber(double value) {
  if (value == 0) return '0'; // Also for -0.0.
  final text = value.toString();
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}
