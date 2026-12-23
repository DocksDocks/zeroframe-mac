import SwiftUI
import ZeroframeKit

struct SystemPage: View {
  let settings: SystemSettings
  @State private var isOn: Set<String> = []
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
      Section {
        ForEach(ManualSetting.all) { setting in
          LabeledContent {
            Button("Open…") { NSWorkspace.shared.open(setting.url) }
          } label: {
            Text(setting.name)
            Text(setting.place)
          }
        }
      } header: {
        Text("macOS lets only you change these")
        Text("The button opens the right page of System Settings.")
      }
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
}
