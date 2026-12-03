#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "resource.h"

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  desktop_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "ghostthread/desktop",
      &flutter::StandardMethodCodec::GetInstance());
  desktop_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "hotkey") {
      UnregisterHotKey(GetHandle(), 1);
      const auto* enabled = std::get_if<bool>(call.arguments());
      if (enabled && *enabled) RegisterHotKey(GetHandle(), 1, MOD_CONTROL | MOD_SHIFT | MOD_NOREPEAT, 'G');
      result->Success();
    } else if (call.method_name() == "restoreWindow") {
      RestoreWindow();
      result->Success();
    } else if (call.method_name() == "activeApp") {
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
  tray_.cbSize = sizeof(tray_);
  tray_.hWnd = GetHandle();
  tray_.uID = 1;
  tray_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_.uCallbackMessage = WM_APP + 1;
  tray_.hIcon = LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcscpy_s(tray_.szTip, L"Capture a GhostThread thought");
  Shell_NotifyIconW(NIM_ADD, &tray_);

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::QuickCapture() {
  HWND window = GetHandle();
  if (capturing_ || !desktop_) return;
  GetWindowRect(window, &original_frame_);
  capturing_ = true;
  ShowWindow(window, SW_RESTORE);
  const UINT dpi = GetDpiForWindow(window);
  SetWindowPos(window, nullptr, 0, 0, MulDiv(460, dpi, 96), MulDiv(460, dpi, 96),
               SWP_NOMOVE | SWP_NOZORDER);
  SetForegroundWindow(window);
  desktop_->InvokeMethod("capture", nullptr);
}

void FlutterWindow::RestoreWindow() {
  if (!capturing_) return;
  capturing_ = false;
  SetWindowPos(GetHandle(), nullptr, original_frame_.left, original_frame_.top,
               original_frame_.right - original_frame_.left,
               original_frame_.bottom - original_frame_.top, SWP_NOZORDER);
}

void FlutterWindow::OnDestroy() {
  Shell_NotifyIconW(NIM_DELETE, &tray_);
  UnregisterHotKey(GetHandle(), 1);
  desktop_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_HOTKEY && wparam == 1) {
    QuickCapture();
    return 0;
  }
  if (message == WM_APP + 1 && (lparam == WM_LBUTTONUP || lparam == WM_LBUTTONDBLCLK)) {
    QuickCapture();
    return 0;
  }
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
