import Foundation
import Synchronization
import Testing

@testable import ZeroframeKit

/// Settings of macOS that exist only in a test.
private final class FakeMac: Sendable {
  let values: Mutex<[PreferencePlace: PreferenceValue]>
  let dockRestarts = Mutex(0)
  let refusesChanges: Bool
  let beforeWrite: @Sendable () -> Void

  init(
    _ values: [PreferencePlace: PreferenceValue] = [:], refusesChanges: Bool = false,
    beforeWrite: @escaping @Sendable () -> Void = {}
  ) {
    self.values = Mutex(values)
    self.refusesChanges = refusesChanges
    self.beforeWrite = beforeWrite
  }

  func settings(_ test: TestHome) -> SystemSettings {
    SystemSettings(
      home: test.home,
      preferences: Preferences(
        read: { place in self.values.withLock { $0[place] } },
        write: { place, value in
          self.beforeWrite()
          if !self.refusesChanges { self.values.withLock { $0[place] = value } }
        }, isManaged: { _ in false }),
      restartDock: { self.dockRestarts.withLock { $0 += 1 } })
  }
}

private func setting(_ id: String) -> SystemSetting {
  SystemSettings.all.first { $0.id == id }!
}

@Suite struct SystemSettingsTests {
  private let delay = PreferencePlace(domain: "com.apple.dock", key: "autohide-delay")
  private let journal = "Library/Application Support/Zeroframe/system-settings.json"

  @Test func offBringsBackExactlyTheFormerValues() throws {
    let list = try #require(PreferenceValue(["a", "b"]))
    for former in [PreferenceValue.double(0.2), list, nil] {
      let test = try TestHome()
      let mac = FakeMac(former.map { [delay: $0] } ?? [:])
      let settings = mac.settings(test)
      let before = mac.values.withLock { $0 }

      try settings.set(setting("dock-hide"), on: true)
      #expect(settings.isOn(setting("dock-hide")))
      #expect(mac.values.withLock { $0.count } == 2)
      try settings.set(setting("dock-hide"), on: false)
      #expect(mac.values.withLock { $0 } == before)
      #expect(mac.dockRestarts.withLock { $0 } == 2)
    }
  }

  @Test func aChangeOfTheUserAfterwardsBecomesTheNewFormerValue() throws {
    let test = try TestHome()
    let mac = FakeMac()
    let settings = mac.settings(test)
    try settings.set(setting("dock-hide"), on: true)
    mac.values.withLock { $0[delay] = .double(0.5) }
    #expect(!settings.isOn(setting("dock-hide")))
    try settings.set(setting("dock-hide"), on: true)
    try settings.set(setting("dock-hide"), on: false)
    #expect(mac.values.withLock { $0 } == [delay: .double(0.5)])
  }

  @Test func aChoiceMadeInSystemSettingsCountsAsOn() throws {
    let test = try TestHome()
    let ads = PreferencePlace(domain: "com.apple.AdLib", key: "allowApplePersonalizedAdvertising")
    let mac = FakeMac([ads: .int(0)])
    let settings = mac.settings(test)
    #expect(settings.isOn(setting("ads")))
    try settings.set(setting("ads"), on: false)
    #expect(mac.values.withLock { $0 }.isEmpty)
  }

  @Test func theUndoIsOnTheDiskBeforeTheChange() throws {
    let test = try TestHome()
    let wasSaved = Mutex<[Bool]>([])
    let mac = FakeMac(beforeWrite: { [journal] in
      wasSaved.withLock { $0.append(test.exists(journal)) }
    })
    try mac.settings(test).set(setting("widgets"), on: true)
    #expect(wasSaved.withLock { $0 } == [true, true])
  }

  @Test func aDamagedUndoFileStopsTheChange() throws {
    let test = try TestHome()
    try test.write(journal, "{ broken")
    let mac = FakeMac()
    #expect(throws: (any Error).self) { try mac.settings(test).set(setting("widgets"), on: true) }
    #expect(mac.values.withLock { $0 }.isEmpty)
    #expect(test.text(journal) == "{ broken")
  }

  @Test func reportsAChangeThatMacOSIgnores() throws {
    let test = try TestHome()
    let mac = FakeMac(refusesChanges: true)
    #expect(throws: (any Error).self) { try mac.settings(test).set(setting("dock-hide"), on: true) }
    #expect(mac.dockRestarts.withLock { $0 } == 0)
  }

  /// Two settings with the same place would destroy the undo of each other.
  @Test func noTwoSettingsChangeTheSamePlace() {
    let places = SystemSettings.all.flatMap(\.changes.keys)
    #expect(Set(places).count == places.count)
    #expect(Set(SystemSettings.all.map(\.id)).count == SystemSettings.all.count)
  }
}

@Suite struct BackgroundReportTests {
  @Test func countsOnlyServicesOfApple() {
    let report = BackgroundReport(processes: {
      [
        .init(path: "/Applications/Parsec.app/Contents/MacOS/parsecd", processorTime: 9, memory: 9),
        .init(
          path: "/System/Library/PrivateFrameworks/CoreParsec.framework/parsecd", processorTime: 1,
          memory: 10),
        .init(path: "/usr/libexec/duetexpertd", processorTime: 2, memory: 20),
        .init(path: "/usr/libexec/assistantd", processorTime: 5, memory: 1),
        .init(path: "/usr/libexec/something-else", processorTime: 50, memory: 50),
      ]
    })
    let costs = report.costs()
    #expect(costs.map(\.topic.id) == ["siri", "predictions"])
    #expect(costs.map(\.processorTime) == [5, 3])
    #expect(costs.map(\.memory) == [1, 30])
  }
}

@Suite struct SystemStorageTests {
  @Test func addsOnlyFoldersWithTheRightName() throws {
    let test = try TestHome()
    try test.write("assets/Runtime_one/file", String(repeating: "x", count: 100_000))
    let one = Scanner.bytes(in: test.home.appendingPathComponent("assets"), prefix: "Runtime")
    try test.write("assets/Runtime_two/file", String(repeating: "x", count: 100_000))
    try test.write("assets/Fonts/file", String(repeating: "x", count: 100_000))
    #expect(one >= 100_000)
    #expect(
      Scanner.bytes(in: test.home.appendingPathComponent("assets"), prefix: "Runtime") == 2 * one)
  }

  @Test func theCommandNeedsAKnownSettingAndADirection() throws {
    #expect(try Command(["system"]) == .system)
    #expect(try Command(["system", "widgets", "on"]) == .changeSystem(id: "widgets", isOn: true))
    #expect(try Command(["system", "widgets", "off"]) == .changeSystem(id: "widgets", isOn: false))
    for wrong in [["widgets"], ["on"], ["nothing", "on"], ["widgets", "on", "off"]] {
      #expect(throws: UsageError.self) { try Command(["system"] + wrong) }
    }
  }
}
