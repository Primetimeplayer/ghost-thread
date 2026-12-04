import 'package:battery_plus/battery_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../models/app_settings.dart';
import 'automation_service.dart';
import 'coarse_place.dart';
import 'storage_service.dart';

abstract final class ContextKeys {
  static const hour = 'hour';
  static const weekday = 'weekday';
  static const isWeekend = 'isWeekend';
  static const timeZoneOffsetMinutes = 'timeZoneOffsetMinutes';
  static const timeZoneName = 'timeZoneName';
  static const platform = 'platform';
  static const deviceModel = 'deviceModel';
  static const activeApp = 'activeApp';
  static const batteryLevel = 'batteryLevel';
  static const batteryState = 'batteryState';
  static const place = CoarsePlace.key;
}

class ContextService {
  ContextService({
    required this.storage,
    Battery? battery,
    DeviceInfoPlugin? deviceInfo,
    DateTime Function()? clock,
  }) : _battery = battery ?? Battery(),
       _deviceInfo = deviceInfo ?? DeviceInfoPlugin(),
       _clock = clock ?? DateTime.now;

  final StorageService storage;
  final Battery _battery;
  final DeviceInfoPlugin _deviceInfo;
  final DateTime Function() _clock;
  static const _fixKey = 'coarse_fix';
  static const _lookupKey = 'coarse_lookup_at';
  static const fixLifetime = Duration(minutes: 15);

  static bool get supportsLocation =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<Map<String, dynamic>> captureContext({
    required AppSettings settings,
    bool refreshLocation = false,
  }) async {
    final now = _clock();
    final signals = await Future.wait([
      if (settings.useBattery) _batteryContext(),
      if (settings.useDevice) _deviceContext(),
      if (settings.useLocation && supportsLocation)
        _locationContext(refresh: refreshLocation),
    ]);
    return <String, dynamic>{
      if (settings.useTime) ...{
        ContextKeys.hour: now.hour,
        ContextKeys.weekday: now.weekday,
        ContextKeys.isWeekend: now.weekday >= DateTime.saturday,
        ContextKeys.timeZoneOffsetMinutes: now.timeZoneOffset.inMinutes,
        ContextKeys.timeZoneName: now.timeZoneName,
      },
      for (final signal in signals) ...signal,
    };
  }

  Future<Map<String, dynamic>> _batteryContext() async {
    try {
      final level = await _battery.batteryLevel;
      final state = await _battery.batteryState;
      return {
        ContextKeys.batteryLevel: level,
        if (state != BatteryState.unknown) ContextKeys.batteryState: state.name,
      };
    } on Object {
      return {};
    }
  }

  Future<Map<String, dynamic>> _deviceContext() async {
    final platform = kIsWeb ? 'web' : defaultTargetPlatform.name;
    String? model;
    String? activeApp;
    try {
      if (kIsWeb) {
        model = (await _deviceInfo.webBrowserInfo).browserName.name;
      } else {
        switch (defaultTargetPlatform) {
          case TargetPlatform.android:
            final info = await _deviceInfo.androidInfo;
            model = '${info.manufacturer} ${info.model}'.trim();
          case TargetPlatform.iOS:
            model = (await _deviceInfo.iosInfo).utsname.machine;
          case TargetPlatform.macOS:
            model = (await _deviceInfo.macOsInfo).model;
          case TargetPlatform.windows:
            model = (await _deviceInfo.windowsInfo).productName;
          case TargetPlatform.linux:
            model = (await _deviceInfo.linuxInfo).id;
          default:
            break;
        }
      }
      if (AutomationService.desktop) {
        activeApp = await AutomationService.activeApp();
      }
    } on Object {
      // The OS remains a usable signal when its device model is unavailable.
    }
    return {
      ContextKeys.platform: platform,
      if (activeApp != null && activeApp.isNotEmpty)
        ContextKeys.activeApp: activeApp,
      if (model != null && model.isNotEmpty) ContextKeys.deviceModel: model,
    };
  }

  /// Called exclusively from the Location control in Settings.
  Future<bool> requestLocationAccess() async {
    if (!supportsLocation || !await Geolocator.isLocationServiceEnabled()) {
      return false;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (!_granted(permission)) return false;
    await _locationContext(refresh: true);
    return true;
  }

  Future<void> clearLocation() =>
      storage.metadata((box) => box.deleteAll([_fixKey, _lookupKey]));

  Future<Map<String, dynamic>> _locationContext({required bool refresh}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled() ||
          !_granted(await Geolocator.checkPermission())) {
        return {};
      }
      final now = _clock();
      final cached = await storage.metadata((box) async {
        final fix = box.get(_fixKey);
        final captured = fix is Map
            ? DateTime.tryParse(fix['at'] as String? ?? '')
            : null;
        final lastLookup = DateTime.tryParse(
          box.get(_lookupKey) as String? ?? '',
        );
        final fresh =
            captured != null &&
            !captured.isAfter(now) &&
            now.difference(captured) < fixLifetime;
        final mayRefresh =
            refresh &&
            !fresh &&
            (lastLookup == null ||
                lastLookup.isAfter(now) ||
                now.difference(lastLookup) >= fixLifetime);
        if (mayRefresh) await box.put(_lookupKey, now.toIso8601String());
        return (
          hash: fresh ? (fix as Map)['hash'] as String? : null,
          refresh: mayRefresh,
        );
      });
      if (cached.hash case final hash?) return {ContextKeys.place: hash};
      if (!cached.refresh) return {};
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.lowest,
          timeLimit: Duration(seconds: 3),
        ),
      );
      final hash = CoarsePlace.encode(position.latitude, position.longitude);
      if (hash == null) return {};
      await storage.metadata((box) async {
        if (box.get(_lookupKey) != now.toIso8601String()) return;
        await box.put(_fixKey, {'hash': hash, 'at': now.toIso8601String()});
      });
      return {ContextKeys.place: hash};
    } on Object {
      return {};
    }
  }

  static bool _granted(LocationPermission permission) =>
      permission == LocationPermission.whileInUse ||
      permission == LocationPermission.always;
}
