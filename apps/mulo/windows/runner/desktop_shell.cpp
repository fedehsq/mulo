#include "desktop_shell.h"

#include <shobjidl.h>

#include "utils.h"

DesktopShell::DesktopShell(HWND owner) : owner_(owner) {}

std::optional<desktop_shell::FlutterError> DesktopShell::NotifyDownloadFinished(
    const std::string&) {
  return desktop_shell::FlutterError(
      "unimplemented", "The Windows runner does not show notifications yet");
}

// IFileOpenDialog with FOS_PICKFOLDERS, like macOS's NSOpenPanel: folders
// only, with «New folder», and only from the file system (not «This PC» or a
// library, which have no path). Whether the folder can be used is the
// plugin's call, not the runner's. Show() is modal and runs its own message
// loop: Flutter's window keeps drawing.
void DesktopShell::ChooseFolder(
    std::function<void(desktop_shell::ErrorOr<std::optional<std::string>>)>
        result) {
  IFileOpenDialog* dialog = nullptr;
  if (FAILED(::CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&dialog)))) {
    result(desktop_shell::FlutterError(
        "unavailable", "Folder picker not created"));
    return;
  }
  DWORD options = 0;
  dialog->GetOptions(&options);
  dialog->SetOptions(options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM |
                     FOS_PATHMUSTEXIST);
  std::optional<std::string> chosen;
  // Cancelling is an error HRESULT too: it stays null, as on macOS.
  if (SUCCEEDED(dialog->Show(owner_))) {
    IShellItem* item = nullptr;
    if (SUCCEEDED(dialog->GetResult(&item))) {
      PWSTR path = nullptr;
      if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &path))) {
        chosen = Utf8FromUtf16(path);
        ::CoTaskMemFree(path);
      }
      item->Release();
    }
  }
  dialog->Release();
  result(chosen);
}
