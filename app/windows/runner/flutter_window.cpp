#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>

#include <algorithm>
#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"
#include "utils.h"

namespace {

constexpr UINT kTrayCallbackMessage = WM_APP + 1;
constexpr UINT kTrayIconId = 1;
constexpr UINT kTrayShowCommand = 1001;
constexpr UINT kTrayQuitCommand = 1002;

std::wstring StringArgument(const flutter::EncodableMap* arguments,
                            const char* key) {
  if (arguments == nullptr) {
    return std::wstring();
  }
  const auto iterator = arguments->find(flutter::EncodableValue(key));
  if (iterator == arguments->end()) {
    return std::wstring();
  }
  const auto* value = std::get_if<std::string>(&iterator->second);
  return value == nullptr ? std::wstring() : Utf16FromUtf8(*value);
}

bool BoolArgument(const flutter::EncodableMap* arguments, const char* key,
                  bool fallback) {
  if (arguments == nullptr) {
    return fallback;
  }
  const auto iterator = arguments->find(flutter::EncodableValue(key));
  if (iterator == arguments->end()) {
    return fallback;
  }
  const auto* value = std::get_if<bool>(&iterator->second);
  return value == nullptr ? fallback : *value;
}

// Creates or replaces a .lnk file on the user's Desktop with IShellLink.
bool CreateDesktopShortcut(const std::wstring& target_path,
                           const std::wstring& name,
                           const std::wstring& description) {
  if (target_path.empty()) {
    return false;
  }

  PWSTR desktop = nullptr;
  if (FAILED(::SHGetKnownFolderPath(FOLDERID_Desktop, 0, nullptr, &desktop))) {
    return false;
  }
  std::wstring link_path(desktop);
  ::CoTaskMemFree(desktop);
  if (link_path.empty()) {
    return false;
  }
  link_path += L"\\";
  link_path += name.empty() ? L"SparkDrop" : name;
  link_path += L".lnk";

  IShellLinkW* shell_link = nullptr;
  HRESULT result = ::CoCreateInstance(CLSID_ShellLink, nullptr,
                                      CLSCTX_INPROC_SERVER,
                                      IID_PPV_ARGS(&shell_link));
  if (FAILED(result) || shell_link == nullptr) {
    return false;
  }

  shell_link->SetPath(target_path.c_str());
  if (!description.empty()) {
    shell_link->SetDescription(description.c_str());
  }
  const size_t slash = target_path.find_last_of(L"\\/");
  if (slash != std::wstring::npos) {
    const std::wstring working_directory = target_path.substr(0, slash);
    shell_link->SetWorkingDirectory(working_directory.c_str());
  }

  IPersistFile* persist = nullptr;
  bool saved = SUCCEEDED(shell_link->QueryInterface(IID_PPV_ARGS(&persist)));
  if (saved) {
    saved = SUCCEEDED(persist->Save(link_path.c_str(), TRUE));
    persist->Release();
  }
  shell_link->Release();
  return saved;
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
  RegisterDesktopChannel();
  DragAcceptFiles(GetHandle(), TRUE);

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  RemoveTray();
  DragAcceptFiles(GetHandle(), FALSE);
  desktop_channel_.reset();

  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::RegisterDesktopChannel() {
  desktop_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "sparkdrop/desktop",
          &flutter::StandardMethodCodec::GetInstance());
  desktop_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto* arguments =
            std::get_if<flutter::EncodableMap>(call.arguments());
        const std::string& method = call.method_name();
        if (method == "tray") {
          const auto tooltip = StringArgument(arguments, "tooltip");
          const auto show_label = StringArgument(arguments, "show");
          const auto quit_label = StringArgument(arguments, "quit");
          if (!tooltip.empty()) {
            tray_tooltip_ = tooltip;
          }
          if (!show_label.empty()) {
            tray_show_label_ = show_label;
          }
          if (!quit_label.empty()) {
            tray_quit_label_ = quit_label;
          }
          minimize_to_tray_ =
              BoolArgument(arguments, "minimize_to_tray", minimize_to_tray_);
          EnsureTray();
          result->Success(flutter::EncodableValue(tray_added_));
        } else if (method == "notify") {
          ShowNotification(StringArgument(arguments, "title"),
                           StringArgument(arguments, "body"),
                           StringArgument(arguments, "type"));
          result->Success();
        } else if (method == "show") {
          ShowFromTray();
          result->Success();
        } else if (method == "hide") {
          HideToTray();
          result->Success();
        } else if (method == "quit") {
          QuitFromTray();
          result->Success();
        } else if (method == "shortcut") {
          const auto target = StringArgument(arguments, "target");
          const auto name = StringArgument(arguments, "name");
          const auto description = StringArgument(arguments, "description");
          result->Success(flutter::EncodableValue(CreateDesktopShortcut(
              target, name.empty() ? L"SparkDrop" : name, description)));
        } else {
          result->NotImplemented();
        }
      });
}

bool FlutterWindow::EnsureTray() {
  if (tray_added_) {
    tray_data_.uFlags = NIF_TIP;
    wcsncpy_s(tray_data_.szTip, tray_tooltip_.c_str(), _TRUNCATE);
    Shell_NotifyIconW(NIM_MODIFY, &tray_data_);
    return true;
  }

  UpdateTrayMenu();
  tray_data_ = {};
  tray_data_.cbSize = sizeof(tray_data_);
  tray_data_.hWnd = GetHandle();
  tray_data_.uID = kTrayIconId;
  tray_data_.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  tray_data_.uCallbackMessage = kTrayCallbackMessage;
  tray_data_.hIcon = static_cast<HICON>(LoadImageW(
      GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      0, 0, LR_DEFAULTSIZE | LR_SHARED));
  if (tray_data_.hIcon == nullptr) {
    tray_data_.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
  }
  wcsncpy_s(tray_data_.szTip, tray_tooltip_.c_str(), _TRUNCATE);
  tray_added_ = Shell_NotifyIconW(NIM_ADD, &tray_data_) != FALSE;
  return tray_added_;
}

void FlutterWindow::UpdateTrayMenu() {
  if (tray_menu_ != nullptr) {
    DestroyMenu(tray_menu_);
    tray_menu_ = nullptr;
  }
  tray_menu_ = CreatePopupMenu();
  if (tray_menu_ == nullptr) {
    return;
  }
  AppendMenuW(tray_menu_, MF_STRING, kTrayShowCommand,
              tray_show_label_.c_str());
  AppendMenuW(tray_menu_, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(tray_menu_, MF_STRING, kTrayQuitCommand,
              tray_quit_label_.c_str());
  SetMenuDefaultItem(tray_menu_, kTrayShowCommand, FALSE);
}

void FlutterWindow::RemoveTray() {
  if (tray_added_) {
    Shell_NotifyIconW(NIM_DELETE, &tray_data_);
    tray_added_ = false;
  }
  if (tray_menu_ != nullptr) {
    DestroyMenu(tray_menu_);
    tray_menu_ = nullptr;
  }
}

void FlutterWindow::ShowNotification(const std::wstring& title,
                                     const std::wstring& body,
                                     const std::wstring& type) {
  if (!EnsureTray()) {
    return;
  }
  tray_data_.uFlags = NIF_INFO;
  if (type == L"failed") {
    tray_data_.dwInfoFlags = NIIF_WARNING | NIIF_RESPECT_QUIET_TIME;
  } else if (type == L"offer" || type == L"completed" || type == L"paired") {
    tray_data_.dwInfoFlags = NIIF_USER | NIIF_RESPECT_QUIET_TIME;
    tray_data_.hBalloonIcon = tray_data_.hIcon;
  } else {
    tray_data_.dwInfoFlags = NIIF_INFO | NIIF_RESPECT_QUIET_TIME;
  }
  wcsncpy_s(tray_data_.szInfoTitle, title.c_str(), _TRUNCATE);
  wcsncpy_s(tray_data_.szInfo, body.c_str(), _TRUNCATE);
  Shell_NotifyIconW(NIM_MODIFY, &tray_data_);
  // Reset the per-balloon icon so the next generic notification uses NIIF_INFO.
  tray_data_.uFlags = NIF_TIP;
  tray_data_.hBalloonIcon = nullptr;
}

void FlutterWindow::ShowFromTray() {
  HWND window = GetHandle();
  if (window == nullptr) {
    return;
  }
  ShowWindow(window, SW_SHOW);
  ShowWindow(window, SW_RESTORE);
  SetForegroundWindow(window);
}

void FlutterWindow::HideToTray() {
  HWND window = GetHandle();
  if (window != nullptr) {
    ShowWindow(window, SW_HIDE);
  }
}

void FlutterWindow::QuitFromTray() {
  minimize_to_tray_ = false;
  HWND window = GetHandle();
  if (window != nullptr) {
    PostMessage(window, WM_CLOSE, 0, 0);
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_CLOSE && minimize_to_tray_) {
    HideToTray();
    return 0;
  }

  if (message == WM_DROPFILES) {
    auto drop = reinterpret_cast<HDROP>(wparam);
    const UINT count = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
    flutter::EncodableList paths;
    for (UINT index = 0; index < count; ++index) {
      const UINT length = DragQueryFileW(drop, index, nullptr, 0);
      if (length == 0) {
        continue;
      }
      std::wstring buffer(length + 1, L'\0');
      const UINT copied =
          DragQueryFileW(drop, index, buffer.data(), length + 1);
      if (copied == 0) {
        continue;
      }
      buffer.resize(copied);
      paths.emplace_back(flutter::EncodableValue(Utf8FromUtf16(buffer.c_str())));
    }
    DragFinish(drop);
    if (!paths.empty() && desktop_channel_) {
      desktop_channel_->InvokeMethod(
          "dropped", std::make_unique<flutter::EncodableValue>(paths));
    }
    return 0;
  }

  if (message == kTrayCallbackMessage) {
    switch (LOWORD(lparam)) {
      case WM_LBUTTONUP:
      case WM_LBUTTONDBLCLK:
        ShowFromTray();
        return 0;
      case NIN_BALLOONUSERCLICK:
        ShowFromTray();
        return 0;
      case WM_RBUTTONUP: {
        POINT cursor;
        GetCursorPos(&cursor);
        SetForegroundWindow(hwnd);
        const UINT command = TrackPopupMenu(
            tray_menu_, TPM_RETURNCMD | TPM_RIGHTBUTTON, cursor.x, cursor.y, 0,
            hwnd, nullptr);
        if (command == kTrayShowCommand) {
          ShowFromTray();
        } else if (command == kTrayQuitCommand) {
          QuitFromTray();
        }
        return 0;
      }
      default:
        break;
    }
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
