import Foundation

public struct DisplaySettings: Codable, Equatable, Sendable {
  /// Shows Zeroframe Display in the menu bar and starts it at login.
  public var isOn = false
  /// Turns the built-in display off while an external display shows a picture.
  public var turnsOffBuiltIn = false
  /// Turns the gaming mode on while a game runs.
  public var followsGames = false
  /// The mode that the user chose for a display, by its key.
  var modes: [String: DisplayMode] = [:]
  /// The mode for games, by the key of the display.
  var gamingModes: [String: DisplayMode] = [:]
  /// Modes that the user saw and kept, by the key of the display.
  var provenModes: [String: Set<DisplayMode>] = [:]

  public init() {}
}

public struct DisplaySettingsFile: Sendable {
  /// Tells a running app that another program changed the file.
  public static let didChange = Notification.Name("com.docksdocks.zeroframe-mac.display-settings")

  private let file: SavedFile<DisplaySettings>

  public init(home: URL) {
    file = SavedFile(home: home, name: "display.json")
  }

  /// A damaged file counts as no choice, and then no display turns off.
  public func read() -> DisplaySettings {
    (try? file.read()) ?? DisplaySettings()
  }

  public func write(_ settings: DisplaySettings) throws {
    try file.write(settings)
  }
}
