/// Color scheme used by the OS and by color themes.
///
/// Upstream calls it `ColorScheme`, as Flutter does with another type.
enum EditorColorScheme {
  dark,
  light,
  highContrastDark,
  highContrastLight;

  bool get isHighContrast =>
      this == .highContrastDark || this == .highContrastLight;

  bool get isDark => this == .dark || this == .highContrastDark;
}
