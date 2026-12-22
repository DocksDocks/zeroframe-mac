import Darwin
import Foundation
import ZeroframeKit

let version = "0.1.0"
let help = """
  zeroframe \(version): careful cleanup for macOS

    zeroframe scan                    Show what can go, its size, and what comes back
    zeroframe clean [name ...]        Move caches to the Trash after you confirm
        --dry-run                     Show the plan and stop
        --yes                         Do not ask
    zeroframe undo                    Put the last cleanup back from the Trash
    zeroframe spotlight [--open]      Show which folders fill the Spotlight index
    zeroframe startup                 Show what starts by itself and who made it

  It never deletes, never uses the network, and never needs a password.
  """

func fail(_ text: String, code: Int32) -> Never {
  FileHandle.standardError.write(Data((text + "\n").utf8))
  exit(code)
}

func size(_ bytes: Int64) -> String {
  ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

func column(_ text: String, _ width: Int) -> String {
  text + String(repeating: " ", count: max(1, width - text.count))
}

func rightColumn(_ text: String, _ width: Int) -> String {
  String(repeating: " ", count: max(0, width - text.count)) + text
}

let sizeWidth = 10
let nameWidth = 22
let home = FileManager.default.homeDirectoryForCurrentUser

func show(_ findings: [Finding]) {
  for finding in findings {
    let note = finding.refusal.map { "SKIPPED: \($0.text)" } ?? finding.item.comesBack
    print(
      rightColumn(size(finding.bytes), sizeWidth), column(finding.item.id, nameWidth),
      finding.item.name)
    print(String(repeating: " ", count: sizeWidth), column("", nameWidth), note)
  }
}

func scan() {
  let scanner = Scanner(home: home)
  let findings = scanner.scan()
  let safe = findings.filter { $0.item.tier == .safe }
  let review = findings.filter { $0.item.tier == .review }
  print("Caches that come back by themselves\n")
  show(safe)
  if !review.isEmpty {
    print("\nNeeds your decision (cleaned only when you name it)\n")
    show(review)
  }
  let commands = scanner.ownerCommands()
  if !commands.isEmpty {
    print("\nOnly the owner may clean these; run its command yourself\n")
    for (command, bytes) in commands {
      print(
        rightColumn(size(bytes), sizeWidth), column(command.command, nameWidth * 2), command.name)
    }
  }
  let total = safe.filter { $0.refusal == nil }.reduce(0) { $0 + $1.bytes }
  print("\n`zeroframe clean` can move up to \(size(total)) to the Trash. Nothing changed yet.")
}

func clean(ids: [String], dryRun: Bool, yes: Bool) throws {
  let findings = Scanner(home: home).scan(Command.selection(ids))
  show(findings)
  let ready = findings.filter { $0.refusal == nil }
  guard !ready.isEmpty else {
    print("Nothing to clean.")
    return
  }
  let total = size(ready.reduce(0) { $0 + $1.bytes })
  if dryRun {
    print("\nThis would move up to \(total) to the Trash. Nothing changed.")
    return
  }
  if !yes {
    guard isatty(STDIN_FILENO) == 1 else {
      fail("Confirm in a terminal, or add --yes.", code: EX_USAGE)
    }
    print("\nMove up to \(total) to the Trash? Type yes to continue: ", terminator: "")
    guard readLine() == "yes" else {
      print("Nothing changed.")
      return
    }
  }
  report(try Cleaner(home: home).clean(ready.map(\.item)), verb: "Moved to the Trash")
  print("The space is free after you empty the Trash. Until then, `zeroframe undo` puts it back.")
}

func report(_ result: CleanResult, verb: String) {
  for move in result.moved { print("\(verb): \(move.item) (\(printable(move.from.path)))") }
  for skip in result.skipped { print("Skipped: \(skip.item) \(skip.reason)") }
}

func undo() throws {
  let result = try Cleaner(home: home).undo()
  if result.moved.isEmpty && result.skipped.isEmpty { print("There is no cleanup to undo.") }
  report(result, verb: "Put back")
}

func spotlight(open: Bool) {
  print("Counting. A large index can take a minute.\n")
  let index = SpotlightReport(home: home)
  print("Files in the Spotlight index below your home folder: \(index.total() ?? 0)\n")
  let folders = index.folders()
  for folder in folders {
    let mark = folder.suggested ? "exclude" : ""
    print(
      rightColumn(String(folder.items), sizeWidth), column(mark, sizeWidth),
      printable(folder.url.path))
  }
  guard folders.contains(where: \.suggested) else {
    print("No developer folder fills the index.")
    return
  }
  print(
    """

    Folders marked "exclude" hold files for developer tools. To exclude them:
      1. Open System Settings > Spotlight > Search Privacy.
      2. Add the folders with the + button. macOS asks for your password once.
      3. Run `zeroframe spotlight` again. Their count must become 0.
    Search for apps and documents keeps working. Files in these folders no longer appear.
    """)
  if open, !SpotlightReport.openSettings() {
    fail("System Settings did not open. Open it yourself.", code: EX_UNAVAILABLE)
  }
}

func startup() {
  for item in StartupReport(home: home).items() {
    print(item.needsReview ? "CHECK" : "ok   ", printable(item.file.path))
    guard let program = item.program, let signer = item.signer else {
      print("      starts nothing")
      continue
    }
    let script = item.runsScript ? ", runs a script" : ""
    print("      \(printable(program))")
    print("      made by: \(signer.text)\(script)")
  }
  print("\nCHECK means that a person should look. It does not mean that the item is harmful.")
}

guard geteuid() != 0 else {
  fail("Run zeroframe without sudo. It needs no administrator rights.", code: EX_USAGE)
}
do {
  switch try Command(Array(CommandLine.arguments.dropFirst())) {
  case .scan: scan()
  case .clean(let ids, let dryRun, let yes): try clean(ids: ids, dryRun: dryRun, yes: yes)
  case .undo: try undo()
  case .spotlight(let open): spotlight(open: open)
  case .startup: startup()
  case .help: print(help)
  case .version: print(version)
  }
} catch let error as UsageError {
  fail(error.text, code: EX_USAGE)
} catch {
  fail("Stopped: \(printable(error.localizedDescription))", code: EX_SOFTWARE)
}
