#ifndef RUNNER_DESKTOP_SHELL_H_
#define RUNNER_DESKTOP_SHELL_H_

#include <windows.h>

#include <functional>
#include <optional>
#include <string>

#include "desktop_shell.g.h"

// The Windows side of the desktop shell bridge (pigeons/desktop_shell.dart):
// the picker of the copies' folder. Without it, the app offered «Cambia» and
// the unanswered channel counted as a cancel: a button that does nothing.
// The finished-file notification is not here yet, and it says so with an
// error the Dart gateway writes to the log.
class DesktopShell : public desktop_shell::DesktopShellHostApi {
 public:
  // |owner| is the app's window: the picker is modal on it.
  explicit DesktopShell(HWND owner);

  std::optional<desktop_shell::FlutterError> NotifyDownloadFinished(
      const std::string& file_name) override;
  void ChooseFolder(
      std::function<void(desktop_shell::ErrorOr<std::optional<std::string>>)>
          result) override;

 private:
  HWND owner_;
};

#endif  // RUNNER_DESKTOP_SHELL_H_
