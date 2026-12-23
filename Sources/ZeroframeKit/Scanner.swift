import AppKit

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
  let kept: KeptFolders

  public init(home: URL, usage: UsageProbe = .system) {
    paths = PathGuard(home: home)
    self.usage = usage
    kept = KeepList(home: home).folders(for: .cleanup)
  }

  /// Items that exist, largest first. Reads only.
  public func scan(_ items: [CatalogItem] = Catalog.items) -> [Finding] {
    let open = usage.openFiles()
    return items.compactMap { finding(for: $0, open: open) }
      .sorted { $0.bytes > $1.bytes }
  }

  /// Commands whose tool has data on this Mac. The size is nil when it is unknown.
  public func ownerCommands() -> [(command: OwnerCommand, bytes: Int64?)] {
    Catalog.ownerCommands.compactMap { command in
      switch command.place {
      case .folder(let path):
        guard let url = try? paths.folder(path) else { return nil }
        let bytes = FolderSize.bytes(of: url)
        return bytes > 0 ? (command, bytes) : nil
      case .app(let bundleID):
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        return app == nil ? nil : (command, nil)
      case .system(let folder, let prefix):
        let bytes = Self.bytes(in: URL(fileURLWithPath: folder), prefix: prefix)
        return bytes >= Self.smallestSystemData ? (command, bytes) : nil
      }
    }
  }

  /// macOS keeps small leftovers of data that is gone.
  private static let smallestSystemData: Int64 = 50_000_000

  static func bytes(in folder: URL, prefix: String) -> Int64 {
    let entries = try? FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: nil)
    return (entries ?? []).filter { $0.lastPathComponent.hasPrefix(prefix) }
      .reduce(0) { $0 + FolderSize.bytes(of: $1) }
  }

  private func finding(for item: CatalogItem, open: [OpenFile]) -> Finding? {
    var folders: [FoundFolder] = []
    var refusal: Refusal?
    for path in item.paths {
      do {
        let url = try paths.folder(path)
        let bytes = FolderSize.bytes(of: url)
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
    if folders.contains(where: { kept.contains($0.url) }) { return .kept }
    if let app = item.bundleIDs.lazy.compactMap(usage.runningApp).first {
      return .appRunning(app)
    }
    return open.first { file in folders.contains { file.isInside($0.url) } }
      .map { .inUse($0.process) }
  }
}
