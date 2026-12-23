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

/// Data that only its owner may change. Zeroframe shows the size and the way
/// to remove it, and never does it.
public struct OwnerCommand: Sendable {
  enum Place: Sendable {
    /// Relative to the home folder.
    case folder(String)
    /// The bundle identifier of an app whose data macOS guards. A look at its
    /// size would make macOS ask the user, so the size stays unknown.
    case app(String)
    /// All entries of a folder outside of the home folder with this name.
    case system(folder: String, prefix: String)
  }

  public enum Way: Sendable {
    case command(String)
    case advice(String)
  }

  public let name: String
  let place: Place
  public let way: Way

  init(name: String, place: Place, command: String) {
    self.init(name: name, place: place, way: .command(command))
  }

  init(name: String, place: Place, way: Way) {
    self.name = name
    self.place = place
    self.way = way
  }
}

public enum Catalog {
  public static let items: [CatalogItem] = packageCaches + xcode + devices + apps + review

  static let packageCaches: [CatalogItem] = [
    CatalogItem(
      "npm", "npm downloads", paths: [".npm/_cacache"],
      comesBack: "npm downloads packages again"),
    CatalogItem(
      "bun", "Bun downloads", paths: [".bun/install/cache"],
      comesBack: "Bun downloads packages again"),
    CatalogItem(
      "yarn", "Yarn downloads", paths: [".yarn/berry/cache", "Library/Caches/Yarn"],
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
      "cargo", "Cargo downloads",
      paths: [".cargo/registry/cache", ".cargo/registry/src", ".cargo/git/checkouts"],
      comesBack: "Cargo downloads crates again"),
    CatalogItem(
      "go-build", "Go build cache", paths: ["Library/Caches/go-build"],
      comesBack: "Go builds packages again; the next build is slow"),
    CatalogItem(
      "swiftpm", "Swift package downloads", paths: ["Library/Caches/org.swift.swiftpm"],
      comesBack: "Swift downloads packages again"),
    CatalogItem(
      "composer", "Composer downloads", paths: ["Library/Caches/composer"],
      comesBack: "Composer downloads packages again"),
    CatalogItem(
      "electron", "Electron downloads", paths: ["Library/Caches/electron"],
      comesBack: "Electron projects download it again"),
    CatalogItem(
      "homebrew", "Homebrew downloads", paths: ["Library/Caches/Homebrew"],
      comesBack: "Homebrew downloads formulae again"),
  ]

  static let devices: [CatalogItem] = [
    CatalogItem(
      "iphone-updates", "iPhone and iPad updates",
      paths: [
        "Library/iTunes/iPhone Software Updates", "Library/iTunes/iPad Software Updates",
      ],
      comesBack: "Finder downloads an update again when a device needs it")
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
      "edge", "Microsoft Edge cache", paths: ["Library/Caches/Microsoft Edge"],
      bundleIDs: ["com.microsoft.edgemac"], comesBack: "Edge loads pages again"),
    CatalogItem(
      "brave", "Brave cache", paths: ["Library/Caches/BraveSoftware/Brave-Browser"],
      bundleIDs: ["com.brave.Browser"], comesBack: "Brave loads pages again"),
    CatalogItem(
      "firefox", "Firefox cache", paths: ["Library/Caches/Firefox"],
      bundleIDs: ["org.mozilla.firefox"], comesBack: "Firefox loads pages again"),
    CatalogItem(
      "arc", "Arc cache", paths: ["Library/Caches/Arc"],
      bundleIDs: ["company.thebrowser.Browser"], comesBack: "Arc loads pages again"),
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
      "wallpaper-videos", "Moving wallpapers", tier: .review,
      paths: ["Library/Application Support/com.apple.wallpaper/aerials/videos"],
      comesBack: "macOS downloads a video again when you choose it as wallpaper"),
    CatalogItem(
      "playwright", "Playwright browsers", tier: .review, paths: ["Library/Caches/ms-playwright"],
      comesBack: "you run `npx playwright install` in each project"),
    CatalogItem(
      "puppeteer", "Puppeteer browsers", tier: .review, paths: [".cache/puppeteer"],
      comesBack: "you run `npx puppeteer browsers install` in each project"),
    CatalogItem(
      "xcode-archives", "Xcode archives", tier: .review,
      paths: ["Library/Developer/Xcode/Archives"], bundleIDs: ["com.apple.dt.Xcode"],
      comesBack:
        "archives do not come back; you need the archive of each published app to read its crash reports"
    ),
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
      name: "Programs that npx downloaded", place: .folder(".npm/_npx"),
      command: "npm cache npx rm --force"),
    OwnerCommand(
      name: "Go modules", place: .folder("go/pkg/mod"), command: "go clean -modcache"),
    OwnerCommand(
      name: "Old Cypress versions", place: .folder("Library/Caches/Cypress"),
      command: "npx cypress cache prune"),
    OwnerCommand(
      name: "iPhone and iPad simulators",
      place: .folder("Library/Developer/CoreSimulator/Devices"),
      command: "xcrun simctl delete unavailable"),
    OwnerCommand(
      name: "Unused Docker images and containers", place: .app("com.docker.docker"),
      command: "docker system prune --all"),
    OwnerCommand(
      name: "iPhone and iPad simulator systems, unused for a month",
      place: .system(
        folder: "/System/Library/AssetsV2",
        prefix: "com_apple_MobileAsset_iOSSimulatorRuntime"),
      command: "xcrun simctl runtime delete --notUsedSinceDays 30"),
    OwnerCommand(
      name: "Installers of macOS",
      place: .system(folder: "/Applications", prefix: "Install macOS"),
      way: .advice("Move them from the Applications folder to the Trash.")),
    OwnerCommand(
      name: "Apple Intelligence models",
      place: .system(
        folder: "/System/Library/AssetsV2", prefix: "com_apple_MobileAsset_UAF_FM_"),
      way: .advice("macOS has no button that removes them.")),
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
