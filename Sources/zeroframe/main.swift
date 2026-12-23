import Darwin
import Foundation
import ZeroframeKit

let version = "0.6.0"
let help = """
  zeroframe \(version): careful cleanup for macOS

    zeroframe scan                    Show what can go, its size, and what comes back
    zeroframe clean [name ...]        Move caches to the Trash after you confirm
        --dry-run                     Show the plan and stop
        --yes                         Do not ask
    zeroframe undo                    Put the last cleanup back from the Trash
    zeroframe projects                Show build folders of your projects and their last use
        --unused <days>               Only projects without a change for this long
        --clean                       Move their build folders to the Trash after you confirm
        --personal                    Also check Documents and Desktop; macOS asks first
        --yes                         Do not ask
    zeroframe keep [folder ...]       Never clean these folders; without a name, show the list
    zeroframe unkeep <folder ...>     Remove folders from the keep list
    zeroframe spotlight               Show which folders fill the Spotlight index
        --personal                    Also check Documents and Desktop; macOS asks first
    zeroframe exclude [folder ...]    Exclude folders from Spotlight after you confirm
        --yes                         Do not ask
    zeroframe include <folder ...>    Let Spotlight search the folders again
    zeroframe startup                 Show what starts by itself and who made it
    zeroframe system                  Show macOS settings and what its services cost
    zeroframe system <name> on|off    Change a setting; off brings your former value back
    zeroframe display                 Show the displays
    zeroframe display on              Turn the built-in display on, and keep it on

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
    print("\nZeroframe does not remove these; the way to do it yourself is below each name\n")
    for (command, bytes) in commands {
      let way =
        switch command.way {
        case .command(let text), .advice(let text): text
        }
      print(rightColumn(bytes.map(size) ?? "", sizeWidth), command.name)
      print(String(repeating: " ", count: sizeWidth), "  " + way)
    }
  }
  let total = safe.filter { $0.refusal == nil }.reduce(0) { $0 + $1.bytes }
  print("\n`zeroframe clean` can move up to \(size(total)) to the Trash. Nothing changed yet.")
}

func confirm(_ question: String) -> Bool {
  guard isatty(STDIN_FILENO) == 1 else {
    fail("Confirm in a terminal, or add --yes.", code: EX_USAGE)
  }
  print("\n\(question) Type yes to continue: ", terminator: "")
  if readLine() == "yes" { return true }
  print("Nothing changed.")
  return false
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
  guard yes || confirm("Move up to \(total) to the Trash?") else { return }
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

func projects(unusedDays: Int, personal: Bool, clean: Bool, yes: Bool) throws {
  let projects = ProjectScanner(home: home).projects(includingPersonal: personal)
    .filter { $0.isUnused(forDays: unusedDays) }
  for project in projects {
    let kinds = Set(project.artifacts.map(\.kind)).sorted().joined(separator: ", ")
    print(
      rightColumn(size(project.bytes), sizeWidth),
      column(project.lastUsed.formatted(date: .numeric, time: .omitted), sizeWidth + 2),
      printable(project.url.path))
    print(
      column("", sizeWidth), column("", sizeWidth + 2),
      project.refusal.map { "SKIPPED: \($0.text)" } ?? kinds)
  }
  let ready = projects.filter { $0.refusal == nil }
  let total = size(ready.reduce(0) { $0 + $1.bytes })
  print("\n\(ready.count) projects, \(total). The tools build these folders again.")
  guard clean, !ready.isEmpty, yes || confirm("Move them to the Trash?") else { return }
  report(try Cleaner(home: home).clean(ready), verb: "Moved to the Trash")
}

func keep(_ names: [String]) throws {
  let list = KeepList(home: home)
  for name in names { try list.set(folder(name), kept: true, for: .cleanup) }
  for path in list.folders(for: .cleanup).paths.sorted() { print(printable(path)) }
}

@discardableResult
func spotlight(personal: Bool = false) -> [IndexedFolder] {
  print("Counting. The first count can take 20 seconds.\n")
  let excluded = SpotlightExclusions.system?.folders() ?? []
  let folders = SpotlightReport(home: home).folders(includingPersonal: personal)
    .filter { folder in !excluded.contains { $0.path == folder.url.path } }
  for folder in folders {
    let mark = folder.suggested ? "exclude" : ""
    print(
      rightColumn(String(folder.items), sizeWidth), column(mark, sizeWidth),
      printable(folder.url.path))
  }
  for folder in excluded {
    print(rightColumn("excluded", sizeWidth), column("", sizeWidth), printable(folder.path))
  }
  print(
    folders.contains(where: \.suggested)
      ? "\nFolders marked \"exclude\" hold files for developer tools. `zeroframe exclude` excludes them."
      : "\nNo developer folder fills the index.")
  return folders
}

func exclude(_ names: [String], yes: Bool) {
  let folders = names.isEmpty ? spotlight().filter(\.suggested).map(\.url) : names.map(folder)
  guard !folders.isEmpty else { return }
  print("\nSearch for apps and documents keeps working. Files in excluded folders do not appear.")
  guard yes || confirm("Exclude \(folders.count) folders from Spotlight?") else { return }
  setExclusion(of: folders, excluded: true)
}

func folder(_ path: String) -> URL {
  URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
}

func setExclusion(of folders: [URL], excluded: Bool) {
  guard let exclusions = SpotlightExclusions.system else {
    _ = SpotlightReport.openSettings()
    fail(
      "This macOS version does not let zeroframe change the list. Use System Settings > Spotlight > Search Privacy.",
      code: EX_UNAVAILABLE)
  }
  var failed = false
  for folder in folders {
    do throws(SpotlightExclusions.Failure) {
      try exclusions.set(folder, excluded: excluded)
      print(excluded ? "Excluded:" : "Included:", printable(folder.path))
    } catch {
      failed = true
      print("Skipped: \(printable(folder.path)): \(error.text)")
    }
  }
  if failed { exit(EXIT_FAILURE) }
}

func startup() {
  for item in StartupReport(home: home).items() {
    let mark = item.needsReview ? "CHECK" : item.isKnown ? "known" : "ok   "
    print(mark, printable(item.file.path))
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

func showSystem() {
  let settings = SystemSettings(home: home)
  for group in SystemSetting.Group.allCases {
    print("\(group.rawValue)\n")
    for setting in SystemSettings.all where setting.group == group {
      print(
        column(settings.isOn(setting) ? "on" : "off", sizeWidth), column(setting.id, nameWidth),
        setting.name)
    }
    print("")
  }
  print("Services of macOS since the last start: processor time, memory\n")
  for cost in BackgroundReport().costs() {
    let time = Duration.seconds(cost.processorTime)
      .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow))
    print(
      rightColumn(time, sizeWidth), rightColumn(size(cost.memory), sizeWidth), " ",
      cost.topic.name)
  }
}

func changeSystem(id: String, isOn: Bool) throws {
  guard let setting = SystemSettings.all.first(where: { $0.id == id }) else { return }
  try SystemSettings(home: home).set(setting, on: isOn)
  print("\(isOn ? "On" : "Off"): \(setting.name)")
  if let note = setting.start.note { print(note) }
}

@MainActor
func display(rescue: Bool) {
  let controller = DisplayController(home: home)
  if rescue { controller.rescue() } else { controller.refresh() }
  for display in controller.displays {
    let mode = display.mode.map {
      "\($0.pixelWidth) x \($0.pixelHeight), \($0.refreshRate.formatted()) Hz"
    }
    print(
      column(display.isOn ? "on" : "off", sizeWidth), column(printable(display.name), nameWidth),
      display.isOn ? mode ?? "" : "", display.isBuiltIn || display.hasCable ? "" : "(no cable)")
  }
  if let problem = controller.problem { fail(problem, code: EXIT_FAILURE) }
}

guard geteuid() != 0 else {
  fail("Run zeroframe without sudo. It needs no administrator rights.", code: EX_USAGE)
}
do {
  switch try Command(Array(CommandLine.arguments.dropFirst())) {
  case .scan: scan()
  case .clean(let ids, let dryRun, let yes): try clean(ids: ids, dryRun: dryRun, yes: yes)
  case .undo: try undo()
  case .projects(let days, let personal, let clean, let yes):
    try projects(unusedDays: days, personal: personal, clean: clean, yes: yes)
  case .keep(let folders): try keep(folders)
  case .unkeep(let folders):
    for name in folders { try KeepList(home: home).set(folder(name), kept: false, for: .cleanup) }
  case .spotlight(let personal): spotlight(personal: personal)
  case .exclude(let folders, let yes): exclude(folders, yes: yes)
  case .include(let folders): setExclusion(of: folders.map(folder), excluded: false)
  case .startup: startup()
  case .display(let rescue): display(rescue: rescue)
  case .system: showSystem()
  case .changeSystem(let id, let isOn): try changeSystem(id: id, isOn: isOn)
  case .help: print(help)
  case .version: print(version)
  }
} catch let error as UsageError {
  fail(error.text, code: EX_USAGE)
} catch {
  fail("Stopped: \(printable(error.localizedDescription))", code: EX_SOFTWARE)
}
