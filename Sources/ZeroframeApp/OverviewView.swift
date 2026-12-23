import SwiftUI
import ZeroframeKit

struct OverviewView: View {
  let model: Model
  @Binding var page: Page

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        header
        spotlightCard
        cleanupCard
        projectsCard
        startupCard
      }
      .padding(24)
      .frame(maxWidth: 760, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
  }

  private var canExclude: Bool { model.engine.exclusions != nil && !model.suggested.isEmpty }
  private var canClean: Bool { !model.recommended.isEmpty }

  private var oldProjects: [Project] { model.projects(unusedForDays: UnusedAge.month.days) }

  private var header: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center) {
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(.largeTitle.bold())
          Text(subtitle).foregroundStyle(.secondary)
        }
        Spacer()
        if model.isWorking { ProgressView().controlSize(.small) }
        if canExclude && canClean {
          Button("Apply Both") { Task { await model.applyRecommendations() } }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.isWorking)
            .help("Exclude the folders from Spotlight and move the caches to the Trash")
        }
      }
      if let disk = model.disk {
        VStack(alignment: .leading, spacing: 4) {
          ProgressView(value: Double(disk.total - disk.free), total: Double(disk.total))
            .accessibilityLabel("Used disk space")
          Text("\(disk.free.bytes) free of \(disk.total.bytes)")
            .font(.callout).foregroundStyle(.secondary)
        }
      }
    }
    .padding(.bottom, 4)
  }

  private var title: String {
    if model.isScanning { return "Checking this Mac…" }
    let count = [canExclude, canClean, !oldProjects.isEmpty].count(where: \.self)
    return switch count {
    case 0: "This Mac looks good"
    case 1: "1 recommendation"
    default: "\(count) recommendations"
    }
  }

  private var subtitle: String {
    model.isScanning
      ? "The first Spotlight count can take 20 seconds."
      : "Nothing changes until you select a button, and you can undo each change."
  }

  private var spotlightCard: some View {
    let folders = model.suggested
    let items = folders.reduce(0) { $0 + $1.items }
    return Card(
      icon: "magnifyingglass", tint: .blue, isChecking: model.indexed == nil,
      title: folders.isEmpty
        ? "No developer folder fills the Spotlight index"
        : "\(items.formatted()) files in developer folders fill the Spotlight index",
      detail: folders.isEmpty
        ? (model.checksPersonalFolders
          ? "Spotlight has no extra work on this Mac."
          : "Do you keep code projects in Documents or Desktop? Zeroframe can check these folders "
            + "too. macOS asks for permission first.")
        : "Exclude \(folders.map(\.shortPath).formatted(.list(type: .and))). "
          + "Spotlight then has less work. Search for apps and documents keeps working, "
          + "but files in these folders no longer appear."
    ) {
      if canExclude {
        Button(folders.count == 1 ? "Exclude 1 Folder" : "Exclude \(folders.count) Folders") {
          Task { await model.exclude(folders.map(\.url)) }
        }
      }
      if !folders.isEmpty {
        Button("Choose…") { page = .spotlight }
      } else if !model.checksPersonalFolders {
        Button("Check Documents and Desktop") { Task { await model.checkPersonalFolders() } }
      }
    }
    .disabled(model.isWorking)
  }

  private var cleanupCard: some View {
    let bytes = model.recommended.reduce(0) { $0 + $1.bytes }
    let blocked = (model.findings ?? []).filter { $0.refusal != nil }.map(\.item.name)
    return Card(
      icon: "trash", tint: .green, isChecking: model.findings == nil,
      title: canClean ? "\(bytes.bytes) of caches can go" : "No large cache to clean",
      detail: [
        canClean
          ? "Move \(model.recommended.map(\.item.name).formatted(.list(type: .and))) to the Trash. "
            + "The apps build or download these files again."
          : "",
        blocked.isEmpty ? "" : "In use now: \(blocked.formatted(.list(type: .and))).",
      ].filter { !$0.isEmpty }.joined(separator: " ")
    ) {
      if canClean {
        Button("Move to Trash") { Task { await model.clean(model.recommended.map(\.item)) } }
      }
      if model.findings?.isEmpty == false { Button("Choose…") { page = .cleanup } }
    }
    .disabled(model.isWorking)
  }

  private var projectsCard: some View {
    let unused = oldProjects
    let bytes = unused.reduce(0) { $0 + $1.bytes }
    return Card(
      icon: "hammer", tint: .purple, isChecking: model.projects == nil,
      title: unused.isEmpty
        ? "No build folder of an old project"
        : "\(bytes.bytes) of build folders in \(unused.count) old projects",
      detail: unused.isEmpty
        ? ""
        : "You did not change these projects for a month. Their tools can build or download "
          + "these folders again. Your own files stay."
    ) {
      if !unused.isEmpty {
        Button("Choose…") {
          model.selectedProjects = Set(unused.map(\.url))
          page = .projects
        }
      }
    }
  }

  private var startupCard: some View {
    let count = model.startupToReview.count
    return Card(
      icon: "power", tint: .orange, isChecking: model.startup == nil,
      title: count == 0
        ? "No startup item needs a look"
        : "\(count) startup \(count == 1 ? "item needs" : "items need") a look",
      detail: count == 0
        ? ""
        : "These programs start by themselves, and their developer is not clear. "
          + "Most of them are harmless. You decide."
    ) {
      if count > 0 { Button("Review") { page = .startup } }
    }
  }
}

private struct Card<Actions: View>: View {
  let icon: String
  let tint: Color
  let isChecking: Bool
  let title: String
  let detail: String
  @ViewBuilder let actions: Actions

  var body: some View {
    HStack(alignment: .top, spacing: 16) {
      Image(systemName: icon)
        .font(.title2)
        .foregroundStyle(.white)
        .frame(width: 44, height: 44)
        .background(tint.gradient, in: .rect(cornerRadius: 10))
        .accessibilityHidden(true)
      if isChecking {
        HStack {
          ProgressView().controlSize(.small)
          Text("Checking…").foregroundStyle(.secondary)
        }
        .frame(minHeight: 44)
      } else {
        VStack(alignment: .leading, spacing: 6) {
          Text(title).font(.headline)
          if !detail.isEmpty {
            Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }
          HStack { actions }.padding(.top, 4)
        }
        .frame(minHeight: 44)
      }
      Spacer(minLength: 0)
    }
    .padding(16)
    .background(.background.secondary, in: .rect(cornerRadius: 12))
    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator) }
  }
}
