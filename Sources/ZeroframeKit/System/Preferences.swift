import Foundation

/// A value in the settings of macOS.
public enum PreferenceValue: Codable, Equatable, Sendable {
  case bool(Bool)
  case int(Int)
  case double(Double)
  /// Any other type, as a property list, so that an undo restores it exactly.
  case other(Data)

  init?(_ object: Any?) {
    guard let object else { return nil }
    if let number = object as? NSNumber {
      if CFGetTypeID(number) == CFBooleanGetTypeID() {
        self = .bool(number.boolValue)
      } else if CFNumberIsFloatType(number) {
        self = .double(number.doubleValue)
      } else {
        self = .int(number.intValue)
      }
      return
    }
    guard
      let data = try? PropertyListSerialization.data(
        fromPropertyList: [object], format: .binary, options: 0)
    else { return nil }
    self = .other(data)
  }

  var object: Any? {
    switch self {
    case .bool(let value): value
    case .int(let value): value
    case .double(let value): value
    case .other(let data):
      (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [Any])?.first
    }
  }

  /// macOS stores the same choice as `true`, `1`, or `1.0`.
  func means(_ other: PreferenceValue?) -> Bool {
    guard let mine = number, let other = other?.number else { return self == other }
    return mine == other
  }

  private var number: Double? {
    switch self {
    case .bool(let value): value ? 1 : 0
    case .int(let value): Double(value)
    case .double(let value): value
    case .other: nil
    }
  }
}

/// Where macOS keeps one setting of the user.
struct PreferencePlace: Hashable, Sendable {
  /// The settings that all apps share.
  static let allApps = "NSGlobalDomain"

  let domain: String
  let key: String

  var id: String { "\(domain) \(key)" }
}

/// Reads and writes settings of the user. It needs no password.
struct Preferences: Sendable {
  var read: @Sendable (PreferencePlace) -> PreferenceValue?
  /// Nil removes the value, and then the standard of macOS applies.
  var write: @Sendable (PreferencePlace, PreferenceValue?) -> Void
  /// True when an organization controls the setting.
  var isManaged: @Sendable (PreferencePlace) -> Bool

  static let macOS = Preferences(
    read: { place in
      CFPreferencesSynchronize(app(place), kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
      return PreferenceValue(
        CFPreferencesCopyValue(
          place.key as CFString, app(place), kCFPreferencesCurrentUser, kCFPreferencesAnyHost))
    },
    write: { place, value in
      CFPreferencesSetValue(
        place.key as CFString, value?.object as CFPropertyList?, app(place),
        kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
      CFPreferencesSynchronize(app(place), kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    },
    isManaged: { CFPreferencesAppValueIsForced($0.key as CFString, app($0)) })

  private static func app(_ place: PreferencePlace) -> CFString {
    place.domain == PreferencePlace.allApps
      ? kCFPreferencesAnyApplication : place.domain as CFString
  }
}
