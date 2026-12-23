import Darwin
import Foundation

/// Services of macOS that work for the same feature.
public struct ServiceTopic: Identifiable, Sendable {
  public let id: String
  public let name: String
  public let purpose: String
  /// The page with the official switch. Nil when macOS has none.
  public let page: SettingsPage?
  let programs: Set<String>
}

/// What the services of one topic used since they started.
public struct ServiceCost: Identifiable, Sendable {
  public let topic: ServiceTopic
  public let processorTime: TimeInterval
  public let memory: Int64
  public var id: String { topic.id }
}

/// Measures the services that run for the user. It reads only, and macOS does
/// not let it read services of the system itself.
public struct BackgroundReport: Sendable {
  struct Process: Sendable {
    let path: String
    let processorTime: TimeInterval
    let memory: Int64
  }

  let processes: @Sendable () -> [Process]

  public init() { self.init(processes: Self.running) }

  init(processes: @escaping @Sendable () -> [Process]) {
    self.processes = processes
  }

  /// The most expensive topic comes first.
  public func costs() -> [ServiceCost] {
    var totals: [String: (TimeInterval, Int64)] = [:]
    for process in processes() where Self.isFromApple(process.path) {
      let name = URL(fileURLWithPath: process.path).lastPathComponent
      guard let topic = Self.topics.first(where: { $0.programs.contains(name) }) else { continue }
      let (time, memory) = totals[topic.id] ?? (0, 0)
      totals[topic.id] = (time + process.processorTime, memory + process.memory)
    }
    return Self.topics.compactMap { topic in
      totals[topic.id].map { ServiceCost(topic: topic, processorTime: $0.0, memory: $0.1) }
    }.sorted { $0.processorTime > $1.processorTime }
  }

  /// Names alone are not enough: the remote-control app Parsec has a `parsecd`,
  /// and so has macOS.
  static func isFromApple(_ path: String) -> Bool {
    path.hasPrefix("/System/") || path.hasPrefix("/usr/libexec/")
  }

  public static func timeSinceBoot() -> TimeInterval {
    var boot = timeval()
    var size = MemoryLayout<timeval>.size
    guard sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0 else {
      return ProcessInfo.processInfo.systemUptime
    }
    return Date().timeIntervalSince1970 - TimeInterval(boot.tv_sec)
  }

  private static let running: @Sendable () -> [Process] = {
    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    let seconds = Double(timebase.numer) / Double(timebase.denom) / 1e9
    // Some processes can start between the two calls.
    let reserve = 64
    var ids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + reserve)
    let count = proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.size))
    return ids.prefix(Int(max(0, count))).compactMap { id in
      var path = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
      let length = proc_pidpath(id, &path, UInt32(path.count))
      var usage = rusage_info_v4()
      let result = withUnsafeMutablePointer(to: &usage) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
          proc_pid_rusage(id, RUSAGE_INFO_V4, $0)
        }
      }
      guard result == 0, length > 0 else { return nil }
      return Process(
        path: String(decoding: path.prefix(Int(length)), as: UTF8.self),
        processorTime: Double(usage.ri_user_time + usage.ri_system_time) * seconds,
        memory: Int64(usage.ri_phys_footprint))
    }
  }
}

extension BackgroundReport {
  static let topics: [ServiceTopic] = [
    ServiceTopic(
      id: "photos", name: "Photo and video analysis",
      purpose: "Finds people, places, and text in your pictures. It works through new pictures "
        + "once and then rests.",
      page: nil,
      programs: ["mediaanalysisd", "photoanalysisd", "photolibraryd", "cloudphotod"]),
    ServiceTopic(
      id: "app-search", name: "Search inside apps",
      purpose: "Lets Spotlight find mails, notes, and messages.", page: .spotlight,
      programs: [
        "corespotlightd", "managedcorespotlightd", "spotlightknowledged",
        "spotlightknowledged.updater", "spotlightknowledged.importer",
      ]),
    ServiceTopic(
      id: "predictions", name: "Predictions and suggestions",
      purpose: "Learns what you do to suggest apps, contacts, and actions.", page: .siri,
      programs: [
        "duetexpertd", "suggestd", "knowledge-agent", "knowledgeconstructiond",
        "intelligenceplatformd", "ContextStoreAgent", "proactived", "BiomeAgent", "biomesyncd",
        "parsecd", "tipsd",
      ]),
    ServiceTopic(
      id: "siri", name: "Siri and dictation", purpose: "Understands and answers your voice.",
      page: .siri,
      programs: [
        "assistantd", "assistant_service", "assistant_cdmd", "corespeechd", "siriknowledged",
        "siriactionsd", "siriinferenced", "sirittsd", "localspeechrecognition", "naturallanguaged",
      ]),
    ServiceTopic(
      id: "intelligence", name: "Apple Intelligence",
      purpose: "Writes and summarizes text, and makes pictures.", page: .siri,
      programs: [
        "generativeexperiencesd", "intelligenceflowd", "intelligencecontextd",
        "privatecloudcomputed", "visualintelligenced",
      ]),
    ServiceTopic(
      id: "widgets", name: "Widgets", purpose: "Keeps widgets up to date.", page: nil,
      programs: ["chronod"]),
    ServiceTopic(
      id: "games", name: "Game Center", purpose: "Friends and achievements in games.",
      page: .gameCenter, programs: ["gamed"]),
    ServiceTopic(
      id: "screen-time", name: "Screen Time and Family",
      purpose: "Counts how long you use apps, and applies family rules.", page: .screenTime,
      programs: ["ScreenTimeAgent", "UsageTrackingAgent", "familycircled", "FamilyControlsAgent"]),
    ServiceTopic(
      id: "messages", name: "Messages and calls",
      purpose: "Receives messages and calls, also from your iPhone.", page: nil,
      programs: [
        "imagent", "IMDPersistenceAgent", "callservicesd", "CommCenter", "avconferenced",
        "imtransferagent",
      ]),
    ServiceTopic(
      id: "media", name: "Music, TV, Books, and Weather",
      purpose: "Loads content of the Apple media apps.", page: nil,
      programs: [
        "AMPLibraryAgent", "AMPArtworkAgent", "AMPDeviceDiscoveryAgent", "itunescloudd", "newsd",
        "weatherd", "videosubscriptionsd", "watchlistd",
      ]),
    ServiceTopic(
      id: "analytics", name: "Ads and analytics",
      purpose: "Chooses ads, and sends usage data to Apple if you allowed it.", page: .analytics,
      programs: [
        "adprivacyd", "promotedcontentd", "geoanalyticsd", "inputanalyticsd", "triald",
      ]),
  ]
}
