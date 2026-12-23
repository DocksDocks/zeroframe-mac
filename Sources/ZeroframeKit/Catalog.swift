/// How much a catalog item can cost the user when it goes away.
public enum Tier: String, Codable, Sendable {
  /// A cache that its owner builds or downloads again. Selected by default.
  case safe
  /// Large data that a person may still want. Cleaned only when named.
  case review
}

/// One thing that `clean` may move to the Trash.
public struct CatalogItem: Sendable {
  public let id: String
  public let name: String
  public let tier: Tier
  /// Exact folders, relative to the home folder. Never patterns.
  public let paths: [String]
  /// Apps that must not run while their cache moves.
  public let bundleIDs: [String]
  /// What the user gets back, and how.
  public let comesBack: String

  init(
    _ id: String, _ name: String, tier: Tier = .safe, paths: [String],
    bundleIDs: [String] = [], comesBack: String
  ) {
    self.id = id
    self.name = name
    self.tier = tier
    self.paths = paths
    self.bundleIDs = bundleIDs
    self.comesBack = comesBack
  }
}

/// A cache whose owner says that only its own command may change it.
/// Zeroframe shows the size and the command, and never runs it.
public struct OwnerCommand: Sendable {
  enum Place: Sendable {
    /// Relative to the home folder.
    case folder(String)
    /// The bundle identifier of an app whose data macOS guards. A look at its
    /// size would make macOS ask the user, so the size stays unknown.
    case app(String)
  }

  public let name: String
  let place: Place
  public let command: String
}

public enum Catalog {
  public static let items: [CatalogItem] = packageCaches + xcode + apps + review

  static let packageCaches: [CatalogItem] = [
    CatalogItem(
      "npm", "npm downloads", paths: [".npm/_cacache"],
      comesBack: "npm downloads packages again"),
    CatalogItem(
      "bun", "Bun downloads", paths: [".bun/install/cache"],
      comesBack: "Bun downloads packages again"),
    CatalogItem(
      "yarn", "Yarn downloads", paths: [".yarn/berry/cache"],
      comesBack: "Yarn downloads packages again"),
    CatalogItem(
      "pip", "pip downloads", paths: ["Library/Caches/pip"],
      comesBack: "pip downloads packages again"),
    CatalogItem(
      "cocoapods", "CocoaPods downloads", paths: ["Library/Caches/CocoaPods"],
      comesBack: "CocoaPods downloads pods again"),
    CatalogItem(
      "gradle", "Gradle caches", paths: [".gradle/caches"],
      comesBack: "Gradle downloads and builds them again; the next build is slow"),
    CatalogItem(
      "playwright", "Playwright browsers", paths: ["Library/Caches/ms-playwright"],
      comesBack: "run `npx playwright install` in each project"),
    CatalogItem(
      "homebrew", "Homebrew downloads", paths: ["Library/Caches/Homebrew"],
      comesBack: "Homebrew downloads formulae again"),
  ]

  static let xcode: [CatalogItem] = [
    CatalogItem(
      "xcode-derived-data", "Xcode build data", paths: ["Library/Developer/Xcode/DerivedData"],
      bundleIDs: ["com.apple.dt.Xcode"],
      comesBack: "Xcode builds it again; the next build is slow"),
    CatalogItem(
      "xcode-device-support", "Xcode device symbols",
      paths: ["Library/Developer/Xcode/iOS DeviceSupport"],
      bundleIDs: ["com.apple.dt.Xcode"],
      comesBack: "Xcode copies them again when you connect the device"),
  ]

  static let apps: [CatalogItem] = [
    CatalogItem(
      "chrome", "Google Chrome cache", paths: ["Library/Caches/Google/Chrome"],
      bundleIDs: ["com.google.Chrome"], comesBack: "Chrome loads pages again"),
    CatalogItem(
      "spotify", "Spotify cache", paths: ["Library/Caches/com.spotify.client"],
      bundleIDs: ["com.spotify.client"], comesBack: "Spotify streams songs again"),
    electron("discord", "Discord cache", folder: "discord", bundleID: "com.hnc.Discord"),
    electron("slack", "Slack cache", folder: "Slack", bundleID: "com.tinyspeck.slackmacgap"),
    electron(
      "vscode", "Visual Studio Code cache", folder: "Code", bundleID: "com.microsoft.VSCode",
      extra: ["CachedData", "CachedExtensionVSIXs"]),
  ]

  static let review: [CatalogItem] = [
    CatalogItem(
      "huggingface", "Hugging Face models", tier: .review, paths: [".cache/huggingface/hub"],
      comesBack: "you download each model again"),
    CatalogItem(
      "llama-cpp", "llama.cpp models", tier: .review, paths: ["Library/Caches/llama.cpp"],
      comesBack: "you download each model again"),
    CatalogItem(
      "android-emulators", "Android emulators and their data", tier: .review,
      paths: [".android/avd"], bundleIDs: ["com.google.android.studio"],
      comesBack: "you create the emulators again; their data does not come back"),
  ]

  public static let ownerCommands: [OwnerCommand] = [
    OwnerCommand(name: "uv cache", place: .folder(".cache/uv"), command: "uv cache clean"),
    OwnerCommand(
      name: "pnpm store", place: .folder("Library/pnpm/store"), command: "pnpm store prune"),
    OwnerCommand(
      name: "iPhone and iPad simulators",
      place: .folder("Library/Developer/CoreSimulator/Devices"),
      command: "xcrun simctl delete unavailable"),
    OwnerCommand(
      name: "Unused Docker images and containers", place: .app("com.docker.docker"),
      command: "docker system prune --all"),
  ]

  /// Electron apps keep these rebuildable folders beside settings and logins.
  private static func electron(
    _ id: String, _ name: String, folder: String, bundleID: String, extra: [String] = []
  ) -> CatalogItem {
    let caches = ["Cache", "Code Cache", "GPUCache"] + extra
    return CatalogItem(
      id, name, paths: caches.map { "Library/Application Support/\(folder)/\($0)" },
      bundleIDs: [bundleID], comesBack: "the app loads its content again")
  }
}
