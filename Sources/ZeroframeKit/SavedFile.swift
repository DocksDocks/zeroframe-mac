import Foundation

/// One JSON file in the Zeroframe folder of the user.
struct SavedFile<Content: Codable & Sendable>: Sendable {
  let url: URL

  init(home: URL, name: String) {
    url = home.appendingPathComponent("Library/Application Support/Zeroframe/\(name)")
  }

  /// Nil when nothing was saved. A damaged file throws, so that no caller
  /// replaces it by mistake.
  func read() throws -> Content? {
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    return try JSONDecoder().decode(Content.self, from: Data(contentsOf: url))
  }

  func write(_ content: Content) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(content).write(to: url, options: .atomic)
  }
}
