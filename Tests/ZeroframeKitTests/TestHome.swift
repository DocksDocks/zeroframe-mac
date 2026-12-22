import Foundation

@testable import ZeroframeKit

/// A home folder and a Trash that exist only for one test.
final class TestHome: Sendable {
  let root: URL
  let home: URL
  let trashFolder: URL

  init() throws {
    let temporary = FileManager.default.temporaryDirectory
      .appendingPathComponent("zeroframe-\(UUID().uuidString)")
    root = temporary
    home = temporary.appendingPathComponent("home")
    trashFolder = temporary.appendingPathComponent("trash")
    for folder in [home, trashFolder] {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
  }

  deinit { try? FileManager.default.removeItem(at: root) }

  @discardableResult
  func write(_ path: String, _ text: String = "content") throws -> URL {
    let file = home.appendingPathComponent(path)
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
    return file
  }

  func text(_ path: String) -> String? {
    try? String(contentsOf: home.appendingPathComponent(path), encoding: .utf8)
  }

  func exists(_ path: String) -> Bool {
    FileManager.default.fileExists(atPath: home.appendingPathComponent(path).path)
  }

  var trash: Cleaner.Trash {
    let folder = trashFolder
    return { source in
      let target = folder.appendingPathComponent(UUID().uuidString)
      try FileManager.default.moveItem(at: source, to: target)
      return target
    }
  }

  func cleaner(usage: UsageProbe = .idle, trash: Cleaner.Trash? = nil) -> Cleaner {
    Cleaner(home: home, usage: usage, trash: trash ?? self.trash)
  }
}

extension UsageProbe {
  static let idle = UsageProbe(runningApp: { _ in nil }, openFiles: { [] })
}

func item(_ id: String) -> CatalogItem {
  Catalog.items.first { $0.id == id }!
}
