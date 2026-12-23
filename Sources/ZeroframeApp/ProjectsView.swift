import SwiftUI
import ZeroframeKit

enum UnusedAge: String, CaseIterable, Identifiable {
  case week = "a Week"
  case twoWeeks = "2 Weeks"
  case month = "a Month"
  case threeMonths = "3 Months"
  case sixMonths = "6 Months"
  case year = "a Year"

  var id: Self { self }

  var days: Int {
    switch self {
    case .week: 7
    case .twoWeeks: 14
    case .month: 30
    case .threeMonths: 90
    case .sixMonths: 180
    case .year: 365
    }
  }
}

struct ProjectsView: View {
  @Bindable var model: Model

  var body: some View {
    if let projects = model.projects {
      List {
        Section {
          if projects.isEmpty { Text("No project has a build folder that can go.") }
          ForEach(projects, id: \.url, content: row)
        } header: {
          Text("Build folders of your projects")
        } footer: {
          Text(
            "Zeroframe offers only folders that a tool builds or downloads again and that git "
              + "does not track. Your own files stay.")
        }
        if !model.checksPersonalFolders { PersonalFoldersSection(model: model) }
        KeptSection(model: model, folders: model.kept, purpose: .cleanup)
      }
      .safeAreaInset(edge: .bottom, spacing: 0) { actions }
    } else {
      ProgressView("Looking for projects…").frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private func row(_ project: Project) -> some View {
    HStack {
      Toggle(isOn: $model.selectedProjects.contains(project.url)) {
        Row(
          title: printable(project.url.shortPath), detail: detail(of: project),
          value: project.bytes.bytes)
      }
      .disabled(project.refusal != nil)
      Menu {
        keepButton(project)
        Button("Show in Finder") {
          NSWorkspace.shared.activateFileViewerSelecting(project.artifacts.map(\.url))
        }
      } label: {
        Label("More", systemImage: "ellipsis.circle")
      }
      .labelStyle(.iconOnly)
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
    }
    .contextMenu { keepButton(project) }
  }

  private func keepButton(_ project: Project) -> some View {
    Button("Always Keep") { Task { await model.keep(project.url, true, for: .cleanup) } }
  }

  private func detail(of project: Project) -> String {
    let kinds = Set(project.artifacts.map(\.kind)).sorted().formatted(.list(type: .and))
    let used = project.lastUsed.formatted(.relative(presentation: .named))
    let state = project.refusal.map { "This project \($0.text)." } ?? "Last change: \(used)."
    return "\(kinds). \(state)"
  }

  private var selected: [Project] {
    model.readyProjects.filter { model.selectedProjects.contains($0.url) }
  }

  private var actions: some View {
    ActionBar {
      Menu("Select Unused for…") {
        ForEach(UnusedAge.allCases) { age in
          let projects = model.projects(unusedForDays: age.days)
          Button(
            "\(age.rawValue): \(projects.count) projects, "
              + projects.reduce(0) { $0 + $1.bytes }.bytes
          ) { model.selectedProjects = Set(projects.map(\.url)) }
          .disabled(projects.isEmpty)
        }
        Divider()
        Button("Select None") { model.selectedProjects = [] }
      }
      .fixedSize()
      UndoButtons(model: model)
      Spacer()
      Button("Move \(selected.reduce(0) { $0 + $1.bytes }.bytes) to Trash") {
        Task { await model.clean(selected) }
      }
      .buttonStyle(.borderedProminent)
      .disabled(selected.isEmpty)
    }
    .disabled(model.isWorking)
  }
}

/// Checks Documents and Desktop only after the user asks for it.
struct PersonalFoldersSection: View {
  let model: Model

  var body: some View {
    Section("Not checked") {
      HStack {
        Row(
          title: "Documents and Desktop",
          detail: "Check them if you keep code projects there. macOS asks for permission first.",
          value: "")
        Button("Check") { Task { await model.checkPersonalFolders() } }
      }
    }
  }
}
