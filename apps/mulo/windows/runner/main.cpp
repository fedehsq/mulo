#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {

// One app per Windows session: with the window hidden in the notification
// area, launching Mulo.exe again (the Start menu, the MCP server) would start
// a second process with a second engine. `Local\` scopes the name to the
// session, so another user signed in on the same PC runs their own.
constexpr wchar_t kSingleInstanceMutexName[] =
    L"Local\\com.fedeveloper.mule4dummies.SingleInstance";

// A launch that asks not to be seen: the MCP server opens the app with
// SW_SHOWMINNOACTIVE to stay out of the person's way, and a second launch of
// that kind must not bring the window up in front of them.
bool AsksNotToBeSeen(int show_command) {
  switch (show_command) {
    case SW_HIDE:
    case SW_MINIMIZE:
    case SW_SHOWMINIMIZED:
    case SW_SHOWMINNOACTIVE:
      return true;
    default:
      return false;
  }
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Held until the process ends, which releases it: nothing closes it.
  HANDLE single_instance =
      ::CreateMutexW(nullptr, FALSE, kSingleInstanceMutexName);
  if (single_instance && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    if (!AsksNotToBeSeen(show_command)) {
      // This process was started by the person, so it may hand the right to
      // come to the front to the one already running.
      ::AllowSetForegroundWindow(ASFW_ANY);
      ::PostMessageW(HWND_BROADCAST,
                     ::RegisterWindowMessageW(kShowWindowMessageName), 0, 0);
    }
    ::CloseHandle(single_instance);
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

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  // The product name, with the dot: the product-name guard in
  // test/architecture_test.dart compares it with Env.appName.
  if (!window.Create(L"Mulo.", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
