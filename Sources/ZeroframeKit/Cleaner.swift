import Foundation

/// One folder that went to the Trash.
public struct Move: Codable, Equatable, Sendable {
  public let item: String
  public let from: URL
  public let trashed: URL
  /// APFS never gives this number to another folder. A name in the Trash can
  /// belong to another folder later. Nil in records of version 0.2.
  let fileNumber: UInt64?

  init(item: String, from: URL, trashed: URL) {
    self.item = item
    self.from = from
    self.trashed = trashed
    fileNumber = Self.fileNumber(of: trashed)
  }

  var isInTrash: Bool {
    guard let current = Self.fileNumber(of: trashed) else { return false }
    return fileNumber == nil || fileNumber == current
  }

  private static func fileNumber(of url: URL) -> UInt64? {
    var entry = stat()
    return lstat(url.path, &entry) == 0 ? entry.st_ino : nil
  }
}

public struct Batch: Codable, Sendable {
  public let date: Date
  public var moves: [Move]
}

/// The record that `undo` reads.
public struct History: Sendable {
  private let file: SavedFile<[Batch]>

  public init(home: URL) {
    file = SavedFile(home: home, name: "history.json")
  }

  /// Cleanups that can still go back, oldest first.
  public func batches() throws -> [Batch] {
    try (file.read() ?? []).compactMap { batch in
      let moves = batch.moves.filter(\.isInTrash)
      return moves.isEmpty ? nil : Batch(date: batch.date, moves: moves)
    }
  }

  func save(_ batches: [Batch]) throws {
    try file.write(batches)
  }
}

public struct CleanResult: Sendable {
  public var moved: [Move] = []
  public var skipped: [(item: String, reason: String)] = []
}

public struct Cleaner: Sendable {
  public typealias Trash = @Sendable (URL) throws -> URL

  let scanner: Scanner
  let projectScanner: ProjectScanner
  let history: History
  let trash: Trash

  public init(home: URL, usage: UsageProbe = .system, trash: @escaping Trash = Cleaner.systemTrash)
  {
    scanner = Scanner(home: home, usage: usage)
    projectScanner = ProjectScanner(home: home, usage: usage)
    history = History(home: home)
    self.trash = trash
  }

  public static let systemTrash: Trash = { folder in
    var result: NSURL?
    try FileManager.default.trashItem(at: folder, resultingItemURL: &result)
    guard let result else { throw CocoaError(.fileNoSuchFile) }
    return result as URL
  }

  public func clean(_ items: [CatalogItem]) throws -> CleanResult {
    try clean(
      items.map { item in
        Target(name: item.id) { () throws(Refusal) in
          guard let finding = scanner.scan([item]).first else { throw .missing }
          if let refusal = finding.refusal { throw refusal }
          return finding.folders.map(\.url)
        }
      })
  }

  /// Moves the build folders that the project had when the user chose it.
  public func clean(_ projects: [Project]) throws -> CleanResult {
    try clean(
      projects.map { project in
        Target(name: project.url.lastPathComponent) { () throws(Refusal) in
          guard let current = projectScanner.current(project) else { throw .missing }
          if let refusal = current.refusal { throw refusal }
          let chosen = Set(project.artifacts.map(\.url))
          return current.artifacts.map(\.url).filter(chosen.contains)
        }
      })
  }

  private struct Target {
    let name: String
    /// Checks the folders again, right before they move.
    let folders: () throws(Refusal) -> [URL]
  }

  /// The first history write comes before the first move, so a move without a
  /// record cannot start.
  private func clean(_ targets: [Target]) throws -> CleanResult {
    var batches = try history.batches()
    batches.append(Batch(date: Date(), moves: []))
    try history.save(batches)
    var result = CleanResult()
    for target in targets {
      let folders: [URL]
      do {
        folders = try target.folders()
      } catch {
        result.skipped.append((target.name, error.text))
        continue
      }
      for folder in folders {
        do {
          let move = Move(item: target.name, from: folder, trashed: try trash(folder))
          result.moved.append(move)
          batches[batches.count - 1].moves.append(move)
        } catch {
          result.skipped.append((target.name, printable(error.localizedDescription)))
          continue
        }
        try history.save(batches)
      }
    }
    if result.moved.isEmpty { try history.save(Array(batches.dropLast())) }
    return result
  }

  /// Puts the newest batch back. What cannot go back stays in the record.
  public func undo() throws -> CleanResult {
    var batches = try history.batches()
    guard let last = batches.popLast() else { return CleanResult() }
    var result = CleanResult()
    var kept: [Move] = []
    for move in last.moves {
      if FileManager.default.fileExists(atPath: move.from.path) {
        let path = printable(move.from.path)
        result.skipped.append(
          (move.item, "exists again at \(path); the old copy stays in the Trash"))
        kept.append(move)
        continue
      }
      do {
        try FileManager.default.moveItem(at: move.trashed, to: move.from)
        result.moved.append(move)
      } catch {
        result.skipped.append((move.item, printable(error.localizedDescription)))
        kept.append(move)
      }
    }
    if !kept.isEmpty { batches.append(Batch(date: last.date, moves: kept)) }
    try history.save(batches)
    return result
  }
}
