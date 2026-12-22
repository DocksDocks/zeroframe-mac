import Foundation

/// One folder that went to the Trash.
public struct Move: Codable, Equatable, Sendable {
  public let item: String
  public let from: URL
  public let trashed: URL
}

public struct Batch: Codable, Sendable {
  public let date: Date
  public var moves: [Move]
}

/// The record that `undo` reads.
public struct History: Sendable {
  let file: URL

  public init(home: URL) {
    file = home.appendingPathComponent("Library/Application Support/Zeroframe/history.json")
  }

  public func batches() throws -> [Batch] {
    guard FileManager.default.fileExists(atPath: file.path) else { return [] }
    return try JSONDecoder().decode([Batch].self, from: Data(contentsOf: file))
  }

  /// The newest cleanup that `undo` can still put back.
  public func undoable() throws -> [Move] {
    try batches().last?.moves.filter {
      FileManager.default.fileExists(atPath: $0.trashed.path)
    } ?? []
  }

  func save(_ batches: [Batch]) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(batches).write(to: file, options: .atomic)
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
      if let reason = blocked(move) {
        result.skipped.append((move.item, reason))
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
    if kept.contains(where: isInTrash) { batches.append(Batch(date: last.date, moves: kept)) }
    try history.save(batches)
    return result
  }

  private func isInTrash(_ move: Move) -> Bool {
    FileManager.default.fileExists(atPath: move.trashed.path)
  }

  private func blocked(_ move: Move) -> String? {
    if !isInTrash(move) { return "is no longer in the Trash" }
    if FileManager.default.fileExists(atPath: move.from.path) {
      return "exists again at \(printable(move.from.path)); the old copy stays in the Trash"
    }
    return nil
  }
}
