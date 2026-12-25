/// A kind with parts between dots, each one more precise than the last, such
/// as `refactor.extract.function`.
extension type const HierarchicalKind(String value) {
  /// Matches nothing but itself and [empty].
  static const none = HierarchicalKind('@@none@@');

  /// Contains all kinds.
  static const empty = HierarchicalKind('');

  /// Whether [other] is this kind or a more precise one.
  bool contains(HierarchicalKind other) =>
      value.isEmpty ||
      other.value.startsWith(value) &&
          (other.value.length == value.length ||
              other.value.startsWith('.', value.length));

  /// Whether one of the two contains the other.
  bool intersects(HierarchicalKind other) =>
      contains(other) || other.contains(this);

  /// This kind with [part] behind it, which can have several parts itself.
  HierarchicalKind append(String part) =>
      HierarchicalKind(value.isEmpty ? part : '$value.$part');
}
