import Foundation

/// The folders of the home folder that a check may look at.
struct HomeFolders {
  /// macOS asks the user as soon as a program counts or lists files here. Inside
  /// `Library`, that also covers iCloud Drive and the data of other apps.
  static let guarded: Set<String> = [
    "Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures",
  ]
  /// Guarded folders where people keep projects.
  static let personal = ["Documents", "Desktop"]

  let home: URL

  func list(includingPersonal: Bool) -> [URL] {
    let direct = Self.visibleFolders(in: home)
      .filter { !Self.guarded.contains($0.lastPathComponent) }
    let personal = includingPersonal ? Self.personal : []
    return direct
      + personal.flatMap { Self.visibleFolders(in: home.appendingPathComponent($0)) }
  }

  static func visibleFolders(in url: URL) -> [URL] {
    let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isVolumeKey]
    let children = try? FileManager.default.contentsOfDirectory(
      at: url, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
    return (children ?? []).filter { child in
      let values = try? child.resourceValues(forKeys: keys)
      return values?.isDirectory == true && values?.isPackage != true && values?.isVolume != true
    }.map { url.appendingPathComponent($0.lastPathComponent) }
  }
}
