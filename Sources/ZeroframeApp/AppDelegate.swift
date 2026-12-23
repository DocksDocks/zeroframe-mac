import AppKit
import ZeroframeKit

/// Keeps Zeroframe Display alive without a window, and restores the displays at
/// the end.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  static let startsInBackground = CommandLine.arguments.contains(LoginStart.backgroundArgument)

  let display = DisplayController(home: FileManager.default.homeDirectoryForCurrentUser)
  let loginStart = LoginStart(home: FileManager.default.homeDirectoryForCurrentUser)
  /// Only a view can open a window, so the menu bar icon provides this.
  var openMainWindow: (() -> Void)?
  private var endSignal: DispatchSourceSignal?

  func applicationWillFinishLaunching(_ notification: Notification) {
    leaveToRunningCopy()
    if Self.startsInBackground { NSApp.setActivationPolicy(.accessory) }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    // macOS ends background apps with this signal, and the displays must return.
    signal(SIGTERM, SIG_IGN)
    endSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    endSignal?.setEventHandler { NSApp.terminate(nil) }
    endSignal?.resume()
    guard display.settings.isOn else {
      // Without a window and a menu bar icon, nobody could see or quit the app.
      if Self.startsInBackground { NSApp.terminate(nil) }
      return
    }
    display.start()
    // The app can have a new place or a new version since the last start.
    do { try loginStart.set(true) } catch {
      log.error("Start at login: \(error.localizedDescription, privacy: .public)")
    }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    !display.settings.isOn
  }

  /// SwiftUI opens no window here after a start in the background.
  func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows: Bool
  ) -> Bool {
    guard let openMainWindow else { return true }
    openMainWindow()
    return false
  }

  func applicationWillTerminate(_ notification: Notification) {
    display.stop()
  }

  /// Two copies would work against each other on the same displays.
  private func leaveToRunningCopy() {
    guard let id = Bundle.main.bundleIdentifier,
      let other = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        .first(where: { $0 != .current }), let url = other.bundleURL
    else { return }
    guard !Self.startsInBackground else { exit(EXIT_SUCCESS) }
    NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, _ in
      exit(EXIT_SUCCESS)
    }
  }
}
