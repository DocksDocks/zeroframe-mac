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
  let history: History
  let trash: Trash

  public init(home: URL, usage: UsageProbe = .system, trash: @escaping Trash = Cleaner.systemTrash)
  {
    scanner = Scanner(home: home, usage: usage)
    history = History(home: home)
    self.trash = trash
  }

  public static let systemTrash: Trash = { folder in
    var result: NSURL?
    try FileManager.default.trashItem(at: folder, resultingItemURL: &result)
    guard let result else { throw CocoaError(.fileNoSuchFile) }
    return result as URL
  }

  /// Checks each item again, then moves it. The first history write comes
  /// before the first move, so a move without a record cannot start.
  public func clean(_ items: [CatalogItem], date: Date = Date()) throws -> CleanResult {
    var batches = try history.batches()
    batches.append(Batch(date: date, moves: []))
    try history.save(batches)
    var result = CleanResult()
    for item in items {
      guard let finding = scanner.scan([item]).first else {
        result.skipped.append((item.id, Refusal.missing.text))
        continue
      }
      if let refusal = finding.refusal {
        result.skipped.append((item.id, refusal.text))
        continue
      }
      for folder in finding.folders {
        do {
          let move = Move(item: item.id, from: folder.url, trashed: try trash(folder.url))
          result.moved.append(move)
          batches[batches.count - 1].moves.append(move)
        } catch {
          result.skipped.append((item.id, printable(error.localizedDescription)))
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
