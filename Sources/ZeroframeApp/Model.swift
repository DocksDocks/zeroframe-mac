import Foundation
import Observation
import ZeroframeKit

/// The parts of the Mac that the window reads and changes.
struct Engine: Sendable {
  var home = FileManager.default.homeDirectoryForCurrentUser
  var usage = UsageProbe.system
  var trash = Cleaner.systemTrash
  var count = SpotlightReport.indexedItems
  var exclusions = SpotlightExclusions.system
}

struct Notice: Equatable {
  let text: String
  let isProblem: Bool
}

@MainActor @Observable
final class Model {
  let engine: Engine

  /// Nil while the first check runs.
  private(set) var findings: [Finding]?
  private(set) var indexed: [IndexedFolder]?
  private(set) var startup: [StartupItem]?
  private(set) var projects: [Project]?
  private(set) var kept = KeptFolders()
  private(set) var keptInSpotlight = KeptFolders()
  private(set) var ownerCommands: [(command: OwnerCommand, bytes: Int64?)] = []
  private(set) var excluded: [URL] = []
  private(set) var undoable: [Move] = []
  private(set) var disk: DiskSpace?
  private(set) var isWorking = false
  var notice: Notice?

  var selectedItems: Set<String> = []
  var selectedFolders: Set<String> = []
  var selectedProjects: Set<URL> = []
  private(set) var checksPersonalFolders = false

  init(engine: Engine = Engine()) {
    self.engine = engine
  }

  // MARK: What the window shows

  var ready: [Finding] { (findings ?? []).filter { $0.refusal == nil } }
  var safe: [Finding] { ready.filter { $0.item.tier == .safe } }
  /// A smaller cleanup is not worth the time that the caches need to come back.
  static let smallestCleanup: Int64 = 10_000_000
  var recommended: [Finding] {
    safe.reduce(0) { $0 + $1.bytes } >= Self.smallestCleanup ? safe : []
  }
  var selected: [Finding] { ready.filter { selectedItems.contains($0.item.id) } }

  var readyProjects: [Project] { (projects ?? []).filter { $0.refusal == nil } }
  func projects(unusedForDays days: Int) -> [Project] {
    readyProjects.filter { $0.isUnused(forDays: days) }
  }

  /// macOS needs some time to remove excluded files from its index, so their
  /// folders leave the list at once.
  var searchable: [IndexedFolder] {
    let hidden = Set(excluded.map(\.path))
    return (indexed ?? []).filter { !hidden.contains($0.url.path) }
  }

  var suggested: [IndexedFolder] { searchable.filter(\.suggested) }
  var startupToReview: [StartupItem] { (startup ?? []).filter(\.needsReview) }
  var isScanning: Bool {
    findings == nil || indexed == nil || startup == nil || projects == nil
  }

  // MARK: Checks

  func scan() async {
    findings = nil
    indexed = nil
    startup = nil
    projects = nil
    async let cleanup: Void = scanCleanup()
    async let spotlight: Void = scanSpotlight()
    async let items: Void = scanStartup()
    async let folders: Void = scanLargeFolders()
    _ = await (cleanup, spotlight, items, folders)
  }

  /// Each measurement already uses most processor cores. Two at the same time
  /// wait for each other inside macOS and need twice the processor time.
  private func scanLargeFolders() async {
    await scanProjects()
    await scanOwnerCommands()
  }

  private func scanCleanup() async {
    let engine = engine
    findings = await Task.detached {
      Scanner(home: engine.home, usage: engine.usage).scan().filter { $0.refusal != .kept }
    }.value
    kept = KeepList(home: engine.home).folders(for: .cleanup)
    selectedItems = Set(safe.map(\.item.id))
    undoable = (try? History(home: engine.home).batches().last?.moves) ?? []
    disk = DiskSpace(of: engine.home)
  }

  /// These folders can be very large, so the other results do not wait for them.
  private func scanOwnerCommands() async {
    let engine = engine
    ownerCommands = await Task.detached {
      Scanner(home: engine.home, usage: engine.usage).ownerCommands()
    }.value
  }

  private func scanProjects() async {
    let engine = engine
    let includingPersonal = checksPersonalFolders
    let found = await Task.detached {
      ProjectScanner(home: engine.home, usage: engine.usage)
        .projects(includingPersonal: includingPersonal)
    }.value
    projects = found
    selectedProjects.formIntersection(readyProjects.map(\.url))
  }

  /// macOS asks for permission here, so it runs only when the user wants it.
  func checkPersonalFolders() async {
    checksPersonalFolders = true
    indexed = nil
    projects = nil
    async let spotlight: Void = scanSpotlight()
    async let builds: Void = scanProjects()
    _ = await (spotlight, builds)
  }

  private func scanSpotlight() async {
    let engine = engine
    let includingPersonal = checksPersonalFolders
    let result = await Task.detached {
      let report = SpotlightReport(home: engine.home, count: engine.count)
      return (
        report.folders(includingPersonal: includingPersonal),
        engine.exclusions?.folders() ?? []
      )
    }.value
    indexed = result.0
    excluded = result.1
    keptInSpotlight = KeepList(home: engine.home).folders(for: .spotlight)
    selectedFolders = Set(suggested.map(\.url.path))
  }

  private func scanStartup() async {
    let home = engine.home
    startup = await Task.detached { StartupReport(home: home).items() }.value
  }

  // MARK: Changes

  func mark(_ item: StartupItem, known: Bool) async {
    do {
      try KnownStartup(home: engine.home).set(item, known: known)
    } catch {
      notice = Notice(
        text: "The mark was not saved: \(printable(error.localizedDescription))", isProblem: true)
    }
    await scanStartup()
  }

  /// Leaves a folder alone from now on, or offers it again.
  func keep(_ folder: URL, _ isKept: Bool, for purpose: KeepList.Purpose) async {
    do {
      try KeepList(home: engine.home).set(folder, kept: isKept, for: purpose)
    } catch {
      notice = Notice(
        text: "The list was not saved: \(printable(error.localizedDescription))", isProblem: true)
    }
    switch purpose {
    case .spotlight: await scanSpotlight()
    case .cleanup:
      async let cleanup: Void = scanCleanup()
      async let builds: Void = scanProjects()
      _ = await (cleanup, builds)
    }
  }

  func applyRecommendations() async {
    notice = nil
    let folders = suggested.map(\.url)
    let items = recommended.map(\.item)
    await exclude(folders)
    let first = notice
    await clean(items)
    if let first, let second = notice {
      notice = Notice(
        text: "\(first.text) \(second.text)", isProblem: first.isProblem || second.isProblem)
    }
  }

  func clean(_ items: [CatalogItem]) async {
    guard !items.isEmpty else { return }
    let sizes = ready.flatMap(\.folders).map { ($0.url, $0.bytes) }
    await change {
      try $0.clean(items)
    } summary: {
      Self.summary(of: $0, sizes: sizes)
    }
  }

  func clean(_ projects: [Project]) async {
    guard !projects.isEmpty else { return }
    let sizes = projects.flatMap(\.artifacts).map { ($0.url, $0.bytes) }
    await change {
      try $0.clean(projects)
    } summary: {
      Self.summary(of: $0, sizes: sizes)
    }
  }

  private static func summary(of result: CleanResult, sizes: [(URL, Int64)]) -> String {
    let moved = Set(result.moved.map(\.from))
    let bytes = sizes.filter { moved.contains($0.0) }.reduce(0) { $0 + $1.1 }
    return "Moved \(bytes.bytes) to the Trash. Empty the Trash to free the space."
  }

  func undo() async {
    await change {
      try $0.undo()
    } summary: { result in
      "Put \(result.moved.count) folders back."
    }
  }

  func exclude(_ folders: [URL]) async {
    await setExclusion(of: folders, excluded: true)
  }

  func include(_ folder: URL) async {
    await setExclusion(of: [folder], excluded: false)
  }

  private func change(
    _ work: @escaping @Sendable (Cleaner) throws -> CleanResult,
    summary: (CleanResult) -> String
  ) async {
    isWorking = true
    defer { isWorking = false }
    let engine = engine
    let result = await Task.detached {
      Result { try work(Cleaner(home: engine.home, usage: engine.usage, trash: engine.trash)) }
    }.value
    switch result {
    case .success(let result):
      let skipped = result.skipped.map { "\($0.item) \($0.reason)" }
      let done = result.moved.isEmpty ? [] : [summary(result)]
      let problems = skipped.isEmpty ? [] : ["Skipped: \(skipped.joined(separator: "; "))."]
      notice = Notice(
        text: (done + problems).joined(separator: " "), isProblem: !skipped.isEmpty)
    case .failure(let error):
      notice = Notice(text: printable(error.localizedDescription), isProblem: true)
    }
    async let cleanup: Void = scanCleanup()
    async let builds: Void = scanProjects()
    _ = await (cleanup, builds)
  }

  private func setExclusion(of folders: [URL], excluded: Bool) async {
    guard let exclusions = engine.exclusions, !folders.isEmpty else { return }
    isWorking = true
    defer { isWorking = false }
    let failures = await Task.detached {
      folders.compactMap { folder -> String? in
        do throws(SpotlightExclusions.Failure) {
          try exclusions.set(folder, excluded: excluded)
          return nil
        } catch {
          return "\(printable(folder.lastPathComponent)): \(error.text)."
        }
      }
    }.value
    self.excluded = exclusions.folders()
    selectedFolders = Set(suggested.map(\.url.path))
    let done = folders.count - failures.count
    let folderCount = done == 1 ? "1 folder" : "\(done) folders"
    let success =
      excluded
      ? "Spotlight no longer searches \(folderCount)."
      : "Spotlight searches \(folderCount) again. It needs some time to index the files."
    notice = Notice(
      text: ((done > 0 ? [success] : []) + failures).joined(separator: " "),
      isProblem: !failures.isEmpty)
  }
}

struct DiskSpace: Equatable {
  let free: Int64
  let total: Int64

  init?(of folder: URL) {
    let keys: Set<URLResourceKey> = [
      .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
    ]
    guard let values = try? folder.resourceValues(forKeys: keys),
      let free = values.volumeAvailableCapacityForImportantUsage,
      let total = values.volumeTotalCapacity
    else { return nil }
    self.free = free
    self.total = Int64(total)
  }
}
