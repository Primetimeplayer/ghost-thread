import 'dart:convert';

import '../services/coarse_place.dart';
import 'context_template.dart';

/// How the app picks its light or dark theme.
enum AppThemeMode { system, light, dark }

/// User-tunable resurfacing settings, persisted in Hive as JSON.
class AppSettings {
  const AppSettings({
    this.matchSensitivity = defaultSensitivity,
    this.quietStartMinutes = 22 * 60,
    this.quietEndMinutes = 7 * 60,
    this.useTime = true,
    this.useBattery = true,
    this.useLocation = false,
    this.hidePreviews = true,
    this.resurface = true,
    this.learnResurfacing = true,
    this.backgroundResurfacing = false,
    this.dailyNotificationLimit = 3,
    this.voiceCapture = true,
    this.offlineTranscript = true,
    this.photoCapture = true,
    this.contextSearch = true,
    this.desktopHotkey = true,
    this.watchCapture = true,
    this.syncEnabled = false,
    this.lanSyncEnabled = false,
    this.sharedThreadsEnabled = false,
    this.suggestLinks = true,
    this.suggestTags = true,
    this.savedPlaces = const {},
    this.templates = const [],
    this.focusText = '',
    this.useDevice = true,
    this.themeMode = AppThemeMode.system,
    this.autoKillAfter90Days = false,
    this.installPromptDismissed = false,
  });

  static const double defaultSensitivity = 0.45;
  static const double minSensitivity = 0.2;
  static const double maxSensitivity = 0.8;

  /// Days without interaction before auto-kill may put a thread to rest.
  static const int autoKillAfterDays = 90;

  /// Minimum match score before a thread may be resurfaced.
  final double matchSensitivity;

  /// Quiet hours, stored as minutes past midnight.
  final int quietStartMinutes;
  final int quietEndMinutes;

  final bool useTime;
  final bool useBattery;
  final bool useLocation;
  final bool hidePreviews;
  final bool resurface;
  final bool learnResurfacing;
  final bool backgroundResurfacing;
  final int dailyNotificationLimit;
  final bool voiceCapture;
  final bool offlineTranscript;
  final bool photoCapture;
  final bool contextSearch;
  final bool desktopHotkey;
  final bool watchCapture;
  final bool syncEnabled;
  final bool lanSyncEnabled;
  final bool sharedThreadsEnabled;
  final bool suggestLinks;
  final bool suggestTags;
  final Map<String, String> savedPlaces;
  final List<ContextTemplate> templates;
  final String focusText;
  final bool useDevice;

  final AppThemeMode themeMode;

  /// When on, stale threads are marked inactive on launch/resume.
  final bool autoKillAfter90Days;

  /// Set once the user waves away the web install banner (web only).
  final bool installPromptDismissed;

  AppSettings copyWith({
    double? matchSensitivity,
    int? quietStartMinutes,
    int? quietEndMinutes,
    bool? useTime,
    bool? useBattery,
    bool? useLocation,
    bool? hidePreviews,
    bool? resurface,
    bool? learnResurfacing,
    bool? backgroundResurfacing,
    int? dailyNotificationLimit,
    bool? voiceCapture,
    bool? offlineTranscript,
    bool? photoCapture,
    bool? contextSearch,
    bool? desktopHotkey,
    bool? watchCapture,
    bool? syncEnabled,
    bool? lanSyncEnabled,
    bool? sharedThreadsEnabled,
    bool? suggestLinks,
    bool? suggestTags,
    Map<String, String>? savedPlaces,
    List<ContextTemplate>? templates,
    String? focusText,
    bool? useDevice,
    AppThemeMode? themeMode,
    bool? autoKillAfter90Days,
    bool? installPromptDismissed,
  }) {
    return AppSettings(
      matchSensitivity: matchSensitivity ?? this.matchSensitivity,
      quietStartMinutes: quietStartMinutes ?? this.quietStartMinutes,
      quietEndMinutes: quietEndMinutes ?? this.quietEndMinutes,
      useTime: useTime ?? this.useTime,
      useBattery: useBattery ?? this.useBattery,
      useLocation: useLocation ?? this.useLocation,
      hidePreviews: hidePreviews ?? this.hidePreviews,
      resurface: resurface ?? this.resurface,
      learnResurfacing: learnResurfacing ?? this.learnResurfacing,
      backgroundResurfacing:
          backgroundResurfacing ?? this.backgroundResurfacing,
      dailyNotificationLimit:
          dailyNotificationLimit ?? this.dailyNotificationLimit,
      voiceCapture: voiceCapture ?? this.voiceCapture,
      offlineTranscript: offlineTranscript ?? this.offlineTranscript,
      photoCapture: photoCapture ?? this.photoCapture,
      contextSearch: contextSearch ?? this.contextSearch,
      desktopHotkey: desktopHotkey ?? this.desktopHotkey,
      watchCapture: watchCapture ?? this.watchCapture,
      syncEnabled: syncEnabled ?? this.syncEnabled,
      lanSyncEnabled: lanSyncEnabled ?? this.lanSyncEnabled,
      sharedThreadsEnabled: sharedThreadsEnabled ?? this.sharedThreadsEnabled,
      suggestLinks: suggestLinks ?? this.suggestLinks,
      suggestTags: suggestTags ?? this.suggestTags,
      savedPlaces: savedPlaces ?? this.savedPlaces,
      templates: templates ?? this.templates,
      focusText: focusText ?? this.focusText,
      useDevice: useDevice ?? this.useDevice,
      themeMode: themeMode ?? this.themeMode,
      autoKillAfter90Days: autoKillAfter90Days ?? this.autoKillAfter90Days,
      installPromptDismissed:
          installPromptDismissed ?? this.installPromptDismissed,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'matchSensitivity': matchSensitivity,
      'quietStartMinutes': quietStartMinutes,
      'quietEndMinutes': quietEndMinutes,
      'useTime': useTime,
      'useBattery': useBattery,
      'useLocation': useLocation,
      'hidePreviews': hidePreviews,
      'resurface': resurface,
      'learnResurfacing': learnResurfacing,
      'backgroundResurfacing': backgroundResurfacing,
      'dailyNotificationLimit': dailyNotificationLimit,
      'voiceCapture': voiceCapture,
      'offlineTranscript': offlineTranscript,
      'photoCapture': photoCapture,
      'contextSearch': contextSearch,
      'desktopHotkey': desktopHotkey,
      'watchCapture': watchCapture,
      'syncEnabled': syncEnabled,
      'lanSyncEnabled': lanSyncEnabled,
      'sharedThreadsEnabled': sharedThreadsEnabled,
      'suggestLinks': suggestLinks,
      'suggestTags': suggestTags,
      'savedPlaces': savedPlaces,
      'templates': templates.map((template) => template.toMap()).toList(),
      'focusText': focusText,
      'useDevice': useDevice,
      'themeMode': themeMode.name,
      'autoKillAfter90Days': autoKillAfter90Days,
      'installPromptDismissed': installPromptDismissed,
    };
  }

  factory AppSettings.fromMap(Map<String, dynamic> map) {
    return AppSettings(
      matchSensitivity:
          (map['matchSensitivity'] as num?)?.toDouble() ?? defaultSensitivity,
      quietStartMinutes: map['quietStartMinutes'] as int? ?? 22 * 60,
      quietEndMinutes: map['quietEndMinutes'] as int? ?? 7 * 60,
      useTime: map['useTime'] as bool? ?? true,
      useBattery: map['useBattery'] as bool? ?? true,
      useLocation: map['useLocation'] as bool? ?? false,
      hidePreviews: map['hidePreviews'] as bool? ?? true,
      resurface: map['resurface'] as bool? ?? true,
      learnResurfacing: map['learnResurfacing'] as bool? ?? true,
      backgroundResurfacing: map['backgroundResurfacing'] as bool? ?? false,
      dailyNotificationLimit: (map['dailyNotificationLimit'] as int? ?? 3)
          .clamp(1, 12),
      voiceCapture: map['voiceCapture'] as bool? ?? true,
      offlineTranscript: map['offlineTranscript'] as bool? ?? true,
      photoCapture: map['photoCapture'] as bool? ?? true,
      contextSearch: map['contextSearch'] as bool? ?? true,
      desktopHotkey: map['desktopHotkey'] as bool? ?? true,
      watchCapture: map['watchCapture'] as bool? ?? true,
      syncEnabled: map['syncEnabled'] as bool? ?? false,
      lanSyncEnabled: map['lanSyncEnabled'] as bool? ?? false,
      sharedThreadsEnabled: map['sharedThreadsEnabled'] as bool? ?? false,
      suggestLinks: map['suggestLinks'] as bool? ?? true,
      suggestTags: map['suggestTags'] as bool? ?? true,
      savedPlaces: {
        for (final entry in (map['savedPlaces'] as Map? ?? const {}).entries)
          if (CoarsePlace.isValid(entry.key) && entry.value is String)
            entry.key as String: entry.value as String,
      },
      templates: [
        for (final entry in map['templates'] as List? ?? const [])
          ContextTemplate.fromMap(Map<String, dynamic>.from(entry as Map)),
      ],
      focusText: map['focusText'] as String? ?? '',
      useDevice: map['useDevice'] as bool? ?? true,
      themeMode: AppThemeMode.values.firstWhere(
        (mode) => mode.name == map['themeMode'],
        orElse: () => AppThemeMode.system,
      ),
      autoKillAfter90Days: map['autoKillAfter90Days'] as bool? ?? false,
      installPromptDismissed: map['installPromptDismissed'] as bool? ?? false,
    );
  }

  String toJson() => jsonEncode(toMap());

  factory AppSettings.fromJson(String json) {
    return AppSettings.fromMap(jsonDecode(json) as Map<String, dynamic>);
  }

  /// Whether [time] falls inside quiet hours. Handles ranges past midnight.
  bool isQuietAt(DateTime time) {
    if (quietStartMinutes == quietEndMinutes) {
      return false;
    }

    final minutes = time.hour * 60 + time.minute;
    if (quietStartMinutes < quietEndMinutes) {
      return minutes >= quietStartMinutes && minutes < quietEndMinutes;
    }
    return minutes >= quietStartMinutes || minutes < quietEndMinutes;
  }
}
