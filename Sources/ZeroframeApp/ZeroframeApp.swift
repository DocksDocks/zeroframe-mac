import SwiftUI

@main
struct ZeroframeApp: App {
  @State private var model = Model()

  var body: some Scene {
    Window("Zeroframe", id: "main") {
      MainView(model: model)
        .frame(minWidth: 780, minHeight: 520)
        .task { await model.scan() }
    }
    .defaultSize(width: 920, height: 640)
    .commands {
      CommandGroup(after: .toolbar) {
        Button("Check Again") { Task { await model.scan() } }
          .keyboardShortcut("r")
          .disabled(model.isScanning || model.isWorking)
      }
    }
  }
}

enum Page: String, CaseIterable, Identifiable {
  case overview = "Overview"
  case cleanup = "Cleanup"
  case projects = "Projects"
  case spotlight = "Spotlight"
  case startup = "Startup"

  var id: Self { self }

  var icon: String {
    switch self {
    case .overview: "sparkles"
    case .cleanup: "trash"
    case .projects: "hammer"
    case .spotlight: "magnifyingglass"
    case .startup: "power"
    }
  }
}

struct MainView: View {
  @Bindable var model: Model
  @State var page: Page = .overview

  var body: some View {
    NavigationSplitView {
      List(Page.allCases, selection: Binding($page)) { page in
        Label(page.rawValue, systemImage: page.icon).badge(badge(for: page))
      }
      .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
    } detail: {
      Group {
        switch page {
        case .overview: OverviewView(model: model, page: $page)
        case .cleanup: CleanupView(model: model)
        case .projects: ProjectsView(model: model)
        case .spotlight: SpotlightView(model: model)
        case .startup: StartupView(model: model)
        }
      }
      .navigationTitle(page.rawValue)
      .safeAreaInset(edge: .bottom, spacing: 0) { noticeBar }
      .toolbar {
        Button("Check Again", systemImage: "arrow.clockwise") { Task { await model.scan() } }
          .disabled(model.isScanning || model.isWorking)
          .help("Check this Mac again")
      }
    }
  }

  @ViewBuilder private var noticeBar: some View {
    if let notice = model.notice {
      HStack(alignment: .firstTextBaseline) {
        Image(
          systemName: notice.isProblem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
        )
        .foregroundStyle(notice.isProblem ? .orange : .green)
        .accessibilityHidden(true)
        Text(notice.text).textSelection(.enabled)
        Spacer()
        Button("Dismiss", systemImage: "xmark") { model.notice = nil }
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 12)
      .background(.bar)
      .overlay(alignment: .top) { Divider() }
    }
  }

  private func badge(for page: Page) -> Int {
    switch page {
    case .overview, .projects: 0
    case .cleanup: model.recommended.count
    case .spotlight: model.suggested.count
    case .startup: model.startupToReview.count
    }
  }
}
