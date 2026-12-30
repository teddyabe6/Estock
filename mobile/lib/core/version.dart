/// This build of the app: `version:` in pubspec.yaml, which the build turns
/// into the version people see and the build number Android compares.
///
/// Every request tells the server this, so the platform console can stop a
/// version that must not be used and ask its phones to update (see
/// [AppUpdate]).  test/app_update_test.dart fails when it and pubspec.yaml
/// disagree, so a release cannot go out saying the wrong thing.
const appVersion = '0.3.18+21';

/// What the platform says about this version of the app.
class AppUpdate {
  const AppUpdate({
    this.required = false,
    this.available = false,
    this.downloadUrl,
    this.latestVersion,
    this.dismissed = false,
  });

  factory AppUpdate.fromJson(Map<String, dynamic> json, {bool dismissed = false}) =>
      AppUpdate(
        required: json['update_required'] == true,
        available: json['update_available'] == true,
        downloadUrl: json['download_url'] as String?,
        latestVersion: json['latest_version'] as String?,
        dismissed: dismissed,
      );

  /// This version may not be used any more: nothing works until it is updated.
  final bool required;

  /// A newer version is out; this one still works.
  final bool available;

  /// Where to get the new version, when the platform has said.
  final String? downloadUrl;
  final String? latestVersion;

  /// Somebody said "not now" to the newer version, for as long as the app is open.
  final bool dismissed;

  /// Whether to mention the newer version on the home screen.
  bool get nudge => available && !required && !dismissed;

  AppUpdate copyWith({bool? required, String? downloadUrl, bool? dismissed}) => AppUpdate(
        required: required ?? this.required,
        available: available,
        downloadUrl: downloadUrl ?? this.downloadUrl,
        latestVersion: latestVersion,
        dismissed: dismissed ?? this.dismissed,
      );
}
