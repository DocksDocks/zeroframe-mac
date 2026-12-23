import Foundation
import Observation
import ServiceManagement
import ZeroframeKit

/// Starts Zeroframe in the background at login, and again after a crash.
@MainActor @Observable
final class LoginStart {
  /// The start at login passes this argument, so that no window opens.
  static let backgroundArgument = "--background"

  private(set) var needsApproval = false
  private let service = SMAppService.agent(plistName: "com.docksdocks.zeroframe-mac.display.plist")
  private let buildKey = "loginStartBuild"

  func update(isOn: Bool) {
    Task {
      do {
        // macOS ties the registration to one build and ignores it for another.
        let build = Self.build
        let isCurrent = UserDefaults.standard.object(forKey: buildKey) as? Date == build
        if service.status == .enabled, !isOn || !isCurrent { try await service.unregister() }
        if isOn, service.status != .enabled { try service.register() }
        UserDefaults.standard.set(build, forKey: buildKey)
      } catch {
        log.error("Start at login: \(error.localizedDescription, privacy: .public)")
      }
      needsApproval = isOn && service.status != .enabled
    }
  }

  func openSettings() { SMAppService.openSystemSettingsLoginItems() }

  private static var build: Date? {
    let file = Bundle.main.executableURL
    return try? file?.resourceValues(forKeys: [.contentModificationDateKey])
      .contentModificationDate
  }
}
