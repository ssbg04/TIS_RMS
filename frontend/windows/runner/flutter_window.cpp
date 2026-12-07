#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <cstring>
#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {
constexpr UINT kTrayIconCallbackMessage = WM_APP + 100;
constexpr UINT kTrayIconId = 1;
constexpr UINT_PTR kTrayMenuOpenId = 1001;
constexpr UINT_PTR kTrayMenuExitId = 1002;

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return L"";
  int len = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return L"";
  std::wstring wide(len, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                      static_cast<int>(utf8.size()), wide.data(), len);
  return wide;
}
}  // namespace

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

  desktop_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.tisrms/windows_desktop",
          &flutter::StandardMethodCodec::GetInstance());

  desktop_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "initTray") {
          InitTrayIcon();
          result->Success();
        } else if (call.method_name() == "destroyTray") {
          RemoveTrayIcon();
          result->Success();
        } else if (call.method_name() == "showBalloon") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          std::wstring title = L"TIS RMS";
          std::wstring body = L"";
          bool sound = false;
          if (args) {
            auto t_it = args->find(flutter::EncodableValue("title"));
            if (t_it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&t_it->second)) {
                title = Utf8ToWide(*s);
              }
            }
            auto b_it = args->find(flutter::EncodableValue("body"));
            if (b_it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&b_it->second)) {
                body = Utf8ToWide(*s);
              }
            }
            auto s_it = args->find(flutter::EncodableValue("sound"));
            if (s_it != args->end()) {
              if (const auto* b = std::get_if<bool>(&s_it->second)) {
                sound = *b;
              }
            }
          }
          ShowTrayBalloon(title, body, sound);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  const wchar_t* cmd_line = GetCommandLineW();
  const bool start_minimized =
      cmd_line != nullptr && wcsstr(cmd_line, L"--minimized") != nullptr;

  flutter_controller_->engine()->SetNextFrameCallback([this, start_minimized]() {
    if (!start_minimized) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  RemoveTrayIcon();
  desktop_channel_.reset();

  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::InitTrayIcon() {
  if (tray_initialized_) return;
  HWND hwnd = GetHandle();
  if (!hwnd) return;

  ZeroMemory(&tray_icon_data_, sizeof(tray_icon_data_));
  tray_icon_data_.cbSize = sizeof(NOTIFYICONDATAW);
  tray_icon_data_.hWnd = hwnd;
  tray_icon_data_.uID = kTrayIconId;
  tray_icon_data_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_icon_data_.uCallbackMessage = kTrayIconCallbackMessage;
  tray_icon_data_.hIcon =
      LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcsncpy_s(tray_icon_data_.szTip, L"TIS RMS", _TRUNCATE);

  if (Shell_NotifyIconW(NIM_ADD, &tray_icon_data_)) {
    tray_initialized_ = true;
  }
}

void FlutterWindow::RemoveTrayIcon() {
  if (!tray_initialized_) return;
  Shell_NotifyIconW(NIM_DELETE, &tray_icon_data_);
  tray_initialized_ = false;
}

void FlutterWindow::RestoreAndFocus() {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  ShowWindow(hwnd, SW_SHOW);
  ShowWindow(hwnd, SW_RESTORE);
  SetForegroundWindow(hwnd);
  if (desktop_channel_) {
    desktop_channel_->InvokeMethod("onTrayRestore", nullptr);
  }
}

void FlutterWindow::ShowTrayMenu() {
  HWND hwnd = GetHandle();
  if (!hwnd) return;

  HMENU menu = CreatePopupMenu();
  if (!menu) return;

  AppendMenuW(menu, MF_STRING, kTrayMenuOpenId, L"Open TIS RMS");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kTrayMenuExitId, L"Exit");

  POINT pt{};
  GetCursorPos(&pt);
  SetForegroundWindow(hwnd);
  TrackPopupMenu(menu, TPM_RIGHTBUTTON | TPM_BOTTOMALIGN, pt.x, pt.y, 0, hwnd,
                 nullptr);
  PostMessage(hwnd, WM_NULL, 0, 0);
  DestroyMenu(menu);
}

void FlutterWindow::ShowTrayBalloon(const std::wstring& title,
                                    const std::wstring& body,
                                    bool sound) {
  if (!tray_initialized_) {
    InitTrayIcon();
  }
  if (!tray_initialized_) return;

  tray_icon_data_.uFlags = NIF_INFO;
  tray_icon_data_.dwInfoFlags =
      NIIF_INFO | (sound ? 0 : NIIF_NOSOUND);
  wcsncpy_s(tray_icon_data_.szInfoTitle,
            title.empty() ? L"TIS RMS" : title.c_str(), _TRUNCATE);
  wcsncpy_s(tray_icon_data_.szInfo, body.c_str(), _TRUNCATE);
  Shell_NotifyIconW(NIM_MODIFY, &tray_icon_data_);
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
    case kTrayIconCallbackMessage:
      if (lparam == WM_LBUTTONUP || lparam == WM_LBUTTONDBLCLK ||
          lparam == NIN_BALLOONUSERCLICK) {
        RestoreAndFocus();
        return 0;
      } else if (lparam == WM_RBUTTONUP || lparam == WM_CONTEXTMENU) {
        ShowTrayMenu();
        return 0;
      }
      break;
    case WM_COMMAND:
      if (LOWORD(wparam) == kTrayMenuOpenId) {
        RestoreAndFocus();
        return 0;
      } else if (LOWORD(wparam) == kTrayMenuExitId) {
        RemoveTrayIcon();
        if (desktop_channel_) {
          desktop_channel_->InvokeMethod("onTrayExit", nullptr);
        } else {
          DestroyWindow(hwnd);
        }
        return 0;
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
