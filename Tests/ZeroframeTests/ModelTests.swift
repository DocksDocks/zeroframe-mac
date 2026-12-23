import Foundation
import Testing
import os

@testable import ZeroframeApp
@testable import ZeroframeKit

/// Stands in for the Search Privacy list of macOS.
private final class PrivacyList: Sendable {
  private let paths = OSAllocatedUnfairLock(initialState: Set<String>())
  private let refused: String?

  init(refuses name: String? = nil) { refused = name }

  var exclusions: SpotlightExclusions {
    SpotlightExclusions(
      read: { self.paths.withLock { Array($0) } },
      write: { path, excluded in
        if let refused = self.refused, path.hasSuffix(refused) { return EPERM }
        self.paths.withLock { _ = excluded ? $0.insert(path).inserted : $0.remove(path) != nil }
        return 0
      })
  }
}

@Suite struct ExclusionTests {
  @Test func reportsAChangeThatMacOSRefusesOrIgnores() {
    let folder = URL(fileURLWithPath: "/work", isDirectory: true)
    let refusing = SpotlightExclusions(read: { [] }, write: { _, _ in EPERM })
    #expect(throws: SpotlightExclusions.Failure.refused(code: EPERM)) {
      try refusing.set(folder, excluded: true)
    }
    let ignoring = SpotlightExclusions(read: { [] }, write: { _, _ in 0 })
    #expect(throws: SpotlightExclusions.Failure.notApplied) {
      try ignoring.set(folder, excluded: true)
    }
  }
}

@MainActor @Suite struct ModelTests {
  private func model(_ test: TestHome, _ list: PrivacyList = PrivacyList()) async throws -> Model {
    try test.write("projects/app/.git/HEAD")
    try test.write("Pictures/photo")
    try test.write(
      ".npm/_cacache/index", String(repeating: "x", count: Int(Model.smallestCleanup)))
    try test.write(".cache/huggingface/hub/model")
    let model = Model(
      engine: Engine(
        home: test.home, usage: .idle, trash: test.trash, count: { _ in 5000 },
        exclusions: list.exclusions))
    await model.scan()
    return model
  }

  @Test func oneClickChangesOnlyWhatIsRecommendedAndCanGoBack() async throws {
    let test = try TestHome()
    let model = try await model(test)
    await model.applyRecommendations()

    #expect(model.excluded.map(\.lastPathComponent) == ["projects"])
    #expect(!test.exists(".npm/_cacache"))
    #expect(test.exists(".cache/huggingface/hub/model"))
    #expect(model.suggested.isEmpty)
    #expect(model.safe.isEmpty)
    #expect(model.notice?.isProblem == false)

    await model.undo()
    await model.include(try #require(model.excluded.first))
    #expect(test.exists(".npm/_cacache/index"))
    #expect(model.excluded.isEmpty)
    #expect(model.suggested.map(\.url.lastPathComponent) == ["projects"])
  }

  @Test func selectsAndCleansOnlyOldProjectsThatAreNotKept() async throws {
    let test = try TestHome()
    for app in ["old", "kept", "new"] {
      try test.write("work/\(app)/Cargo.toml")
      try test.write("work/\(app)/target/bin")
      guard app != "new" else { continue }
      for file in ["Cargo.toml", "target/bin", "target"] {
        try FileManager.default.setAttributes(
          [.modificationDate: Date(timeIntervalSinceNow: -40 * 86_400)],
          ofItemAtPath: test.home.appendingPathComponent("work/\(app)/\(file)").path)
      }
    }
    let model = Model(
      engine: Engine(home: test.home, usage: .idle, trash: test.trash, count: { _ in 0 }))
    await model.scan()
    let kept = try #require(model.projects?.first { $0.url.lastPathComponent == "kept" }).url
    await model.keep(kept, true, for: .cleanup)

    let month = model.projects(unusedForDays: UnusedAge.month.days)
    #expect(month.map(\.url.lastPathComponent) == ["old"])
    await model.clean(month)
    #expect(!test.exists("work/old/target"))
    #expect(test.exists("work/kept/target/bin"))
    #expect(test.exists("work/new/target/bin"))
    await model.undo()
    #expect(test.exists("work/old/target/bin"))
  }

  @Test func aTinyCacheIsNotRecommended() async throws {
    let test = try TestHome()
    try test.write(".npm/_cacache/index")
    let model = Model(engine: Engine(home: test.home, usage: .idle, trash: test.trash))
    await model.scan()
    #expect(model.safe.map(\.item.id) == ["npm"])
    #expect(model.recommended.isEmpty)
  }

  @Test func aRefusedFolderIsReportedAndDoesNotStopTheCleanup() async throws {
    let test = try TestHome()
    let model = try await model(test, PrivacyList(refuses: "projects"))
    await model.applyRecommendations()

    #expect(model.notice?.isProblem == true)
    #expect(model.notice?.text.contains("projects") == true)
    #expect(model.suggested.count == 1)
    #expect(!test.exists(".npm/_cacache"))
  }
}
