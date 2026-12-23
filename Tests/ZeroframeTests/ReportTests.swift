import Foundation
import Testing
import os

@testable import ZeroframeKit

@Suite struct SpotlightTests {
  @Test func findsDeveloperFoldersAndAsksForPersonalOnesOnlyOnRequest() throws {
    let test = try TestHome()
    try test.write("Library/Mobile Documents/note")
    try test.write("Library/pnpm/store/file")
    try test.write("Library/Application Support/app/file")
    try test.write("work/client/app/.git/HEAD")
    try test.write("Documents/GitHub/site/.git/HEAD")
    try test.write("Pictures/photo")
    try test.write("small/.git/HEAD")
    var library = test.home.appendingPathComponent("Library")
    var hidden = URLResourceValues()
    hidden.isHidden = true
    try library.setResourceValues(hidden)

    try test.write("models/large")
    let counts = [
      "pnpm": 9000, "work": 7000, "GitHub": 6000, "models": 5000,
      "small": SpotlightReport.smallestItems - 1,
    ]
    let touched = OSAllocatedUnfairLock(initialState: Set<String>())
    let report = SpotlightReport(home: test.home) { folder in
      touched.withLock { _ = $0.insert(folder.lastPathComponent) }
      return counts[folder.lastPathComponent]
    }

    let folders = report.folders()
    #expect(folders.map(\.url.lastPathComponent) == ["pnpm", "work", "models"])
    #expect(folders.map(\.content) == [.packageStore, .repositories(1), .other])
    #expect(touched.withLock { $0 } == ["pnpm", "work", "models", "small"])

    #expect(
      report.folders(includingPersonal: true).map(\.url.lastPathComponent)
        == ["pnpm", "work", "GitHub", "models"])
  }
}

@Suite struct StartupTests {
  @Test(
    arguments: [
      (["ProgramArguments": ["/bin/sh", "-c", "x"]], "/bin/sh"),
      (["Program": "/real", "ProgramArguments": ["shown", "x"]], "/real"),
      ([:], nil),
    ] as [([String: any Sendable], String?)])
  func readsTheProgramThatLaunchdStarts(job: [String: any Sendable], program: String?) throws {
    let test = try TestHome()
    let file = try test.write("Library/LaunchAgents/job.plist")
    try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
      .write(to: file)
    #expect(StartupReport.command(in: file).first == program)
  }

  @Test(arguments: ["job.plist", "tool", "script"])
  func aKnownItemNeedsALookAgainWhenAPartOfItChanges(part: String) throws {
    let test = try TestHome()
    let folder = "Library/LaunchAgents"
    let tool = try test.write("\(folder)/tool", "#!/bin/sh\n")
    let script = try test.write("\(folder)/script", "echo safe")
    let command = ["ProgramArguments": [tool.path, script.path]]
    let job = try PropertyListSerialization.data(
      fromPropertyList: command, format: .xml, options: 0)
    for name in ["job.plist", "other.plist"] {
      try job.write(to: test.write("\(folder)/\(name)"))
    }
    let review = {
      StartupReport(home: test.home).items()
        .filter { $0.file.path.contains(test.root.lastPathComponent) && $0.needsReview }
        .map(\.file.lastPathComponent)
    }
    let item = try #require(
      StartupReport(home: test.home).items().first { $0.file.lastPathComponent == "job.plist" })
    #expect(review() == ["job.plist", "other.plist"])

    try KnownStartup(home: test.home).set(item, known: true)
    #expect(review() == ["other.plist"])

    let path = "\(folder)/\(part)"
    try test.write(path, try #require(test.text(path)) + "\n")
    #expect(review() == ["job.plist", "other.plist"])
  }

  @Test func asksForAReviewOfScriptsAndUnknownPrograms() throws {
    let test = try TestHome()
    let unsigned = try test.write("tool", "#!/bin/sh\n")
    #expect(StartupReport.signer(URL(fileURLWithPath: "/bin/ls")) == .apple)
    #expect(StartupReport.signer(unsigned) == .unknown)
    #expect(StartupReport.signer(test.home.appendingPathComponent("gone")) == .missing)

    for (program, review) in [("/bin/sh", true), ("/bin/ls", false), (unsigned.path, true)] {
      let file = try test.write("Library/LaunchAgents/job.plist")
      try PropertyListSerialization.data(
        fromPropertyList: ["Program": program], format: .xml, options: 0
      ).write(to: file)
      #expect(StartupReport(home: test.home).item(file).needsReview == review, "\(program)")
    }
  }
}

@Suite struct CommandTests {
  @Test func readsCommands() throws {
    #expect(try Command([]) == .scan)
    #expect(
      try Command(["clean", "npm", "--dry-run", "bun"])
        == .clean(ids: ["npm", "bun"], dryRun: true, yes: false))
    #expect(try Command(["clean", "--yes"]) == .clean(ids: [], dryRun: false, yes: true))
    #expect(
      try Command(["exclude", "work", "--yes"]) == .exclude(folders: ["work"], yes: true))
  }

  @Test(arguments: [
    ["clean", "everything"], ["clean", "--dryrun"], ["scan", "--yes"], ["undo", "npm"], ["delete"],
    ["include"],
  ])
  func refusesWhatItDoesNotKnow(arguments: [String]) {
    #expect(throws: UsageError.self) { try Command(arguments) }
  }
}
