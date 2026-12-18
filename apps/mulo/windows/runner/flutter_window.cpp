#include "flutter_window.h"

#include <windowsx.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

// The WM_CLOSE that means «quit», told apart from the X's by its wparam: the
// X, Alt+F4 and the taskbar's «Close window» send WM_CLOSE with 0 and only
// hide the window. Flutter's lifecycle manager, asked to quit, re-posts the
// WM_CLOSE it was given with the same wparam once the framework answers
// `exit`, so the marker survives the round trip and the window then closes.
// Any value but 0 would do; this one spells "Mulo".
constexpr WPARAM kQuitRequest = 0x4D756C6F;

// How long a logoff or a shutdown waits for the framework to quit. Windows
// starts listing an app that holds the session's end after about 5 s, and
// ends it anyway soon after. An open preview can use all of it: the app's
// quit closes the preview before it stops the engine (`closeThenShutdown`,
// up to 5 s), and the engine's stop may then not run. Accepted: Windows ends
// `amuled` with the session anyway, and the next start finds its lock stale.
constexpr ULONGLONG kSessionEndBudgetMs = 5000;

// Sent by Explorer when it starts again: every notification-area icon is
// gone with the old one, and must be added again.
UINT TaskbarCreatedMessage() {
  static const UINT message = ::RegisterWindowMessageW(L"TaskbarCreated");
  return message;
}

UINT ShowWindowMessage() {
  static const UINT message = ::RegisterWindowMessageW(kShowWindowMessageName);
  return message;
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
  desktop_shell_ = std::make_unique<DesktopShell>(GetHandle());
  desktop_shell::DesktopShellHostApi::SetUp(
      flutter_controller_->engine()->messenger(), desktop_shell_.get());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  // After `Create` set the title: the icon's tooltip is the window's title.
  tray_icon_ = std::make_unique<TrayIcon>(GetHandle());
  tray_icon_->Add();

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
  if (flutter_controller_) {
    // Before the engine: the channel must not be left with a destroyed handler.
    desktop_shell::DesktopShellHostApi::SetUp(
        flutter_controller_->engine()->messenger(), nullptr);
    flutter_controller_ = nullptr;
  }
  desktop_shell_ = nullptr;
  // Removed with the window: an icon left behind stays in the notification
  // area until the mouse passes over it.
  tray_icon_ = nullptr;

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Before Flutter: a WM_CLOSE it saw would become a request to quit.
  if (message == WM_CLOSE && wparam != kQuitRequest) {
    ::ShowWindow(hwnd, SW_HIDE);
    return 0;
  }
  if (message == TrayIcon::kCallbackMessage) {
    switch (LOWORD(lparam)) {
      case NIN_SELECT:
      case NIN_KEYSELECT:
        ShowAndFocus();
        break;
      case WM_CONTEXTMENU: {
        const POINT at{GET_X_LPARAM(wparam), GET_Y_LPARAM(wparam)};
        switch (tray_icon_ ? tray_icon_->ShowMenu(at)
                           : TrayIcon::Command::kNone) {
          case TrayIcon::Command::kShowWindow:
            ShowAndFocus();
            break;
          case TrayIcon::Command::kQuit:
            RequestQuit();
            break;
          case TrayIcon::Command::kNone:
            break;
        }
        break;
      }
    }
    return 0;
  }
  if (message == TaskbarCreatedMessage()) {
    if (tray_icon_) {
      tray_icon_->Add();
    }
    return 0;
  }
  if (message == ShowWindowMessage()) {
    ShowAndFocus();
    return 0;
  }
  if (message == WM_ENDSESSION) {
    if (wparam) {
      QuitBeforeSessionEnds();
    }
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

void FlutterWindow::ShowAndFocus() {
  HWND hwnd = GetHandle();
  if (!hwnd) {
    return;
  }
  ::ShowWindow(hwnd, ::IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(hwnd);
}

void FlutterWindow::RequestQuit() {
  // Posted, not handled here: it goes through MessageHandler, and so through
  // Flutter's lifecycle manager, like the X did before it started hiding.
  if (HWND hwnd = GetHandle()) {
    ::PostMessageW(hwnd, WM_CLOSE, kQuitRequest, 0);
  }
}

void FlutterWindow::QuitBeforeSessionEnds() {
  // Windows ends the process once WM_ENDSESSION returns, and sends no
  // WM_CLOSE: left alone, the app would end without `onExitRequested`, and
  // the engine without the app's stop. So quit as «Esci» does, and run the
  // messages here — the framework's answer comes back through them — until
  // the window is destroyed, or the budget runs out.
  RequestQuit();
  const ULONGLONG deadline = ::GetTickCount64() + kSessionEndBudgetMs;
  while (GetHandle()) {
    const ULONGLONG now = ::GetTickCount64();
    if (now >= deadline ||
        ::MsgWaitForMultipleObjectsEx(0, nullptr,
                                      static_cast<DWORD>(deadline - now),
                                      QS_ALLINPUT, MWMO_INPUTAVAILABLE) ==
            WAIT_TIMEOUT) {
      return;
    }
    ::MSG msg;
    while (::PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
      if (msg.message == WM_QUIT) {
        // The window is gone: hand the quit back to wWinMain's loop.
        ::PostQuitMessage(static_cast<int>(msg.wParam));
        return;
      }
      ::TranslateMessage(&msg);
      ::DispatchMessageW(&msg);
    }
  }
}
