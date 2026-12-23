import Foundation

/// A folder that a tool built from the other files of a project.
public struct Artifact: Equatable, Sendable {
  public let url: URL
  /// What the folder holds, for example "npm packages".
  public let kind: String
  public let bytes: Int64
}

public struct Project: Sendable {
  public let url: URL
  /// The newest change of a file, a commit, or a build.
  public let lastUsed: Date
  public let artifacts: [Artifact]
  /// Set when the project must stay for now.
  public let refusal: Refusal?

  public var bytes: Int64 { artifacts.reduce(0) { $0 + $1.bytes } }

  public func isUnused(forDays days: Int, now: Date = Date()) -> Bool {
    let secondsPerDay: TimeInterval = 86_400
    return now.timeIntervalSince(lastUsed) >= Double(days) * secondsPerDay
  }
}

/// Which folders a tool can build again, and what proves it.
struct ArtifactRule: Sendable {
  let folder: String
  let kind: String
  /// One of these files must be beside the folder.
  let proof: Set<String>
  /// A workspace keeps its lock file in a parent folder of the project.
  var proofInParent = false
  /// A file that must be inside, because the folder name alone says little.
  var inside: String?

  private static let locks: Set<String> = [
    "bun.lock", "bun.lockb", "package-lock.json", "pnpm-lock.yaml", "yarn.lock",
  ]
  private static let python: Set<String> = [
    "Pipfile", "pyproject.toml", "requirements.txt", "uv.lock",
  ]
  private static let gradle: Set<String> = ["build.gradle", "build.gradle.kts"]

  static let all: [ArtifactRule] = [
    ArtifactRule(folder: "node_modules", kind: "npm packages", proof: locks, proofInParent: true),
    ArtifactRule(folder: ".next", kind: "Next.js build", proof: ["package.json"]),
    ArtifactRule(folder: ".nuxt", kind: "Nuxt build", proof: ["package.json"]),
    ArtifactRule(folder: ".svelte-kit", kind: "SvelteKit build", proof: ["package.json"]),
    ArtifactRule(folder: ".turbo", kind: "Turborepo cache", proof: ["package.json"]),
    ArtifactRule(folder: "Pods", kind: "CocoaPods", proof: ["Podfile.lock"]),
    ArtifactRule(folder: "target", kind: "Rust build", proof: ["Cargo.toml"]),
    ArtifactRule(folder: "target", kind: "Maven build", proof: ["pom.xml"]),
    ArtifactRule(folder: ".build", kind: "Swift build", proof: ["Package.swift"]),
    ArtifactRule(folder: "build", kind: "Gradle build", proof: gradle),
    ArtifactRule(folder: ".gradle", kind: "Gradle cache", proof: gradle),
    ArtifactRule(folder: "build", kind: "Flutter build", proof: ["pubspec.yaml"]),
    ArtifactRule(folder: ".dart_tool", kind: "Dart cache", proof: ["pubspec.yaml"]),
    ArtifactRule(
      folder: ".venv", kind: "Python packages", proof: python, inside: "pyvenv.cfg"),
    ArtifactRule(folder: "venv", kind: "Python packages", proof: python, inside: "pyvenv.cfg"),
  ]
  static let folders = Set(all.map(\.folder))
  /// Files that make a folder a project when it has no git repository.
  static let manifests = all.reduce(into: Set<String>()) { $0.formUnion($1.proof) }
}

/// Finds projects whose build folders can go. It reads only.
public struct ProjectScanner: Sendable {
  let home: URL
  let usage: UsageProbe
  let kept: KeptFolders

  public init(home: URL, usage: UsageProbe = .system) {
    self.home = PathGuard.realPath(home)
    self.usage = usage
    kept = KeepList(home: home).folders(for: .cleanup)
  }

  /// Projects with build folders, largest first. macOS asks the user for
  /// permission only when `includingPersonal` is true.
  public func projects(includingPersonal: Bool = false) -> [Project] {
    let open = usage.openFiles()
    return HomeFolders(home: home).list(includingPersonal: includingPersonal)
      .concurrentMap { folder in
        var walk = ProjectWalk(kept: kept)
        walk.visit(folder)
        return walk.found
      }
      .joined()
      .map { project(from: $0, open: open) }
      .filter { $0.bytes > 0 }
      .sorted { $0.bytes > $1.bytes }
  }

  /// Looks at one project again, right before a cleanup.
  func current(_ project: Project) -> Project? {
    var walk = ProjectWalk(kept: kept)
    walk.visit(project.url)
    return walk.found.first { $0.root == project.url }
      .map { self.project(from: $0, open: usage.openFiles()) }
  }

  private func project(from found: ProjectWalk.Found, open: [OpenFile]) -> Project {
    let artifacts = found.artifacts.map {
      Artifact(url: $0.url, kind: $0.kind, bytes: FolderSize.bytes(of: $0.url))
    }
    let refusal = open.first { $0.isInside(found.root) }.map { Refusal.inUse($0.process) }
    return Project(
      url: found.root, lastUsed: found.newest,
      artifacts: artifacts.filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes },
      refusal: refusal)
  }
}

/// Walks through folders and collects the build folders of each project.
struct ProjectWalk {
  struct Found {
    let root: URL
    var newest = Date.distantPast
    var artifacts: [(url: URL, kind: String)] = []
  }

  /// Folders without a project end the walk after this many levels.
  private static let searchDepth = 4
  private static let keys: Set<URLResourceKey> = [
    .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isVolumeKey, .contentModificationDateKey,
  ]

  let kept: KeptFolders
  private(set) var found: [Found] = []

  init(kept: KeptFolders) { self.kept = kept }

  mutating func visit(_ folder: URL) {
    visit(folder, project: nil, repository: nil, hasLock: false, depth: 0)
  }

  private mutating func visit(
    _ folder: URL, project: Int?, repository: Repository?, hasLock: Bool, depth: Int
  ) {
    guard project != nil || depth <= Self.searchDepth else { return }
    let children =
      (try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: Array(Self.keys))) ?? []
    let names = Set(children.map(\.lastPathComponent))
    let isRepository = names.contains(".git")
    let repository = isRepository ? Repository(root: folder) : repository
    // A lock file outside of a repository says nothing about its packages.
    let hasLock = hasLock && !isRepository
    var project = project
    if isRepository || (project == nil && !names.isDisjoint(with: ArtifactRule.manifests)) {
      project = found.count
      found.append(Found(root: folder, newest: repository?.lastCommit ?? .distantPast))
    }

    for child in children {
      let name = child.lastPathComponent
      guard let values = try? child.resourceValues(forKeys: Self.keys) else { continue }
      guard values.isDirectory == true else {
        if let project, name != ".DS_Store" { use(values.contentModificationDate, in: project) }
        continue
      }
      guard values.isPackage != true, values.isSymbolicLink != true, values.isVolume != true else {
        continue
      }
      let url = folder.appendingPathComponent(name)
      if let project, let rule = rule(for: name, beside: names, at: url, hasLock: hasLock) {
        if !kept.contains(url), repository?.tracks(url) != true {
          found[project].artifacts.append((url, rule.kind))
          use(values.contentModificationDate, in: project)
        }
      } else if !name.hasPrefix("."), !ArtifactRule.folders.contains(name) {
        visit(
          url, project: project, repository: repository,
          hasLock: hasLock || names.contains { Self.isLock($0) }, depth: depth + 1)
      }
    }
  }

  private mutating func use(_ date: Date?, in project: Int) {
    if let date { found[project].newest = max(found[project].newest, date) }
  }

  private func rule(
    for name: String, beside names: Set<String>, at url: URL, hasLock: Bool
  ) -> ArtifactRule? {
    ArtifactRule.all.first { rule in
      rule.folder == name
        && (!rule.proof.isDisjoint(with: names) || (rule.proofInParent && hasLock))
        && rule.inside.map {
          FileManager.default.fileExists(atPath: url.appendingPathComponent($0).path)
        } ?? true
    }
  }

  private static func isLock(_ name: String) -> Bool {
    ArtifactRule.all[0].proof.contains(name)
  }
}

/// The parts of a git repository that the walk needs. It starts no program.
struct Repository {
  /// Version 4 of the index shortens paths, so a search in it proves nothing.
  private static let searchableVersions: Set<UInt8> = [2, 3]

  let root: URL
  let lastCommit: Date?
  private let index: Data?

  init(root: URL) {
    self.root = root
    let folder = Self.gitFolder(of: root)
    let log = folder.appendingPathComponent("logs/HEAD")
    lastCommit =
      (try? log.resourceValues(forKeys: [.contentModificationDateKey]))?
      .contentModificationDate
    index = try? Data(
      contentsOf: folder.appendingPathComponent("index"), options: .mappedIfSafe)
  }

  /// True when git tracks a file in the folder, and also when nobody can tell.
  /// A repository without an index tracks nothing yet.
  func tracks(_ folder: URL) -> Bool {
    guard let index else { return false }
    let versionByte = 7
    guard index.count > versionByte,
      Self.searchableVersions.contains(index[index.startIndex + versionByte])
    else { return true }
    let relative = folder.path.dropFirst(root.path.count + 1) + "/"
    return index.range(of: Data(relative.utf8)) != nil
  }

  /// A worktree has a file named `.git` that points to the real folder.
  private static func gitFolder(of root: URL) -> URL {
    let git = root.appendingPathComponent(".git")
    guard let text = try? String(contentsOf: git, encoding: .utf8),
      let path = text.split(separator: "\n").first?.split(separator: " ").last
    else { return git }
    return URL(fileURLWithPath: String(path), relativeTo: root)
  }
}
