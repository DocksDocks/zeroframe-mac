import Foundation

/// Folders that the user wants to leave alone, with everything inside them.
public struct KeptFolders: Equatable, Sendable {
  public private(set) var paths: Set<String>

  public init(paths: Set<String> = []) { self.paths = paths }

  public func contains(_ folder: URL) -> Bool {
    contains(path: folder.path)
  }

  func contains(path: String) -> Bool {
    paths.contains { path == $0 || path.hasPrefix($0 + "/") }
  }

  mutating func set(_ folder: URL, kept: Bool) {
    if kept { paths.insert(folder.path) } else { paths.remove(folder.path) }
  }
}

/// The saved list of folders that zeroframe never recommends or changes.
public struct KeepList: Sendable {
  public enum Purpose: String, Sendable {
    /// Zeroframe never moves these folders to the Trash.
    case cleanup
    /// Zeroframe never recommends to exclude these folders from Spotlight.
    case spotlight
  }

  private let file: SavedFile<[String: Set<String>]>

  public init(home: URL) {
    file = SavedFile(home: home, name: "keep-list.json")
  }

  /// A damaged list must stop a cleanup, so `read` throws and `folders` keeps
  /// everything.
  public func folders(for purpose: Purpose) -> KeptFolders {
    guard let saved = try? file.read() ?? [:] else { return KeptFolders(paths: [""]) }
    return KeptFolders(paths: saved[purpose.rawValue] ?? [])
  }

  public func set(_ folder: URL, kept: Bool, for purpose: Purpose) throws {
    var saved = try file.read() ?? [:]
    var folders = KeptFolders(paths: saved[purpose.rawValue] ?? [])
    folders.set(folder, kept: kept)
    saved[purpose.rawValue] = folders.paths
    try file.write(saved)
  }
}
