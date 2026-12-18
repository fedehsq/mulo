import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }

  // The red X and Cmd-W hide the window instead of closing it: the app stays
  // in the menu bar, and the engine keeps going. A window really closed would
  // take Flutter's view with it; hidden, it reopens as it was (from the Dock or
  // the menu bar, see `AppDelegate.showMainWindow`). Flutter sees it as
  // `hidden`: the app calls `onHide`, which suspends an open preview.
  override func performClose(_ sender: Any?) {
    orderOut(sender)
  }
}
