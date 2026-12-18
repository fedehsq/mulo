#include "tray_icon.h"

#include "resource.h"

namespace {

// The icon's id under the window: one icon, so any fixed number.
constexpr UINT kIconId = 1;

constexpr UINT kShowWindowItem = 1;
constexpr UINT kQuitItem = 2;

struct TrayTexts {
  const wchar_t* show_window;
  const wchar_t* quit;
};

// The macOS menu bar item's texts, `statusMenu.*` in
// macos/Runner/*.lproj/Localizable.strings: a guard in
// test/architecture_test.dart holds the two runners to the same words, in
// both languages. Written here rather than in a resource string table because
// a table picks its language through Windows' own fallback, which for a third
// language is English, while the app falls back to Italian (CLAUDE.md,
// *Localization*).
constexpr TrayTexts kItalianTexts{L"Mostra finestra", L"Esci"};
constexpr TrayTexts kEnglishTexts{L"Show Window", L"Quit"};

// The system UI language, as Flutter's `appLocales` reads the phone's: English
// for English, Italian for Italian and for every other language.
const TrayTexts& TextsForUiLanguage() {
  return PRIMARYLANGID(::GetUserDefaultUILanguage()) == LANG_ENGLISH
             ? kEnglishTexts
             : kItalianTexts;
}

}  // namespace

TrayIcon::TrayIcon(HWND window)
    : window_(window),
      icon_(static_cast<HICON>(::LoadImageW(
          ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON),
          IMAGE_ICON, ::GetSystemMetrics(SM_CXSMICON),
          ::GetSystemMetrics(SM_CYSMICON), 0))) {}

TrayIcon::~TrayIcon() {
  NOTIFYICONDATAW data = Data(0);
  ::Shell_NotifyIconW(NIM_DELETE, &data);
  if (icon_) {
    ::DestroyIcon(icon_);
  }
}

NOTIFYICONDATAW TrayIcon::Data(UINT flags) const {
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(data);
  data.hWnd = window_;
  data.uID = kIconId;
  data.uFlags = flags;
  return data;
}

void TrayIcon::Add() {
  // NIF_SHOWTIP: with NOTIFYICON_VERSION_4 the standard tooltip is shown only
  // when asked for.
  NOTIFYICONDATAW data = Data(NIF_ICON | NIF_MESSAGE | NIF_TIP | NIF_SHOWTIP);
  data.uCallbackMessage = kCallbackMessage;
  data.hIcon = icon_;
  ::GetWindowTextW(window_, data.szTip, ARRAYSIZE(data.szTip));
  // `TaskbarCreated` also arrives when the icon is still there (some display
  // changes): then adding fails, and the icon is updated instead.
  if (!::Shell_NotifyIconW(NIM_ADD, &data)) {
    ::Shell_NotifyIconW(NIM_MODIFY, &data);
  }
  // Version 4: the click arrives as NIN_SELECT and the right click as
  // WM_CONTEXTMENU, keyboard included, with the anchor point in the wparam.
  data.uVersion = NOTIFYICON_VERSION_4;
  ::Shell_NotifyIconW(NIM_SETVERSION, &data);
}

TrayIcon::Command TrayIcon::ShowMenu(POINT at) {
  const TrayTexts& texts = TextsForUiLanguage();
  HMENU menu = ::CreatePopupMenu();
  if (!menu) {
    return Command::kNone;
  }
  ::AppendMenuW(menu, MF_STRING, kShowWindowItem, texts.show_window);
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kQuitItem, texts.quit);

  // Without the owner in the foreground the menu does not close when the
  // person clicks elsewhere, and the WM_NULL after it lets the next click on
  // the icon open it again (the documented workaround, TrackPopupMenu's
  // remarks). The owner may be hidden: that is enough.
  ::SetForegroundWindow(window_);
  UINT flags = TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON;
  flags |= ::GetSystemMetrics(SM_MENUDROPALIGNMENT) ? TPM_RIGHTALIGN
                                                    : TPM_LEFTALIGN;
  const UINT chosen = static_cast<UINT>(
      ::TrackPopupMenuEx(menu, flags, at.x, at.y, window_, nullptr));
  ::PostMessageW(window_, WM_NULL, 0, 0);
  ::DestroyMenu(menu);

  switch (chosen) {
    case kShowWindowItem:
      return Command::kShowWindow;
    case kQuitItem:
      return Command::kQuit;
    default:
      return Command::kNone;
  }
}
