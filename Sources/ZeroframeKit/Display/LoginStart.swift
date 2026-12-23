import Foundation
import ServiceManagement

/// Starts Zeroframe in the background at login, and again after a crash.
///
/// This is a file in the home folder and not an `SMAppService`. That service
/// starts only the first build that it saw, because the app has no developer
/// certificate. `docs/display.md` holds the measurement.
public struct LoginStart: Sendable {
  /// The start at login passes this argument, so that no window opens.
  public static let backgroundArgument = "--background"
  private static let label = "com.docksdocks.zeroframe-mac.display"

  let file: URL
  private let home: URL
  private let program: URL?
  private let trash: Cleaner.Trash

  public init(
    home: URL, program: URL? = Bundle.main.executableURL,
    trash: @escaping Cleaner.Trash = Cleaner.systemTrash
  ) {
    file = home.appendingPathComponent("Library/LaunchAgents/\(Self.label).plist")
    self.home = home
    self.program = program
    self.trash = trash
  }

  public func set(_ isOn: Bool) throws {
    guard isOn else {
      if FileManager.default.fileExists(atPath: file.path) { _ = try trash(file) }
      return
    }
    try write()
    // The user turned it on, so the Startup page must not warn about it.
    let item = StartupReport(home: home).item(file)
    if item.fingerprint != nil { try KnownStartup(home: home).set(item, known: true) }
  }

  /// True when the user turned the start off in System Settings.
  public var isBlocked: Bool {
    SMAppService.statusForLegacyPlist(at: file) == .requiresApproval
  }

  public func openSettings() { SMAppService.openSystemSettingsLoginItems() }

  private func write() throws {
    guard let program else { throw CocoaError(.fileNoSuchFile) }
    let job: [String: Any] = [
      "Label": Self.label,
      "ProgramArguments": [program.path, Self.backgroundArgument],
      "RunAtLoad": true,
      "KeepAlive": ["Crashed": true],
      "ProcessType": "Interactive",
      "AssociatedBundleIdentifiers": "com.docksdocks.zeroframe-mac",
    ]
    let content = try PropertyListSerialization.data(
      fromPropertyList: job, format: .xml, options: 0)
    guard content != (try? Data(contentsOf: file)) else { return }
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try content.write(to: file, options: .atomic)
  }
}
