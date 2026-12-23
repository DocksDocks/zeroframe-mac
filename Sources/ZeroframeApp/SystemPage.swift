import SwiftUI
import ZeroframeKit

struct SystemPage: View {
  let settings: SystemSettings
  var report = BackgroundReport()
  @State private var isOn: Set<String> = []
  @State private var costs: [ServiceCost] = []
  @State private var problem: String?

  var body: some View {
    Form {
      if let problem {
        Label(problem, systemImage: "exclamationmark.triangle.fill")
          .symbolRenderingMode(.multicolor)
      }
      ForEach(SystemSetting.Group.allCases, id: \.self) { group in
        Section(group.rawValue) {
          ForEach(SystemSettings.all.filter { $0.group == group }, content: row)
        }
      }
      Section("Only you can change these, in System Settings") {
        link("Fewer animations and less transparency", .animations)
        link("Siri and Apple Intelligence", .siri)
        link("Usage data for Apple", .analytics)
      }
      servicesSection
    }
    .formStyle(.grouped)
    .onAppear(perform: refresh)
    // The user can come back from System Settings.
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in refresh() }
  }

  private func refresh() {
    isOn = Set(SystemSettings.all.filter(settings.isOn).map(\.id))
    costs = report.costs()
  }

  private func row(_ setting: SystemSetting) -> some View {
    let isManaged = settings.isManaged(setting)
    let details = [
      isManaged ? "Your organization controls this setting." : setting.effect, setting.start.note,
    ]
    return Toggle(isOn: Binding(get: { isOn.contains(setting.id) }, set: { set(setting, $0) })) {
      Text(setting.name)
      Text(details.compactMap(\.self).joined(separator: " "))
    }
    .disabled(isManaged)
  }

  private func set(_ setting: SystemSetting, _ isOn: Bool) {
    problem = nil
    do { try settings.set(setting, on: isOn) } catch {
      problem = "\(setting.name): \(error.localizedDescription)"
    }
    refresh()
  }

  private func link(_ name: String, _ page: SettingsPage) -> some View {
    LabeledContent(name) { Button("Open…") { NSWorkspace.shared.open(page.url) } }
  }

  // MARK: Services

  private var servicesSection: some View {
    Section {
      ForEach(costs) { cost in
        LabeledContent {
          HStack(spacing: 12) {
            Text("\(cost.processorTime.shortTime), \(cost.memory.bytes)").monospacedDigit()
            if let page = cost.topic.page {
              Button("Open…") { NSWorkspace.shared.open(page.url) }
                .help("Open the switch in System Settings")
            }
          }
        } label: {
          Text(cost.topic.name)
          Text(cost.topic.purpose)
        }
      }
    } header: {
      Text("What macOS does in the background")
      Text(summary)
    } footer: {
      Text(
        "Processor time and memory of the services that run for you. macOS starts them again if "
          + "somebody stops them, so Zeroframe shows the official switches instead.")
    }
  }

  private var summary: String {
    let sinceBoot = BackgroundReport.timeSinceBoot()
    let time = costs.reduce(0) { $0 + $1.processorTime }
    let memory = costs.reduce(0) { $0 + $1.memory }
    let share = (time / max(sinceBoot, 1)).formatted(.percent.precision(.significantDigits(1...2)))
    return "Since this Mac started \(sinceBoot.shortTime) ago, they used \(share) of one processor "
      + "core and \(memory.bytes) of memory."
  }
}

extension TimeInterval {
  /// The two largest units, for example "4 days, 14 hr".
  fileprivate var shortTime: String {
    let minute = 60.0
    guard self >= minute else { return "under 1 min" }
    return Duration.seconds(self).formatted(
      .units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
  }
}
