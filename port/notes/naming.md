# Naming

Names follow upstream, except:

- **A static that shares its name with an instance member gets the suffix `Of`:** `range.isEmpty()` and `Range.isEmptyOf(range)`. Dart does not allow both in one class. A static without such a clash keeps its name, as `Range.areIntersecting` does. Agreed with the owner on 2026-12-22.
- **`with` becomes `copyWith`.** It is a reserved word.
- **`toJSON` becomes `toJson`**, which `jsonEncode` calls.
- Files are in snake case.
