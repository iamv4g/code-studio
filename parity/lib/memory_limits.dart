/// The memory that the port may take, as a share of what upstream takes.
library;

/// The part `memory` of `port/gates.json`. The names are `FILE: ROW`, as
/// `parity/bin/memory.dart` prints them.
class MemoryLimits({
  /// Above it, a row on the VM fails.
  required final double vm,

  /// The rows on the VM that have another limit than [vm].
  required final Map<String, double> vmRows,

  /// How far above its number in [webRows] a row may be without a warning.
  required final double webTolerance,

  /// What each row on the web took when the limits were agreed on.
  required final Map<String, double> webRows,
}) {
  factory fromJson(Map<String, Object?> json) {
    Map<String, double> rows(String name) => {
      for (final MapEntry(:key, :value)
          in (json[name]! as Map<String, Object?>).entries)
        key: (value! as num).toDouble(),
    };
    return MemoryLimits(
      vm: (json['vm']! as num).toDouble(),
      vmRows: rows('vmRows'),
      webTolerance: (json['webTolerance']! as num).toDouble(),
      webRows: rows('webRows'),
    );
  }

  /// Compares the shares that were measured with the limits.
  ///
  /// A row without a limit, or a limit without its row, is a failure too:
  /// otherwise a new name would take a row out of the check.
  ({List<String> failures, List<String> warnings}) check({
    required Map<String, double> vm,
    required Map<String, double> web,
  }) {
    String share(double value) => value.toStringAsFixed(3);
    return (
      failures: [
        for (final MapEntry(key: row, :value) in vm.entries)
          if (vmRows[row] ?? this.vm case final limit when !(value <= limit))
            '$row: the VM takes ${share(value)} of upstream, '
                'the limit is ${share(limit)}',
        for (final row in vmRows.keys)
          if (!vm.containsKey(row)) '$row: not measured on the VM',
        for (final row in webRows.keys)
          if (!web.containsKey(row)) '$row: not measured on the web',
        for (final row in web.keys)
          if (!webRows.containsKey(row)) '$row: no number for the web',
      ],
      warnings: [
        for (final MapEntry(key: row, :value) in web.entries)
          if (webRows[row] case final agreed?
              when !(value <= agreed * webTolerance))
            '$row: the web takes ${share(value)} of upstream, '
                'and took ${share(agreed)}',
      ],
    );
  }
}
