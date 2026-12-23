import Darwin
import Foundation
import Testing

@testable import ZeroframeKit

@Suite struct PathGuardTests {
  @Test(arguments: ["", "..", "../other", "a/../..", "/etc", "a//b", "a/./b"])
  func refusesAPathThatCanLeaveTheHomeFolder(path: String) throws {
    let test = try TestHome()
    try test.write("a/b/file")
    #expect(throws: Refusal.outsideHome) { try PathGuard(home: test.home).folder(path) }
  }

  @Test(arguments: ["linked", "linked/cache"])
  func refusesALinkAnywhereInThePath(path: String) throws {
    let test = try TestHome()
    let real = try test.write("photos/cache/photo").deletingLastPathComponent()
    try FileManager.default.createSymbolicLink(
      at: test.home.appendingPathComponent("linked"),
      withDestinationURL: real.deletingLastPathComponent())
    do {
      _ = try PathGuard(home: test.home).folder(path)
      Issue.record("The guard followed a link.")
    } catch .symbolicLink {}
  }

  @Test func refusesAFileAndAFolderOfAnotherUser() throws {
    let test = try TestHome()
    try test.write("cache/file")
    #expect(throws: Refusal.notAFolder) { try PathGuard(home: test.home).folder("cache/file") }
    #expect(throws: Refusal.otherOwner) {
      try PathGuard(home: test.home, user: getuid() + 1).folder("cache")
    }
  }

  @Test func namesCannotSendCommandsToTheTerminal() {
    #expect(
      printable("a\u{1B}]0;title\u{7}\nb\u{202E}c") == "a\u{FFFD}]0;title\u{FFFD}\u{FFFD}b\u{FFFD}c"
    )
    #expect(printable("Ação 日本") == "Ação 日本")
  }
}

@Suite struct CatalogTests {
  /// Places that hold work or secrets, that only their owner may change, or
  /// that make macOS ask the user when a program looks at them.
  static let protected = [
    ".cache/uv", ".gnupg", ".ssh", "Desktop", "Documents", "Downloads", "Library/Caches/JetBrains",
    "Library/Containers", "Library/Group Containers", "Library/Keychains", "Library/Mail",
    "Library/Messages", "Library/Mobile Documents",
    "Library/pnpm", "Movies", "Music", "Pictures",
  ]

  @Test(arguments: Catalog.items.flatMap(\.paths))
  func neverTouchesAProtectedPlace(path: String) {
    for place in Self.protected {
      #expect(!"\(path)/".hasPrefix("\(place)/"), "\(path) is inside \(place)")
      #expect(!"\(place)/".hasPrefix("\(path)/"), "\(path) contains \(place)")
    }
  }

  @Test func cleanWithoutNamesLeavesDataThatNeedsADecision() {
    let ids = Set(Command.selection([]).map(\.id))
    #expect(ids.contains("npm"))
    #expect(
      ids.isDisjoint(with: ["android-emulators", "huggingface", "playwright", "xcode-archives"]))
    #expect(Command.selection(["huggingface"]).map(\.id) == ["huggingface"])
  }
}

@Suite struct UsageTests {
  @Test func findsAFileThatThisProcessHoldsOpen() throws {
    let test = try TestHome()
    let file = try test.write(".npm/_cacache/index")
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    let usage = UsageProbe(runningApp: { _ in nil }, openFiles: UsageProbe.system.openFiles)
    let finding = try #require(Scanner(home: test.home, usage: usage).scan([item("npm")]).first)
    guard case .inUse = finding.refusal else {
      Issue.record("An open file did not block the cleanup.")
      return
    }
  }

  @Test(arguments: [true, false])
  func findsAProcessThatRunsFromOrWorksInTheFolder(runsFromIt: Bool) throws {
    let test = try TestHome()
    let folder = try test.write(".npm/_cacache/index").deletingLastPathComponent()
    let copy = folder.appendingPathComponent("tool")
    try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/sleep"), to: copy)
    let process = Process()
    process.executableURL = runsFromIt ? copy : URL(fileURLWithPath: "/bin/sleep")
    process.currentDirectoryURL = runsFromIt ? URL(fileURLWithPath: "/") : folder
    process.arguments = ["30"]
    try process.run()
    defer { process.terminate() }
    let usage = UsageProbe(runningApp: { _ in nil }, openFiles: UsageProbe.system.openFiles)
    let finding = try #require(Scanner(home: test.home, usage: usage).scan([item("npm")]).first)
    #expect(finding.refusal == .inUse(runsFromIt ? "tool" : "sleep"))
  }

  @Test func aFileInANeighbourFolderDoesNotBlock() throws {
    let test = try TestHome()
    try test.write(".npm/_cacache/index")
    let cache = try PathGuard(home: test.home).folder(".npm/_cacache").path
    let neighbour = cache + "-old/index"
    let usage = UsageProbe(
      runningApp: { _ in nil }, openFiles: { [OpenFile(path: neighbour, process: "node")] })
    let finding = try #require(Scanner(home: test.home, usage: usage).scan([item("npm")]).first)
    #expect(finding.refusal == nil)
  }
}
