import IOKit
import IOKit.pwr_mgt

/// Reports sleep, wake, and changes of the lid.
@MainActor
final class PowerEvents {
  private let willSleep: () -> Void
  private let didChange: () -> Void
  private var connection: io_connect_t = 0
  private var port: IONotificationPortRef?
  private var sleepNotifier: io_object_t = 0
  private var lidNotifier: io_object_t = 0

  /// `willSleep` must finish its work before it returns. macOS turns the
  /// displays off right after that.
  init(willSleep: @escaping () -> Void, didChange: @escaping () -> Void) {
    self.willSleep = willSleep
    self.didChange = didChange
  }

  /// Returns false when macOS refuses, and then reports nothing.
  func start() -> Bool {
    let owner = Unmanaged.passUnretained(self).toOpaque()
    connection = IORegisterForSystemPower(owner, &port, Self.receive, &sleepNotifier)
    let root = IOServiceGetMatchingService(
      kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    defer { if root != 0 { IOObjectRelease(root) } }
    guard connection != 0, let port, root != 0,
      IOServiceAddInterestNotification(
        port, root, kIOGeneralInterest, Self.receive, owner, &lidNotifier) == kIOReturnSuccess
    else {
      stop()
      return false
    }
    // The main queue delivers the events on the main thread.
    IONotificationPortSetDispatchQueue(port, .main)
    return true
  }

  func stop() {
    if sleepNotifier != 0 { IODeregisterForSystemPower(&sleepNotifier) }
    if lidNotifier != 0 { IOObjectRelease(lidNotifier) }
    if connection != 0 { IOServiceClose(connection) }
    if let port { IONotificationPortDestroy(port) }
    (sleepNotifier, lidNotifier, connection, port) = (0, 0, 0, nil)
  }

  /// Swift cannot import these values, because C defines them with macros.
  enum Message {
    static let canSleep: UInt32 = 0xE000_0270
    static let willSleep: UInt32 = 0xE000_0280
    static let didWake: UInt32 = 0xE000_0300
    static let lidChanged: UInt32 = 0xE003_4100
  }

  func handle(_ message: UInt32, acknowledge: () -> Void) {
    switch message {
    case Message.canSleep: acknowledge()
    case Message.willSleep:
      willSleep()
      acknowledge()
    case Message.didWake, Message.lidChanged: didChange()
    default: break
    }
  }

  private static let receive: IOServiceInterestCallback = { owner, _, message, argument in
    guard let owner else { return }
    let events = Unmanaged<PowerEvents>.fromOpaque(owner).takeUnretainedValue()
    let id = Int(bitPattern: argument)
    MainActor.assumeIsolated {
      events.handle(message) { IOAllowPowerChange(events.connection, id) }
    }
  }
}
