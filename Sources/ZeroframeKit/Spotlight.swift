import AppKit
import CoreServices

public struct IndexedFolder: Equatable, Sendable {
  public let url: URL
  public let items: Int
  /// True for folders that developer tools fill, where Spotlight rarely helps.
  public let suggested: Bool
}

/// Finds the folders that fill the Spotlight index. It changes nothing:
/// macOS keeps the exclusion list behind the user's password.
public struct SpotlightReport: Sendable {
  public typealias Count = @Sendable (URL) -> Int?

  /// Folders that hold unrelated things, so their children are compared.
  /// macOS hides `Library`, so the visible folders alone would miss it.
  static let containers = ["Library", "Documents", "Desktop"]
  /// Package stores that hold files for tools only, relative to the home folder.
  static let toolStores: Set<String> = ["Library/pnpm", "Library/Android", "go"]
  public static let smallestItems = 1000

  let home: URL
  let count: Count

  public init(home: URL, count: @escaping Count = SpotlightReport.indexedItems) {
    self.home = home
    self.count = count
  }

  /// Folders with many indexed files, largest first.
  public func folders() -> [IndexedFolder] {
    let direct = visibleFolders(in: home)
      .filter { !Self.containers.contains($0.lastPathComponent) }
    let nested = Self.containers
      .flatMap { visibleFolders(in: home.appendingPathComponent($0)) }
    return (direct + nested)
      .compactMap { url in
        guard let items = count(url), items >= Self.smallestItems else { return nil }
        return IndexedFolder(url: url, items: items, suggested: isForTools(url))
      }
      .sorted { $0.items > $1.items }
  }

  public func total() -> Int? { count(home) }

  private func isForTools(_ url: URL) -> Bool {
    let relative = String(url.path.dropFirst(home.path.count + 1))
    return Self.toolStores.contains(relative) || holdsRepository(url, depth: 2)
  }

  private func holdsRepository(_ url: URL, depth: Int) -> Bool {
    if FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path) {
      return true
    }
    return depth > 0
      && visibleFolders(in: url).contains { holdsRepository($0, depth: depth - 1) }
  }

  private func visibleFolders(in url: URL) -> [URL] {
    let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey]
    let children = try? FileManager.default.contentsOfDirectory(
      at: url, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
    return (children ?? []).filter { child in
      let values = try? child.resourceValues(forKeys: keys)
      return values?.isDirectory == true && values?.isPackage != true
    }.map { url.appendingPathComponent($0.lastPathComponent) }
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
