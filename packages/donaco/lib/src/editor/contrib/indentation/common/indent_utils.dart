/// How many spaces [indentation] stands for. A tab always counts as [tabSize],
/// also behind a space.
int getSpaceCount(String indentation, int tabSize) {
  var result = 0;
  for (var i = 0; i < indentation.length; i++) {
    result += indentation[i] == '\t' ? tabSize : 1;
  }
  return result;
}

/// An indentation as wide as [spaceCount] spaces, or none if that is negative.
String generateIndent(
  int spaceCount,
  int tabSize, {
  required bool insertSpaces,
}) {
  // Nothing times a negative number is still nothing.
  return insertSpaces
      ? ' ' * spaceCount
      : '\t' * (spaceCount ~/ tabSize) + ' ' * spaceCount.remainder(tabSize);
}
