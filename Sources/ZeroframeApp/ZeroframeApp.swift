import SwiftUI
import ZeroframeKit

@main
struct ZeroframeApp: App {
  static let mainWindow = "main"

  @NSApplicationDelegateAdaptor private var delegate: AppDelegate
  @State private var model = Model()
  @State private var page: Page = .overview

  var body: some Scene {
    Window("Zeroframe", id: Self.mainWindow) {
      MainView(
        model: model, display: delegate.display, loginStart: delegate.loginStart, page: $page
      )
      .frame(minWidth: 780, minHeight: 520)
      .task { if model.findings == nil { await model.scan() } }
      .onAppear { NSApp.setActivationPolicy(.regular) }
      .onDisappear {
        if delegate.display.settings.isOn { NSApp.setActivationPolicy(.accessory) }
      }
    }
    .defaultSize(width: 920, height: 680)
    .defaultLaunchBehavior(AppDelegate.startsInBackground ? .suppressed : .presented)
    .restorationBehavior(.disabled)
    .commands {
      CommandGroup(after: .toolbar) {
        Button("Check Again") { Task { await model.scan() } }
          .keyboardShortcut("r")
          .disabled(model.isScanning || model.isWorking)
      }
    }

    MenuBarExtra(isInserted: .constant(delegate.display.settings.isOn)) {
      DisplayWidget(display: delegate.display) {
        page = .display
        delegate.openMainWindow?()
      }
    } label: {
      DisplayIcon(delegate: delegate)
    }
    .menuBarExtraStyle(.window)
  }
}

enum Page: String, CaseIterable, Identifiable {
  case overview = "Overview"
  case cleanup = "Cleanup"
  case projects = "Projects"
  case spotlight = "Spotlight"
  case startup = "Startup"
  case system = "System"
  case display = "Display"

  var id: Self { self }

  var icon: String {
    switch self {
    case .overview: "sparkles"
    case .cleanup: "trash"
    case .projects: "hammer"
    case .spotlight: "magnifyingglass"
    case .startup: "power"
    case .system: "gearshape"
    case .display: "display.2"
    }
  }
}

struct MainView: View {
  @Bindable var model: Model
  let display: DisplayController
  let loginStart: LoginStart
  @Binding var page: Page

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
        case .system: SystemPage(settings: SystemSettings(home: model.engine.home))
        case .display: DisplayPage(display: display, loginStart: loginStart)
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
    case .overview, .projects, .system, .display: 0
    case .cleanup: model.recommended.count
    case .spotlight: model.suggested.count
    case .startup: model.startupToReview.count
    }
  }
}
