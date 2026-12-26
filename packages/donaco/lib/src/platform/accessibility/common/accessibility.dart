/// Whether a screen reader is used.
enum AccessibilitySupport {
  /// This should be the browser case where it is not known if a screen reader is
  /// attached or no.
  unknown,
  disabled,
  enabled;

  /// What the editor goes by, if the platform has [detected] this and the
  /// application says whether it [isScreenReaderOptimized].
  ///
  /// A screen reader can be detected while the application has turned the support
  /// off. That counts as disabled, so that editors without a setting honor it.
  factory of(
    AccessibilitySupport detected, {
    required bool isScreenReaderOptimized,
  }) => isScreenReaderOptimized
      ? .enabled
      : detected == .enabled
      ? .disabled
      : detected;
}
