#ifndef RUNNER_TRAY_ICON_H_
#define RUNNER_TRAY_ICON_H_

#include <windows.h>
#include <shellapi.h>

// The notification-area icon: Windows' twin of the macOS menu bar item. The
// window's X only hides the window (see FlutterWindow), so this is where the
// person gets it back and where the app quits from.
//
// It belongs to the app's own window and creates no window of its own:
// Flutter asks the framework before quitting only when the window being
// closed is the last top-level window of the process
// (WindowsLifecycleManager::IsLastWindowOfProcess), and a second one would
// make «Esci» quit without stopping the engine.
class TrayIcon {
 public:
  // The message the shell sends to |window| for clicks on the icon.
  static constexpr UINT kCallbackMessage = WM_APP + 1;

  enum class Command { kNone, kShowWindow, kQuit };

  // |window| owns the icon and receives kCallbackMessage. The tooltip is its
  // title, the product name alone (guarded with main.cpp's window title).
  explicit TrayIcon(HWND window);
  ~TrayIcon();

  // Puts the icon in the notification area. Called again when Explorer
  // restarts (the `TaskbarCreated` message), which forgets every icon.
  void Add();

  // The «Mostra finestra» / «Esci» menu at |at|, in screen coordinates.
  // Returns what the person chose.
  Command ShowMenu(POINT at);

 private:
  NOTIFYICONDATAW Data(UINT flags) const;

  HWND window_;
  HICON icon_;
};

#endif  // RUNNER_TRAY_ICON_H_
