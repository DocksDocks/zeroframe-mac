import AppKit
import CoreServices

public struct IndexedFolder: Equatable, Sendable {
  public enum Content: Equatable, Sendable {
    case packageStore
    case repositories(Int)
    case other
  }

  public let url: URL
  public let items: Int
  public let content: Content
  /// True when the user wants to find files here.
  public let isKept: Bool

  /// Developer tools fill these folders, and Spotlight rarely helps there.
  public var suggested: Bool { content != .other && !isKept }
}

/// Finds the folders that fill the Spotlight index. It reads only.
public struct SpotlightReport: Sendable {
  public typealias Count = @Sendable (URL) -> Int?

  /// Package stores that hold files for tools only, relative to the home folder.
  static let toolStores = ["Library/pnpm", "Library/Android", "go"]
  public static let smallestItems = 1000

  let home: URL
  let count: Count

  public init(home: URL, count: @escaping Count = SpotlightReport.indexedItems) {
    self.home = home
    self.count = count
  }

  /// Folders with many indexed files, largest first. macOS asks the user for
  /// permission only when `includingPersonal` is true.
  public func folders(includingPersonal: Bool = false) -> [IndexedFolder] {
    let stores = Self.toolStores.map { home.appendingPathComponent($0) }
      .filter { FileManager.default.fileExists(atPath: $0.path) }
    let others = HomeFolders(home: home).list(includingPersonal: includingPersonal)
      .filter { !stores.contains($0) }
    let kept = KeepList(home: home).folders(for: .spotlight)
    return (stores + others)
      .concurrentMap { url -> IndexedFolder? in
        guard let items = count(url), items >= Self.smallestItems else { return nil }
        return IndexedFolder(
          url: url, items: items, content: content(of: url), isKept: kept.contains(url))
      }
      .compactMap(\.self)
      .sorted { $0.items > $1.items }
  }

  private func content(of url: URL) -> IndexedFolder.Content {
    let relative = String(url.path.dropFirst(home.path.count + 1))
    if Self.toolStores.contains(relative) { return .packageStore }
    let repositories = repositories(in: url, depth: 2)
    return repositories > 0 ? .repositories(repositories) : .other
  }

  private func repositories(in url: URL, depth: Int) -> Int {
    if FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path) {
      return 1
    }
    guard depth > 0 else { return 0 }
    return HomeFolders.visibleFolders(in: url).reduce(0) {
      $0 + repositories(in: $1, depth: depth - 1)
    }
  }

  /// Asks the Spotlight index how many files it holds below a folder.
  public static let indexedItems: Count = { folder in
    let everything = "kMDItemContentTypeTree == \"public.item\"" as CFString
    guard let query = MDQueryCreate(nil, everything, nil, nil) else { return nil }
    MDQuerySetSearchScope(query, [folder.path] as CFArray, 0)
    guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return nil }
    return MDQueryGetResultCount(query)
  }

  public static func openSettings() -> Bool {
    guard let url = URL(string: "x-apple.systempreferences:com.apple.Spotlight-Settings.extension")
    else { return false }
    return NSWorkspace.shared.open(url)
  }
}
