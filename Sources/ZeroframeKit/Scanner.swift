import Foundation

/// One folder of a catalog item that exists on this Mac.
public struct FoundFolder: Sendable {
  public let url: URL
  public let bytes: Int64
}

public struct Finding: Sendable {
  public let item: CatalogItem
  public let folders: [FoundFolder]
  /// Set when the item must stay for now.
  public let refusal: Refusal?

  public var bytes: Int64 { folders.reduce(0) { $0 + $1.bytes } }
}

public struct Scanner: Sendable {
  let paths: PathGuard
  let usage: UsageProbe

  public init(home: URL, usage: UsageProbe = .system) {
    paths = PathGuard(home: home)
    self.usage = usage
  }

  /// Items that exist, largest first. Reads only.
  public func scan(_ items: [CatalogItem] = Catalog.items) -> [Finding] {
    let open = usage.openFiles()
    return items.compactMap { finding(for: $0, open: open) }
      .sorted { $0.bytes > $1.bytes }
  }

  public func ownerCommands() -> [(command: OwnerCommand, bytes: Int64)] {
    Catalog.ownerCommands.compactMap { command in
      guard let url = try? paths.folder(command.path) else { return nil }
      let bytes = Self.size(of: url)
      return bytes > 0 ? (command, bytes) : nil
    }
  }

  private func finding(for item: CatalogItem, open: [OpenFile]) -> Finding? {
    var folders: [FoundFolder] = []
    var refusal: Refusal?
    for path in item.paths {
      do {
        let url = try paths.folder(path)
        let bytes = Self.size(of: url)
        if bytes > 0 { folders.append(FoundFolder(url: url, bytes: bytes)) }
      } catch .missing {
        continue
      } catch {
        refusal = error
      }
    }
    guard !folders.isEmpty || refusal != nil else { return nil }
    return Finding(
      item: item, folders: folders, refusal: refusal ?? use(of: item, folders, open: open))
  }

  private func use(of item: CatalogItem, _ folders: [FoundFolder], open: [OpenFile]) -> Refusal? {
    if let app = item.bundleIDs.lazy.compactMap(usage.runningApp).first {
      return .appRunning(app)
    }
    let roots = folders.map { $0.url.path }
    return open.first { file in
      roots.contains { file.path == $0 || file.path.hasPrefix($0 + "/") }
    }.map { .inUse($0.process) }
  }

  /// Space on disk. Files that APFS shares with a copy count in full, so the
  /// real gain can be smaller.
  static func size(of folder: URL) -> Int64 {
    let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
    let files = FileManager.default.enumerator(
      at: folder, includingPropertiesForKeys: Array(keys), errorHandler: { _, _ in true })
    var total: Int64 = 0
    while let file = files?.nextObject() as? URL {
      total += Int64((try? file.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0)
    }
    return total
  }
}
