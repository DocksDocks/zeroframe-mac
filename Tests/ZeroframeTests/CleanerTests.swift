import Foundation
import Testing

@testable import ZeroframeKit

@Suite struct CleanerTests {
  static let npm = ".npm/_cacache/index"
  static let bun = ".bun/install/cache/package"

  @Test func movesOnlyTheCacheAndUndoBringsItBack() throws {
    let test = try TestHome()
    try test.write(Self.npm, "old")
    try test.write(".npm/settings", "mine")
    let cleaner = test.cleaner()

    let cleaned = try cleaner.clean([item("npm")])
    #expect(cleaned.moved.map(\.item) == ["npm"])
    #expect(!test.exists(".npm/_cacache"))
    #expect(test.text(".npm/settings") == "mine")

    let undone = try cleaner.undo()
    #expect(undone.moved.map(\.item) == ["npm"])
    #expect(test.text(Self.npm) == "old")
    #expect(try cleaner.undo().moved.isEmpty)
  }

  @Test func anOpenAppKeepsItsCache() throws {
    let test = try TestHome()
    try test.write("Library/Caches/com.spotify.client/song")
    let running = UsageProbe(
      runningApp: { $0 == "com.spotify.client" ? "Spotify" : nil }, openFiles: { [] })
    let result = try test.cleaner(usage: running).clean([item("spotify")])
    #expect(result.moved.isEmpty)
    #expect(result.skipped.first?.reason.contains("Spotify") == true)
    #expect(test.exists("Library/Caches/com.spotify.client/song"))
  }

  @Test func oneFailureDoesNotStopTheRestOrEnterTheHistory() throws {
    let test = try TestHome()
    try test.write(Self.npm)
    try test.write(Self.bun)
    let trash = test.trash
    let cleaner = test.cleaner(trash: { url in
      if url.path.contains(".npm") { throw CocoaError(.fileWriteNoPermission) }
      return try trash(url)
    })
    let result = try cleaner.clean([item("npm"), item("bun")])
    #expect(result.moved.map(\.item) == ["bun"])
    #expect(result.skipped.map(\.item) == ["npm"])
    #expect(try cleaner.undo().moved.map(\.item) == ["bun"])
    #expect(test.exists(Self.npm))
  }

  @Test(arguments: ["{ broken", nil])
  func movesNothingWithoutAUsableHistory(content: String?) throws {
    let test = try TestHome()
    try test.write(Self.npm)
    let history = "Library/Application Support/Zeroframe/history.json"
    if let content {
      try test.write(history, content)
    } else {
      try test.write("Library/Application Support", "a file blocks the folder")
    }
    #expect(throws: (any Error).self) { try test.cleaner().clean([item("npm")]) }
    #expect(test.exists(Self.npm))
  }

  @Test func undoKeepsTheNewCacheAndCanRunAgain() throws {
    let test = try TestHome()
    try test.write(Self.npm, "old")
    let cleaner = test.cleaner()
    _ = try cleaner.clean([item("npm")])
    try test.write(Self.npm, "new")

    #expect(try cleaner.undo().skipped.map(\.item) == ["npm"])
    #expect(test.text(Self.npm) == "new")

    try FileManager.default.removeItem(at: test.home.appendingPathComponent(".npm/_cacache"))
    #expect(try cleaner.undo().moved.map(\.item) == ["npm"])
    #expect(test.text(Self.npm) == "old")
  }

  @Test func undoNeverPutsBackAnotherFolderWithTheSameNameInTheTrash() throws {
    let test = try TestHome()
    try test.write(Self.bun)
    try test.write(Self.npm)
    let cleaner = test.cleaner()
    _ = try cleaner.clean([item("bun")])
    let trashed = try #require(try cleaner.clean([item("npm")]).moved.first).trashed
    try FileManager.default.removeItem(at: trashed)
    try FileManager.default.createDirectory(at: trashed, withIntermediateDirectories: true)

    #expect(try cleaner.undo().moved.map(\.item) == ["bun"])
    #expect(try cleaner.undo().moved.isEmpty)
    #expect(!test.exists(".npm/_cacache"))
  }
}
