import Darwin
import Foundation

/// Why Zeroframe leaves a folder alone.
public enum Refusal: Error, Equatable, Sendable {
  case missing
  case kept
  case outsideHome
  case symbolicLink(String)
  case notAFolder
  case otherOwner
  case otherVolume
  case appRunning(String)
  case inUse(String)

  public var text: String {
    switch self {
    case .missing: "is not there"
    case .kept: "is on your keep list"
    case .outsideHome: "is not inside the home folder"
    case .symbolicLink(let path): "goes through a symbolic link: \(printable(path))"
    case .notAFolder: "is not a folder"
    case .otherOwner: "belongs to another user"
    case .otherVolume: "is on another disk"
    case .appRunning(let app): "is in use; quit \(printable(app)) first"
    case .inUse(let process): "is in use by \(printable(process))"
    }
  }
}

/// Resolves a catalog path to a folder that is safe to move.
public struct PathGuard: Sendable {
  let home: URL
  let user: uid_t

  public init(home: URL, user: uid_t = getuid()) {
    self.home = Self.realPath(home)
    self.user = user
  }

  /// The system reports open files by their real path.
  static func realPath(_ url: URL) -> URL {
    guard let path = realpath(url.path, nil) else { return url }
    defer { free(path) }
    return URL(fileURLWithPath: String(cString: path), isDirectory: true)
  }

  /// Checks every folder from the home folder down, so that a link cannot
  /// redirect a catalog path to other files.
  public func folder(_ relative: String) throws(Refusal) -> URL {
    let parts = relative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard !parts.isEmpty, !parts.contains(where: { ["", ".", ".."].contains($0) }) else {
      throw .outsideHome
    }
    let volume = try status(home).st_dev
    var url = home
    for part in parts {
      url.appendPathComponent(part)
      let entry = try status(url)
      switch entry.st_mode & S_IFMT {
      case S_IFDIR: break
      case S_IFLNK: throw .symbolicLink(url.path)
      default: throw .notAFolder
      }
      guard entry.st_uid == user else { throw .otherOwner }
      guard entry.st_dev == volume else { throw .otherVolume }
    }
    return url
  }

  private func status(_ url: URL) throws(Refusal) -> stat {
    var entry = stat()
    guard lstat(url.path, &entry) == 0 else { throw .missing }
    return entry
  }
}

/// Names from the disk can hold control characters that a terminal obeys.
public func printable(_ text: String) -> String {
  String(
    String.UnicodeScalarView(
      text.unicodeScalars.map { scalar in
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator: "\u{FFFD}"
        default: scalar
        }
      }))
}
