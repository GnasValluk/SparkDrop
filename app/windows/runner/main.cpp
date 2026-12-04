#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <shobjidl.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {

constexpr wchar_t kSingleInstanceMutex[] = L"Local\\SparkDrop.SingleInstance";
constexpr wchar_t kMainWindowTitle[] = L"SparkDrop";

// Brings the already-running instance forward instead of starting a second
// engine, which would fight over the node port, identity and tray icon.
bool ActivateRunningInstance() {
  for (int attempt = 0; attempt < 25; ++attempt) {
    HWND window = ::FindWindowW(nullptr, kMainWindowTitle);
    if (window != nullptr) {
      if (::IsIconic(window)) {
        ::ShowWindow(window, SW_RESTORE);
      } else {
        ::ShowWindow(window, SW_SHOW);
      }
      ::SetForegroundWindow(window);
      return true;
    }
    ::Sleep(100);
  }
  return false;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // One process owns the node, tray icon and window. A second double-click
  // should focus the existing window, not start another SparkDrop.
  ::SetLastError(0);
  HANDLE instance_mutex =
      ::CreateMutexW(nullptr, FALSE, kSingleInstanceMutex);
  if (instance_mutex != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    ::CloseHandle(instance_mutex);
    ActivateRunningInstance();
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  // Give the process a stable AppUserModelID so Windows groups windows, tray
  // balloons and future toast notifications under SparkDrop rather than the
  // generic runner identity.
  ::SetCurrentProcessExplicitAppUserModelID(L"app.sparkdrop.sparkdrop");

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"SparkDrop", origin, size)) {
    if (instance_mutex != nullptr) {
      ::CloseHandle(instance_mutex);
    }
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (instance_mutex != nullptr) {
    ::ReleaseMutex(instance_mutex);
    ::CloseHandle(instance_mutex);
  }
  return EXIT_SUCCESS;
}
