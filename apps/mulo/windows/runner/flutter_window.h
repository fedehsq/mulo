#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "desktop_shell.h"
#include "tray_icon.h"
#include "win32_window.h"

// The message a second launch of the app broadcasts to bring this window up
// (main.cpp). Registered by name, so the two processes agree on its number.
inline constexpr wchar_t kShowWindowMessageName[] =
    L"com.fedeveloper.mule4dummies.ShowWindow";

// A window that hosts a Flutter view, and hides instead of closing: the app
// keeps running in the notification area, with the engine, until «Esci».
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
  // Shows the window, restored if it was minimized, and in front.
  void ShowAndFocus();

  // Asks the framework to quit, as the last window's X did before the X
  // started hiding: `AppLifecycleListener.onExitRequested` stops the engine.
  void RequestQuit();

  // At logoff or shutdown: quits through RequestQuit and waits for it, for a
  // bounded time, before Windows ends the process.
  void QuitBeforeSessionEnds();

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // The folder picker the app asks for through the desktop shell bridge.
  std::unique_ptr<DesktopShell> desktop_shell_;

  // The notification-area icon, from the window's creation to its
  // destruction.
  std::unique_ptr<TrayIcon> tray_icon_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
