import CryptoKit
import Foundation

/// The startup items that the user marked as known.
///
/// A mark belongs to a fingerprint and not to a name, so an item that changes
/// needs a look again.
public struct KnownStartup: Sendable {
  private let file: SavedFile<[String: String]>

  public init(home: URL) {
    file = SavedFile(home: home, name: "known-startup.json")
  }

  /// Saves the fingerprint that the user saw, not the state of the files now.
  public func set(_ item: StartupItem, known: Bool) throws {
    var fingerprints = try file.read() ?? [:]
    fingerprints[item.file.path] = known ? item.fingerprint : nil
    try file.write(fingerprints)
  }

  /// Items count as unknown when the saved file is damaged.
  func fingerprints() -> [String: String] {
    (try? file.read()) ?? [:]
  }

  /// Covers the startup file and each file that it names, such as a script
  /// that a shell runs.
  static func fingerprint(of file: URL, naming arguments: [String]) -> String {
    let paths = [file.path] + arguments.filter { $0.hasPrefix("/") }
    var hash = SHA256()
    for path in paths {
      let content = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
      hash.update(data: Data(SHA256.hash(data: content ?? Data("missing".utf8))))
    }
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
  }
}
