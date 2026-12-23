import AppKit

/// One thing in macOS that a person can switch.
public struct SystemSetting: Identifiable, Sendable {
  public enum Group: String, CaseIterable, Sendable {
    case faster = "Faster"
    case calmer = "Calmer"
    case privacy = "More private"
  }

  /// When the change becomes visible.
  public enum Start: Sendable {
    case atOnce
    /// The Dock starts again, which takes about a second.
    case dockRestart
    case nextAppStart
    case nextLogin

    public var note: String? {
      switch self {
      case .atOnce: nil
      case .dockRestart: "The Dock restarts for a second."
      case .nextAppStart: "Works in apps that you open after the change."
      case .nextLogin: "Works after the next login."
      }
    }
  }

  public let id: String
  public let group: Group
  public let name: String
  /// What changes, and what the user no longer has.
  public let effect: String
  public let start: Start
  let changes: [PreferencePlace: PreferenceValue]
}

public struct SystemSettings: Sendable {
  /// The values from before a change, by place. A missing value was not set.
  private struct Former: Codable {
    var values: [String: PreferenceValue?] = [:]
  }

  private let preferences: Preferences
  private let file: SavedFile<Former>
  private let restartDock: @Sendable () -> Void

  public init(home: URL) {
    self.init(home: home, preferences: .macOS, restartDock: Self.restartDock)
  }

  init(home: URL, preferences: Preferences, restartDock: @escaping @Sendable () -> Void) {
    self.preferences = preferences
    self.restartDock = restartDock
    file = SavedFile(home: home, name: "system-settings.json")
  }

  public func isOn(_ setting: SystemSetting) -> Bool {
    setting.changes.allSatisfy { $1.means(preferences.read($0)) }
  }

  public func isManaged(_ setting: SystemSetting) -> Bool {
    setting.changes.keys.contains(where: preferences.isManaged)
  }

  /// Off brings the former value back, also when the user had an own one.
  public func set(_ setting: SystemSetting, on isOn: Bool) throws {
    guard self.isOn(setting) != isOn else { return }
    var former = try file.read() ?? Former()
    if isOn {
      for (place, value) in setting.changes {
        let current = preferences.read(place)
        if !value.means(current) { former.values[place.id] = .some(current) }
      }
      // The undo must exist before the change.
      try file.write(former)
      for (place, value) in setting.changes { preferences.write(place, value) }
    } else {
      for place in setting.changes.keys {
        preferences.write(place, former.values.removeValue(forKey: place.id) ?? nil)
      }
      try file.write(former)
    }
    guard self.isOn(setting) == isOn else {
      throw CocoaError(.fileWriteNoPermission)
    }
    if setting.start == .dockRestart { restartDock() }
  }

  /// macOS starts the Dock again by itself.
  private static let restartDock: @Sendable () -> Void = {
    for dock in NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock") {
      dock.terminate()
    }
  }
}

extension SystemSettings {
  private static let dock = "com.apple.dock"
  private static let windows = "com.apple.WindowManager"
  private static let siri = "com.apple.assistant.support"
  /// System Settings writes this number when a person does not want to share.
  private static let doesNotShare = PreferenceValue.int(2)

  /// Only settings whose names exist in the programs of macOS 26.
  public static let all: [SystemSetting] = [
    SystemSetting(
      id: "dock-hide", group: .faster, name: "Show and hide the Dock at once",
      effect: "Only for a Dock that hides itself.", start: .dockRestart,
      changes: [
        .init(domain: dock, key: "autohide-delay"): .double(0),
        .init(domain: dock, key: "autohide-time-modifier"): .double(0),
      ]),
    SystemSetting(
      id: "dock-bounce", group: .faster, name: "No bouncing icons in the Dock",
      effect: "You then no longer see that a slow app is about to open.", start: .dockRestart,
      changes: [.init(domain: dock, key: "launchanim"): .bool(false)]),
    SystemSetting(
      id: "window-opening", group: .faster, name: "Open windows without an animation",
      effect: "New windows appear at once.", start: .nextAppStart,
      changes: [
        .init(domain: PreferencePlace.allApps, key: "NSAutomaticWindowAnimationsEnabled"):
          .bool(false)
      ]),
    SystemSetting(
      id: "window-resize", group: .faster, name: "Resize windows and dialogs at once",
      effect: "Dialogs for opening and saving files unfold without a delay.",
      start: .nextAppStart,
      changes: [
        .init(domain: PreferencePlace.allApps, key: "NSWindowResizeTime"): .double(0.001)
      ]),
    SystemSetting(
      id: "wallpaper-click", group: .calmer, name: "Keep windows after a click on the wallpaper",
      effect: "A click beside a window no longer moves all windows away. To see the desktop, "
        + "spread your thumb and three fingers on the trackpad.",
      start: .atOnce,
      changes: [.init(domain: windows, key: "EnableStandardClickToShowDesktop"): .bool(false)]),
    SystemSetting(
      id: "widgets", group: .calmer, name: "No widgets on the desktop",
      effect: "They stay in the Notification Center.", start: .atOnce,
      changes: [
        .init(domain: windows, key: "StandardHideWidgets"): .bool(true),
        .init(domain: windows, key: "StageManagerHideWidgets"): .bool(true),
      ]),
    SystemSetting(
      id: "dock-recents", group: .calmer, name: "No suggested and recent apps in the Dock",
      effect: "The Dock shows only the apps that you put there and the apps that run.",
      start: .dockRestart,
      changes: [.init(domain: dock, key: "show-recents"): .bool(false)]),
    SystemSetting(
      id: "ads", group: .privacy, name: "No personalized ads from Apple",
      effect: "Apple does not use your data to choose ads in the App Store, News, and Stocks.",
      start: .atOnce,
      changes: [
        .init(domain: "com.apple.AdLib", key: "allowApplePersonalizedAdvertising"): .bool(false)
      ]),
    SystemSetting(
      id: "siri-recordings", group: .privacy, name: "Do not share Siri and dictation recordings",
      effect: "Apple does not store and check your recordings to improve Siri.",
      start: .atOnce,
      changes: [.init(domain: siri, key: "Siri Data Sharing Opt-In Status"): doesNotShare]),
    SystemSetting(
      id: "search-sharing", group: .privacy, name: "Do not share searches",
      effect: "Apple does not store your searches in Safari, Siri, and Spotlight to improve them.",
      start: .atOnce,
      changes: [.init(domain: siri, key: "Search Queries Data Sharing Status"): doesNotShare]),
    SystemSetting(
      id: "network-files", group: .privacy, name: "No hidden files on network drives",
      effect: "Finder leaves no .DS_Store files in shared folders. They contain names of your "
        + "files. Finder then forgets the view that you chose for these folders.",
      start: .nextLogin,
      changes: [
        .init(domain: "com.apple.desktopservices", key: "DSDontWriteNetworkStores"): .bool(true)
      ]),
  ]
}

/// A switch in System Settings that macOS protects against other programs.
public struct ManualSetting: Identifiable, Sendable {
  public let name: String
  /// The way to the switch, with the names that System Settings shows.
  public let place: String
  let page: String

  public var id: String { name }
  public var url: URL { URL(string: "x-apple.systempreferences:\(page)")! }

  public static let all: [ManualSetting] = [
    ManualSetting(
      name: "Less movement on the screen",
      place: "Accessibility > Motion. Turn on “Reduce motion”.",
      page: "com.apple.Accessibility-Settings.extension?AX_REDUCE_MOTION"),
    ManualSetting(
      name: "Plain menus and bars without transparency",
      place: "Accessibility > Display. Turn on “Reduce transparency”.",
      page: "com.apple.Accessibility-Settings.extension?AX_REDUCE_TRANSPARENCY"),
    ManualSetting(
      name: "No Siri or Apple Intelligence",
      place: "Apple Intelligence & Siri. Turn off what you do not use.",
      page: "com.apple.Siri-Settings.extension"),
    ManualSetting(
      name: "No usage data for Apple",
      place:
        "Privacy & Security > Analytics & Improvements. Turn off what you do not want to share.",
      page: "com.apple.settings.PrivacySecurity.extension?Privacy_Analytics"),
  ]
}
