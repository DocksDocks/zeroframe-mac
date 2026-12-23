import AppKit

/// Tells the controller about every change that can matter for a display.
@MainActor
final class SystemEvents {
  /// Without these events, the built-in display could stay off during sleep.
  private(set) var reportsSleep = false
  private weak var controller: DisplayController?
  private var power: PowerEvents?
  private var observers: [(NotificationCenter, NSObjectProtocol)] = []

  init(controller: DisplayController) {
    self.controller = controller
    let power = PowerEvents(
      willSleep: { [weak controller] in controller?.restoreBuiltIn() },
      // The displays still change for a short time after a wake.
      didChange: { [weak controller] in controller?.evaluateSoon(after: .milliseconds(1500)) })
    reportsSleep = power.start()
    self.power = power
    CGDisplayRegisterReconfigurationCallback(
      Self.displaysChanged, Unmanaged.passUnretained(self).toOpaque())

    let workspace = NSWorkspace.shared.notificationCenter
    // The sign-in screen or a power off can follow. This app cannot act there.
    for name in [
      NSWorkspace.willPowerOffNotification, NSWorkspace.sessionDidResignActiveNotification,
    ] {
      observe(name, in: workspace) { $0.restoreBuiltIn() }
    }
    for name in [
      NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
      NSWorkspace.sessionDidBecomeActiveNotification,
    ] {
      observe(name, in: workspace) { $0.evaluateSoon() }
    }
    for name in [
      NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
    ] {
      observe(name, in: workspace) { $0.appsChanged() }
    }
    let distributed = DistributedNotificationCenter.default()
    observe(Notification.Name("com.apple.screenIsLocked"), in: distributed) { $0.restoreBuiltIn() }
    observe(Notification.Name("com.apple.screenIsUnlocked"), in: distributed) { $0.evaluateSoon() }
    observe(DisplaySettingsFile.didChange, in: distributed) { $0.evaluate() }
  }

  func stop() {
    power?.stop()
    CGDisplayRemoveReconfigurationCallback(
      Self.displaysChanged, Unmanaged.passUnretained(self).toOpaque())
    for (center, observer) in observers { center.removeObserver(observer) }
    observers = []
  }

  private func observe(
    _ name: Notification.Name, in center: NotificationCenter,
    _ react: @escaping @MainActor (DisplayController) -> Void
  ) {
    let observer = center.addObserver(forName: name, object: nil, queue: .main) {
      [weak controller] _ in
      MainActor.assumeIsolated { if let controller { react(controller) } }
    }
    observers.append((center, observer))
  }

  private static let displaysChanged: CGDisplayReconfigurationCallBack = { id, flags, owner in
    // macOS calls before and after each change. Only the second call matters.
    guard !flags.contains(.beginConfigurationFlag), let owner else { return }
    let events = Unmanaged<SystemEvents>.fromOpaque(owner).takeUnretainedValue()
    MainActor.assumeIsolated {
      if !flags.isDisjoint(with: [.addFlag, .removeFlag]) {
        events.controller?.displaysChanged(id)
      } else {
        events.controller?.evaluateSoon()
      }
    }
  }
}
