import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'desktop_capture.dart';
import 'thread_organization.dart';

enum CaptureOrigin { draft, watch, relevant }

class CaptureRequest {
  const CaptureRequest({
    this.text = '',
    this.tags = const [],
    this.origin = CaptureOrigin.draft,
  });
  final String text;
  final List<String> tags;
  final CaptureOrigin origin;
}

abstract final class CaptureInput {
  static const maxTextLength = 4000;

  static CaptureRequest? fromUri(String raw) {
    if (raw.length > 20000) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme != 'ghostthread' ||
        uri.host != 'capture' ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      return null;
    }
    try {
      final values = uri.queryParametersAll;
      if (values.values.any((value) => value.length != 1)) return null;
      return fromText(
        values['text']?.single ?? '',
        tags: values['tags']?.single ?? '',
      );
    } on FormatException {
      return null;
    }
  }

  static CaptureRequest? fromText(
    String content, {
    String tags = '',
    CaptureOrigin origin = CaptureOrigin.draft,
  }) {
    if (content.length > maxTextLength || tags.length > 768) return null;
    final cleaned = content
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(
          RegExp(
            r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F-\x9F\u202A-\u202E\u2066-\u2069]',
          ),
          '',
        )
        .trim();
    if (cleaned.isEmpty && origin == CaptureOrigin.watch) return null;
    final cleanTags = tags
        .split(',')
        .map(ThreadOrganization.normalizeTag)
        .whereType<String>()
        .toSet()
        .take(20)
        .toList();
    return CaptureRequest(text: cleaned, tags: cleanTags, origin: origin);
  }

  static CaptureRequest? fromMessage(Object? raw) {
    if (raw is! Map) return null;
    final type = raw['type'];
    final value = raw['value'];
    if (value is! String) return null;
    return switch (type) {
      'link' => fromUri(value),
      'share' => fromText(value),
      'watch' => fromText(value, origin: CaptureOrigin.watch),
      'relevant' => const CaptureRequest(origin: CaptureOrigin.relevant),
      'capture' => fromText(value),
      _ => null,
    };
  }
}

class AutomationService {
  static const _channel = MethodChannel('ghostthread/automation');
  static const _desktop = MethodChannel('ghostthread/desktop');

  static bool get desktop =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.linux ||
        TargetPlatform.macOS ||
        TargetPlatform.windows => true,
        _ => false,
      };

  static Future<void> start(
    void Function(CaptureRequest) handle, {
    bool hotkey = true,
  }) async {
    if (kIsWeb) return;
    if (desktop) {
      try {
        await DesktopCapture.instance.start(
          () => handle(const CaptureRequest()),
          hotkey: hotkey,
        );
      } on Object {
        debugPrint('The desktop shortcut could not be registered.');
      }
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'receive') return;
      if (CaptureInput.fromMessage(call.arguments) case final request?) {
        handle(request);
      }
    });
    try {
      final pending = await _channel.invokeListMethod<Object?>('pending');
      for (final item in pending ?? const []) {
        if (CaptureInput.fromMessage(item) case final request?) handle(request);
      }
    } on MissingPluginException {
      return;
    }
  }

  static Future<void> setHotkey(bool enabled) async {
    if (!desktop) return;
    await DesktopCapture.instance.setHotkey(enabled);
  }

  static Future<void> endQuickCapture() async {
    if (!desktop) return;
    await DesktopCapture.instance.restore();
  }

  static Future<String?> activeApp() async =>
      desktop ? _desktop.invokeMethod<String>('activeApp') : null;
}
