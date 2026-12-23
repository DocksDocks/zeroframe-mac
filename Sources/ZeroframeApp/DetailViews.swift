import SwiftUI
import ZeroframeKit

struct CleanupView: View {
  @Bindable var model: Model
  @State private var isConfirming = false

  var body: some View {
    if let findings = model.findings {
      List {
        section("Caches that come back by themselves", findings.filter { $0.item.tier == .safe })
        section("Needs your decision", findings.filter { $0.item.tier == .review })
        if !model.ownerCommands.isEmpty {
          Section("You remove these yourself") {
            ForEach(model.ownerCommands, id: \.command.name) { command, bytes in
              OwnerRow(command: command, bytes: bytes)
            }
          }
        }
        KeptSection(model: model, folders: model.kept, purpose: .cleanup)
      }
      .safeAreaInset(edge: .bottom, spacing: 0) { actions }
    } else {
      ProgressView("Measuring caches…").frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  @ViewBuilder private func section(_ title: String, _ findings: [Finding]) -> some View {
    if !findings.isEmpty {
      Section(title) {
        ForEach(findings, id: \.item.id) { finding in
          Toggle(isOn: $model.selectedItems.contains(finding.item.id)) {
            Row(
              title: finding.item.name,
              detail: finding.refusal.map { "This cache \($0.text)." } ?? comesBack(finding.item),
              value: finding.bytes.bytes)
          }
          .disabled(finding.refusal != nil)
          .contextMenu { keepButton(finding) }
        }
      }
    }
  }

  private func keepButton(_ finding: Finding) -> some View {
    Button("Always Keep") {
      Task {
        for folder in finding.folders { await model.keep(folder.url, true, for: .cleanup) }
      }
    }
  }

  private func comesBack(_ item: CatalogItem) -> String {
    "After a cleanup: \(item.comesBack)."
  }

  private var actions: some View {
    ActionBar {
      UndoButtons(model: model)
      Spacer()
      Button("Move \(model.selected.reduce(0) { $0 + $1.bytes }.bytes) to Trash") {
        if needsDecision.isEmpty { clean() } else { isConfirming = true }
      }
      .buttonStyle(.borderedProminent)
      .disabled(model.selected.isEmpty)
      .confirmationDialog(
        "Move \(needsDecision.map(\.name).formatted(.list(type: .and))) to the Trash?",
        isPresented: $isConfirming
      ) {
        Button("Move to Trash", role: .destructive, action: clean)
      } message: {
        Text(
          needsDecision.map { "\($0.name): \($0.comesBack)." }.joined(separator: "\n")
            + "\nYou can put everything back until you empty the Trash.")
      }
    }
    .disabled(model.isWorking)
  }

  private var needsDecision: [CatalogItem] {
    model.selected.map(\.item).filter { $0.tier == .review }
  }

  private func clean() {
    Task { await model.clean(model.selected.map(\.item)) }
  }
}

private struct OwnerRow: View {
  let command: OwnerCommand
  let bytes: Int64?

  var body: some View {
    HStack {
      switch command.way {
      case .command(let text):
        Row(
          title: command.name, detail: "Run this command in the Terminal: \(text)",
          value: bytes?.bytes ?? "")
        Button("Copy Command", systemImage: "doc.on.doc") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(text, forType: .string)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .help("Copy the command")
      case .advice(let text):
        Row(title: command.name, detail: text, value: bytes?.bytes ?? "")
      }
    }
  }
}

struct SpotlightView: View {
  @Bindable var model: Model

  var body: some View {
    if model.indexed != nil {
      List {
        if model.engine.exclusions == nil { manualSteps }
        Section("Folders with many indexed files") {
          if model.searchable.isEmpty { Text("No folder has 1,000 files or more in the index.") }
          ForEach(model.searchable, id: \.url) { folder in
            Toggle(isOn: $model.selectedFolders.contains(folder.url.path)) {
              Row(
                title: folder.shortPath, detail: folder.content.text,
                value: "\(folder.items.formatted()) files")
            }
            .contextMenu {
              if folder.suggested {
                Button("Always Keep in Spotlight") {
                  Task { await model.keep(folder.url, true, for: .spotlight) }
                }
              }
            }
          }
        }
        if !model.checksPersonalFolders { PersonalFoldersSection(model: model) }
        KeptSection(model: model, folders: model.keptInSpotlight, purpose: .spotlight)
        if !model.excluded.isEmpty {
          Section("Excluded from Spotlight") {
            ForEach(model.excluded, id: \.self) { folder in
              HStack {
                Text(printable(folder.shortPath))
                Spacer()
                Button("Search Again") { Task { await model.include(folder) } }
              }
              .padding(.vertical, 4)
            }
          }
        }
      }
      .disabled(model.isWorking)
      .safeAreaInset(edge: .bottom, spacing: 0) { actions }
    } else {
      ProgressView("Counting files in the Spotlight index…")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private var manualSteps: some View {
    Section("This version of macOS needs your help") {
      Text("Open Spotlight settings, select Search Privacy, and add the folders with the + button.")
    }
  }

  private var selected: [IndexedFolder] {
    model.searchable.filter { model.selectedFolders.contains($0.url.path) }
  }

  private var actions: some View {
    ActionBar {
      Text("Files in excluded folders no longer appear in Spotlight or in Finder search.")
        .font(.callout).foregroundStyle(.secondary)
      Spacer()
      if model.engine.exclusions == nil {
        Button("Open Spotlight Settings") { _ = SpotlightReport.openSettings() }
          .buttonStyle(.borderedProminent)
      } else {
        Button(selected.count == 1 ? "Exclude 1 Folder" : "Exclude \(selected.count) Folders") {
          Task { await model.exclude(selected.map(\.url)) }
        }
        .buttonStyle(.borderedProminent)
        .disabled(selected.isEmpty || model.isWorking)
      }
    }
  }
}

struct StartupView: View {
  let model: Model

  var body: some View {
    if let items = model.startup {
      List {
        section("Needs a look", items.filter(\.needsReview)) { item in
          Button("Mark as Known") { Task { await model.mark(item, known: true) } }
            .help("Stop showing this version of the item here")
        }
        section("Known to you", items.filter(\.isKnown)) { item in
          Button("Remove Mark") { Task { await model.mark(item, known: false) } }
        }
        section("Known developer", items.filter { !$0.needsReview && !$0.isKnown }) { _ in }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        ActionBar {
          Text("If an item that you marked as known changes, it needs a look again.")
            .font(.callout).foregroundStyle(.secondary)
          Spacer()
        }
      }
    } else {
      ProgressView("Checking startup items…").frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  @ViewBuilder private func section(
    _ title: String, _ items: [StartupItem],
    @ViewBuilder action: @escaping (StartupItem) -> some View
  ) -> some View {
    if !items.isEmpty {
      Section(title) {
        ForEach(items, id: \.file) { item in
          HStack {
            Row(
              title: printable(item.file.deletingPathExtension().lastPathComponent),
              detail: item.summary, value: "")
            action(item)
            Button("Show in Finder", systemImage: "folder") {
              NSWorkspace.shared.activateFileViewerSelecting([item.file])
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Show the file in Finder")
          }
        }
      }
    }
  }
}

struct Row: View {
  let title: String
  let detail: String
  let value: String

  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
        Text(detail).font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer()
      Text(value).monospacedDigit().foregroundStyle(.secondary)
    }
    .padding(.vertical, 4)
  }
}

struct UndoButtons: View {
  let model: Model

  var body: some View {
    if !model.undoable.isEmpty {
      Button("Put Last Cleanup Back") { Task { await model.undo() } }
      Button("Open Trash") {
        NSWorkspace.shared.open(model.engine.home.appendingPathComponent(".Trash"))
      }
      .help("Empty the Trash in the Finder to free the space")
    }
  }
}

/// The folders that zeroframe leaves alone, with a way to change the list.
struct KeptSection: View {
  let model: Model
  let folders: KeptFolders
  let purpose: KeepList.Purpose

  var body: some View {
    Section {
      ForEach(folders.paths.sorted(), id: \.self) { path in
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        HStack {
          Text(printable(folder.shortPath))
          Spacer()
          Button("Remove") { Task { await model.keep(folder, false, for: purpose) } }
        }
        .padding(.vertical, 4)
      }
      Button("Add Folder…", action: add)
    } header: {
      Text(purpose == .cleanup ? "Always kept" : "Always in Spotlight")
    } footer: {
      Text("Zeroframe never recommends these folders. Right-click a row above to add it.")
    }
  }

  private func add() {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.prompt = "Always Keep"
    guard panel.runModal() == .OK, let folder = panel.url else { return }
    Task { await model.keep(folder, true, for: purpose) }
  }
}

struct ActionBar<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    HStack { content }
      .padding(.horizontal, 20)
      .padding(.vertical, 12)
      .background(.bar)
      .overlay(alignment: .top) { Divider() }
  }
}
