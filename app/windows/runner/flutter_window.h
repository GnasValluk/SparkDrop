#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Sets up the `sparkdrop/desktop` method channel used by the Dart shell.
  void RegisterDesktopChannel();

  // Adds or removes the notification-area icon and its context menu.
  bool EnsureTray();
  void RemoveTray();
  void UpdateTrayMenu();

  // Shows a balloon notification through the tray icon. |route| is forwarded
  // to Dart when the user clicks the balloon.
  void ShowNotification(const std::wstring& title, const std::wstring& body,
                        const std::wstring& type, const std::wstring& route);

  // Window helpers shared by the tray menu and methods.
  void ShowFromTray();
  void HideToTray();
  void QuitFromTray();

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Method channel for desktop integration.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      desktop_channel_;

  // Tray icon state.
  NOTIFYICONDATAW tray_data_{};
  HMENU tray_menu_ = nullptr;
  bool tray_added_ = false;
  bool minimize_to_tray_ = false;
  std::wstring pending_notification_route_;
  std::wstring tray_tooltip_ = L"SparkDrop";
  std::wstring tray_show_label_ = L"Open SparkDrop";
  std::wstring tray_quit_label_ = L"Quit";
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
