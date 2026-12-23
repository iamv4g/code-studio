/// Decides if two values are equal.
typedef EqualityComparer<T> = bool Function(T a, T b);

/// Compares as `===` of JavaScript: numbers, strings and booleans by value,
/// all else by identity.
///
/// `identical` is not enough: two strings with the same text need not be
/// identical, a method taken from an object is another function each time, and
/// `double.nan` is identical to itself. Whether two records are identical is
/// left open by Dart, so that records need another comparison.
bool strictEquals(Object? a, Object? b) => identical(a, b)
    ? a is! double || !a.isNaN
    : (a is num || a is String || a is bool || a is Function) && a == b;
