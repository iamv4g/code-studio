# Naming

Names follow upstream, except:

- **A static that shares its name with an instance member gets the suffix `Of`:** `range.isEmpty()` and `Range.isEmptyOf(range)`. Dart does not allow both in one class. A static without such a clash keeps its name, as `Range.areIntersecting` does. Agreed with the owner on 2026-12-22.
- **`with` becomes `copyWith`.** It is a reserved word.
- **`toJSON` becomes `toJson`**, which `jsonEncode` calls.
- Files are in snake case.
- **Constants and enum members are in lower camel case**, as Dart's lints require: `RGBA8.Empty` is `RGBA8.empty`, `SelectionDirection.LTR` is `SelectionDirection.ltr`, `EDITOR_MODEL_DEFAULTS` is `editorModelDefaults`.
- **A member with a leading underscore that other files use loses it:** `RGBA8._clamp` is `RGBA8.clamp`. In Dart it would be private to its file.
- `_...Brand` fields are left out: Dart types are nominal.
- **`CharCode` keeps upstream's names**, against the lint: `A` and `a` would become the same name.
