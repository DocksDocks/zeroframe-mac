public enum Command: Equatable, Sendable {
  case scan
  case clean(ids: [String], dryRun: Bool, yes: Bool)
  case undo
  case projects(unusedDays: Int, personal: Bool, clean: Bool, yes: Bool)
  case keep(folders: [String])
  case unkeep(folders: [String])
  case spotlight(personal: Bool)
  case exclude(folders: [String], yes: Bool)
  case include(folders: [String])
  case startup
  case display(rescue: Bool)
  case system
  case changeSystem(id: String, isOn: Bool)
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
    case "projects":
      let clean = rest.take("--clean")
      let yes = rest.take("--yes")
      let personal = rest.take("--personal")
      let days = try rest.takeNumber("--unused") ?? 0
      guard days > 0 || !clean else {
        throw UsageError(text: "Add --unused and a number of days to --clean.")
      }
      self = .projects(unusedDays: days, personal: personal, clean: clean, yes: yes)
    case "keep": self = .keep(folders: rest.takeNames())
    case "unkeep": self = .unkeep(folders: rest.takeNames())
    case "spotlight": self = .spotlight(personal: rest.take("--personal"))
    case "exclude":
      let yes = rest.take("--yes")
      self = .exclude(folders: rest.takeNames(), yes: yes)
    case "include":
      let folders = rest.takeNames()
      guard !folders.isEmpty else { throw UsageError(text: "Name the folder to include.") }
      self = .include(folders: folders)
    case "startup": self = .startup
    case "display": self = .display(rescue: rest.take("on"))
    case "system":
      let words = rest.takeNames()
      if words.isEmpty {
        self = .system
      } else if words.count == 2, ["on", "off"].contains(words[1]),
        SystemSettings.all.contains(where: { $0.id == words[0] })
      {
        self = .changeSystem(id: words[0], isOn: words[1] == "on")
      } else {
        throw UsageError(
          text:
            "Write the name of a setting, then `on` or `off`. `zeroframe system` shows the names."
        )
      }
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

  fileprivate mutating func takeNumber(_ flag: String) throws(UsageError) -> Int? {
    guard let index = firstIndex(of: flag) else { return nil }
    guard index + 1 < count, let number = Int(self[index + 1]), number > 0 else {
      throw UsageError(text: "Write a number of days after \(flag).")
    }
    removeSubrange(index...index + 1)
    return number
  }

  fileprivate mutating func take(_ flag: String) -> Bool {
    let count = count
    removeAll { $0 == flag }
    return self.count < count
  }
}
