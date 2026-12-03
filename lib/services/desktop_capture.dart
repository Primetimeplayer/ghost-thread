import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

class DesktopCapture with TrayListener, WindowListener {
  DesktopCapture._();
  static final instance = DesktopCapture._();

  late final _hotkey = HotKey(
    identifier: 'ghostthread-quick-capture',
    key: PhysicalKeyboardKey.keyG,
    modifiers: [
      defaultTargetPlatform == TargetPlatform.macOS
          ? HotKeyModifier.meta
          : HotKeyModifier.control,
      HotKeyModifier.shift,
    ],
    scope: HotKeyScope.system,
  );
  VoidCallback? _open;
  Rect? _originalBounds;
  bool _opening = false;
  bool _configured = false;

  Future<void> start(VoidCallback open, {required bool hotkey}) async {
    _open = open;
    await windowManager.ensureInitialized();
    await windowManager.setTitle('GhostThread');
    try {
      final icon = defaultTargetPlatform == TargetPlatform.windows
          ? 'assets/desktop/tray.ico'
          : 'assets/desktop/tray.png';
      await trayManager.setIcon(icon);
      await trayManager.setToolTip('GhostThread');
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: 'capture', label: 'Capture thought'),
            MenuItem(key: 'quit', label: 'Quit GhostThread'),
          ],
        ),
      );
      if (!_configured) {
        trayManager.addListener(this);
        windowManager.addListener(this);
        await windowManager.setPreventClose(true);
      }
      _configured = true;
    } on Object {
      debugPrint('The desktop tray is unavailable.');
    }
    await setHotkey(hotkey);
  }

  Future<void> setHotkey(bool enabled) async {
    if (enabled) {
      await hotKeyManager.register(
        _hotkey,
        keyDownHandler: (_) => unawaited(_capture()),
      );
    } else {
      await hotKeyManager.unregister(_hotkey);
    }
  }

  Future<void> _capture() async {
    if (_opening || _originalBounds != null || _open == null) return;
    _opening = true;
    try {
      _originalBounds = await windowManager.getBounds();
      await windowManager.setSize(const Size(460, 420));
      await windowManager.show();
      await windowManager.focus();
      _open?.call();
    } on Object {
      await restore();
    } finally {
      _opening = false;
    }
  }

  Future<void> restore() async {
    final original = _originalBounds;
    _originalBounds = null;
    if (original != null) await windowManager.setBounds(original);
  }

  @override
  void onTrayIconMouseDown() => unawaited(_capture());

  @override
  void onTrayIconRightMouseDown() => unawaited(trayManager.popUpContextMenu());

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'capture') unawaited(_capture());
    if (menuItem.key == 'quit') unawaited(windowManager.destroy());
  }

  @override
  void onWindowClose() => unawaited(windowManager.hide());
}
