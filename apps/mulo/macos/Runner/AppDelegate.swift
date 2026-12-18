import Cocoa
import FlutterMacOS
import UserNotifications

@main
class AppDelegate: FlutterAppDelegate {
  // Stays in the menu bar while the app is alive: it is from here that the
  // closed window is reopened, and from here that the app quits.
  private var statusItem: NSStatusItem?

  // App Nap slows down an app with no visible windows: the timers of whoever
  // reads the engine would come minutes late, and the notice of a finished
  // file with them. Held for the app's whole life, as long as the engine. It
  // leaves the Mac's sleep alone: the engine decides that, only while
  // downloading.
  private var appNapDisabled: NSObjectProtocol?

  private let downloadNotifications = DownloadNotifications()

  // Kept here: the generated bridge does not retain its implementation.
  private var desktopShell: DesktopShell?

  // Closing the window does not quit the app: the engine keeps downloading.
  // The app quits from «Esci» (Cmd-Q or the menu bar item), which goes through
  // Flutter (`onExitRequested`) and stops the daemon.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  // No `super`: FlutterAppDelegate does not implement it, and calling it throws
  // (NSInvalidArgumentException, the rest of the method did not run).
  override func applicationDidFinishLaunching(_ notification: Notification) {
    appNapDisabled = ProcessInfo.processInfo.beginActivity(
      options: [.userInitiatedAllowingIdleSystemSleep],
      reason: "The P2P engine keeps working with the window closed")
    statusItem = makeStatusItem()
    downloadNotifications.start(onOpen: { [weak self] in self?.showMainWindow() })
    if let controller = mainFlutterWindow?.contentViewController as? FlutterViewController {
      desktopShell = DesktopShell(
        notifications: downloadNotifications, window: { [weak self] in self?.mainFlutterWindow })
      DesktopShellHostApiSetup.setUp(
        binaryMessenger: controller.engine.binaryMessenger, api: desktopShell)
    }
  }

  // The click on the Dock icon with the window closed.
  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag { showMainWindow() }
    return true
  }

  @objc func showMainWindow() {
    // The window is always there: closing it hides it (see `MainFlutterWindow`).
    guard let window = mainFlutterWindow else { return }
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }

  private func makeStatusItem() -> NSStatusItem {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let button = item.button {
      button.image = NSImage(named: "StatusBarIcon")
      // The name alone, as in the Dock: with its trailing dot mid-sentence it
      // would look like a typo.
      button.toolTip = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
    }
    let menu = NSMenu()
    menu.addItem(
      withTitle: NSLocalizedString("statusMenu.showWindow", comment: ""),
      action: #selector(showMainWindow), keyEquivalent: ""
    ).target = self
    menu.addItem(NSMenuItem.separator())
    // `terminate` like Cmd-Q: Flutter asks the app (`onExitRequested`), which
    // stops the daemon before quitting.
    menu.addItem(
      withTitle: NSLocalizedString("statusMenu.quit", comment: ""),
      action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    item.menu = menu
    return item
  }
}

/// What Dart asks the runner through the generated bridge
/// (`pigeons/desktop_shell.dart`): the finished-file notifications and the
/// picker of the copies' folder.
final class DesktopShell: DesktopShellHostApi {
  private let notifications: DownloadNotifications
  private let window: () -> NSWindow?

  init(notifications: DownloadNotifications, window: @escaping () -> NSWindow?) {
    self.notifications = notifications
    self.window = window
  }

  func notifyDownloadFinished(fileName: String) throws {
    notifications.notifyDownloadFinished(fileName: fileName)
  }

  // Folders only, one, with «New Folder». The app is not sandboxed: the chosen
  // folder needs no bookmark to stay reachable at the next starts. If it is
  // picked in Documents, Desktop or an external disk, macOS (TCC) may ask for
  // permission once at the first write; choosing it in the panel usually
  // grants it. Whether it can be used is the plugin's call, not the panel's.
  func chooseFolder(completion: @escaping (Result<String?, Error>) -> Void) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = true
    panel.prompt = NSLocalizedString("folderPanel.prompt", comment: "")
    let finish = { (response: NSApplication.ModalResponse) in
      completion(.success(response == .OK ? panel.url?.path : nil))
    }
    // On the window, if it is visible: a detached panel can end up behind it.
    if let window = window(), window.isVisible {
      panel.beginSheetModal(for: window, completionHandler: finish)
    } else {
      panel.begin(completionHandler: finish)
    }
  }
}

/// The finished-file notifications, requested by Dart through [DesktopShell].
/// The text is the runner's, in `*.lproj/Localizable.strings`, as Android's
/// notifications are in `strings.xml`: only the file name comes from Dart.
final class DownloadNotifications: NSObject, UNUserNotificationCenterDelegate {
  private var onOpen: (() -> Void)?

  func start(onOpen: @escaping () -> Void) {
    self.onOpen = onOpen
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    // Permission is asked at launch, not at the first finished file: by then
    // whoever uses the Mac may not be there, and that notification would be
    // lost.
    //
    // The outcome goes to the log: a denied permission does not make `add`
    // fail, which answers without error even when the system then shows
    // nothing. Denied once (even just by quitting the app with the request
    // still on screen), macOS does not ask again: it is turned back on from
    // System Settings > Notifications.
    center.requestAuthorization(options: [.alert, .sound]) { granted, error in
      if let error = error {
        NSLog("Notifications: permission not granted: %@", "\(error)")
      } else if !granted {
        NSLog("Notifications: permission not granted")
      }
    }
  }

  func notifyDownloadFinished(fileName: String) {
    let content = UNMutableNotificationContent()
    content.title = NSLocalizedString("notification.downloadFinished.title", comment: "")
    content.body = fileName
    content.sound = .default
    let center = UNUserNotificationCenter.current()
    center.add(
      UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
    ) { error in
      if let error = error { NSLog("Notifications: finished file not announced: %@", "\(error)") }
    }
    // With the permission denied `add` succeeds anyway and the notification
    // is not shown: without this line the log would say nothing.
    center.getNotificationSettings { settings in
      switch settings.authorizationStatus {
      case .authorized, .provisional: break
      default:
        NSLog(
          "Notifications: finished file not shown, permission %ld (denied or never asked)",
          settings.authorizationStatus.rawValue)
      }
    }
  }

  // Even with the app in the foreground: the window may be on another
  // desktop, or behind another app that does not cover it entirely.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }

  // A click on the notification reopens the window, even if it was closed.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    DispatchQueue.main.async { self.onOpen?() }
    completionHandler()
  }
}
