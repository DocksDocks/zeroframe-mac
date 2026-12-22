import Foundation
import Testing

@testable import ZeroframeKit

@Suite struct SpotlightTests {
  @Test func suggestsToolFoldersAlsoInsideTheHiddenLibrary() throws {
    let test = try TestHome()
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

    let counts = [
      "Library": 17000, "Documents": 6000,
      "pnpm": 9000, "Application Support": 8000, "work": 7000, "GitHub": 6000, "Pictures": 5000,
      "small": SpotlightReport.smallestItems - 1,
    ]
    let folders = SpotlightReport(home: test.home, count: { counts[$0.lastPathComponent] })
      .folders()
    #expect(
      folders.map(\.url.lastPathComponent) == [
        "pnpm", "Application Support", "work", "GitHub", "Pictures",
      ])
    #expect(
      folders.map(\.content) == [
        .packageStore, .other, .repositories(1), .repositories(1), .other,
      ])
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
    #expect(StartupReport.program(in: file) == program)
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
