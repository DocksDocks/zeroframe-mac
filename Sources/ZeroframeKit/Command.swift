public enum Command: Equatable, Sendable {
  case scan
  case clean(ids: [String], dryRun: Bool, yes: Bool)
  case undo
  case spotlight(personal: Bool)
  case exclude(folders: [String], yes: Bool)
  case include(folders: [String])
  case startup
  case help
  case version
}

public struct UsageError: Error, Equatable, Sendable {
  public let text: String
}

extension Command {
  public init(_ arguments: [String]) throws(UsageError) {
    let name = arguments.first ?? "scan"
    var rest = Array(arguments.dropFirst())
    switch name {
    case "scan": self = .scan
    case "clean":
      let dryRun = rest.take("--dry-run")
      let yes = rest.take("--yes")
      let ids = rest.takeNames()
      let known = Set(Catalog.items.map(\.id))
      if let id = ids.first(where: { !known.contains($0) }) {
        throw UsageError(
          text: "Unknown item: \(printable(id)). Run `zeroframe scan` for the names.")
      }
      self = .clean(ids: ids, dryRun: dryRun, yes: yes)
    case "undo": self = .undo
    case "spotlight": self = .spotlight(personal: rest.take("--personal"))
    case "exclude":
      let yes = rest.take("--yes")
      self = .exclude(folders: rest.takeNames(), yes: yes)
    case "include":
      let folders = rest.takeNames()
      guard !folders.isEmpty else { throw UsageError(text: "Name the folder to include.") }
      self = .include(folders: folders)
    case "startup": self = .startup
    case "help", "--help", "-h": self = .help
    case "version", "--version": self = .version
    default: throw UsageError(text: "Unknown command: \(printable(name))")
    }
    if let extra = rest.first { throw UsageError(text: "Unknown option: \(printable(extra))") }
  }

  /// `clean` without names never selects an item that needs review.
  public static func selection(_ ids: [String]) -> [CatalogItem] {
    Catalog.items.filter { ids.isEmpty ? $0.tier == .safe : ids.contains($0.id) }
  }
}

extension [String] {
  fileprivate mutating func takeNames() -> [String] {
    let names = filter { !$0.hasPrefix("-") }
    removeAll { !$0.hasPrefix("-") }
    return names
  }

  fileprivate mutating func take(_ flag: String) -> Bool {
    let count = count
    removeAll { $0 == flag }
    return self.count < count
  }
}
