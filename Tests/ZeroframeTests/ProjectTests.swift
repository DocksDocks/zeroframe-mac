import Foundation
import Testing

@testable import ZeroframeKit

/// The start of a git index. Paths follow somewhere after it.
private func gitIndex(version: UInt8, _ paths: String...) -> String {
  "DIRC\0\0\0\(Character(UnicodeScalar(version)))" + paths.joined(separator: "\0")
}

@Suite struct ProjectTests {
  private func kinds(_ test: TestHome) -> [String: [String]] {
    let projects = ProjectScanner(home: test.home, usage: .idle).projects()
    return Dictionary(
      uniqueKeysWithValues: projects.map {
        ($0.url.lastPathComponent, $0.artifacts.map(\.kind).sorted())
      })
  }

  @Test func offersOnlyFoldersThatAToolCanBuildAgain() throws {
    let test = try TestHome()
    for file in [
      "work/shop/.git/HEAD", "work/shop/pnpm-lock.yaml", "work/shop/node_modules/a/index.js",
      "work/shop/apps/web/package.json", "work/shop/apps/web/node_modules/b/index.js",
      "work/shop/apps/web/.next/page", "work/shop/build/my-own-file",
      "work/shop/vendor/lib/.git/HEAD", "work/shop/vendor/lib/node_modules/c/index.js",
      "work/loose/node_modules/d/index.js", "work/loose/notes",
      "work/snake/requirements.txt", "work/snake/venv/my-own-file",
      "work/snake/.venv/pyvenv.cfg",
      "Documents/hidden/Package.swift", "Documents/hidden/.build/x",
    ] {
      try test.write(file)
    }
    #expect(
      kinds(test) == [
        "shop": ["Next.js build", "npm packages", "npm packages"],
        "snake": ["Python packages"],
      ])
  }

  @Test(arguments: [
    (gitIndex(version: 2, "app/target-notes/x"), true),
    (gitIndex(version: 2, "app/target/keep"), false),
    (gitIndex(version: 4, "app/other"), false),
  ])
  func leavesFoldersAloneThatGitTracks(index: String, isOffered: Bool) throws {
    let test = try TestHome()
    try test.write("work/.git/index", index)
    try test.write("work/app/Cargo.toml")
    try test.write("work/app/target/keep")
    #expect(kinds(test) == (isOffered ? ["work": ["Rust build"]] : [:]))
  }

  @Test(arguments: ["src/main.rs", "target", ".git/logs/HEAD"])
  func anyRecentChangeMakesAProjectUsed(recent: String) throws {
    let test = try TestHome()
    for file in ["Cargo.toml", "src/main.rs", "target/bin", ".git/logs/HEAD"] {
      try test.write("app/\(file)")
    }
    let now = Date()
    let day: TimeInterval = 86_400
    func touch(_ path: String, daysAgo: Double) throws {
      try FileManager.default.setAttributes(
        [.modificationDate: now.addingTimeInterval(-daysAgo * day)],
        ofItemAtPath: test.home.appendingPathComponent("app/\(path)").path)
    }
    for path in ["Cargo.toml", "src/main.rs", "target/bin", ".git/logs/HEAD", "target"] {
      try touch(path, daysAgo: 40)
    }
    let scanner = ProjectScanner(home: test.home, usage: .idle)
    #expect(try #require(scanner.projects().first).isUnused(forDays: 30, now: now))
    try touch(recent, daysAgo: 2)
    let project = try #require(scanner.projects().first)
    #expect(!project.isUnused(forDays: 30, now: now))
    #expect(project.isUnused(forDays: 1, now: now))
  }

  @Test func cleansABuildFolderAndPutsItBack() throws {
    let test = try TestHome()
    try test.write("app/Cargo.toml")
    try test.write("app/target/bin")
    let projects = ProjectScanner(home: test.home, usage: .idle).projects()

    let source = PathGuard.realPath(test.home).appendingPathComponent("app/Cargo.toml").path
    let editor = UsageProbe(
      runningApp: { _ in nil }, openFiles: { [OpenFile(path: source, process: "editor")] })
    #expect(try test.cleaner(usage: editor).clean(projects).moved.isEmpty)
    #expect(test.exists("app/target/bin"))

    let cleaner = test.cleaner()
    #expect(try cleaner.clean(projects).moved.count == 1)
    #expect(!test.exists("app/target"))
    #expect(test.exists("app/Cargo.toml"))
    #expect(try cleaner.undo().moved.count == 1)
    #expect(test.exists("app/target/bin"))
  }
}

@Suite struct KeepListTests {
  @Test func aKeptFolderCoversItsContentAndNothingElse() throws {
    let test = try TestHome()
    for app in ["work/app", "work/app-two"] {
      try test.write("\(app)/Cargo.toml")
      try test.write("\(app)/target/bin")
    }
    try test.write(".npm/_cacache/index")
    let home = PathGuard.realPath(test.home)
    let list = KeepList(home: test.home)
    let before = ProjectScanner(home: test.home, usage: .idle).projects()
    try list.set(home.appendingPathComponent("work/app"), kept: true, for: .cleanup)
    try list.set(home.appendingPathComponent(".npm"), kept: true, for: .cleanup)

    let result = try test.cleaner().clean(before)
    #expect(result.moved.map(\.item) == ["app-two"])
    #expect(try test.cleaner().clean([item("npm")]).skipped.first?.reason == Refusal.kept.text)
    #expect(test.exists("work/app/target/bin"))

    try list.set(home.appendingPathComponent("work/app"), kept: false, for: .cleanup)
    #expect(try test.cleaner().clean(before).moved.map(\.item) == ["app"])
  }

  @Test func aDamagedListStopsEveryCleanup() throws {
    let test = try TestHome()
    try test.write(".npm/_cacache/index")
    try test.write("Library/Application Support/Zeroframe/keep-list.json", "{ broken")
    #expect(try test.cleaner().clean([item("npm")]).moved.isEmpty)
    #expect(test.exists(".npm/_cacache/index"))
  }
}
