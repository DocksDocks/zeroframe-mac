import SwiftUI
import ZeroframeKit

struct DisplayIcon: View {
  let delegate: AppDelegate
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    Image(systemName: delegate.display.gamingIsOn ? "gamecontroller.fill" : "display.2")
      .accessibilityLabel("Zeroframe Display")
      .onAppear {
        delegate.openMainWindow = {
          openWindow(id: ZeroframeApp.mainWindow)
          NSApp.activate()
        }
      }
  }
}

/// The panel below the menu bar icon.
struct DisplayWidget: View {
  let display: DisplayController
  let openMainWindow: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Zeroframe Display").font(.headline)
        Spacer()
        Button("Open Zeroframe", systemImage: "macwindow", action: openMainWindow)
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
          .help("Open Zeroframe")
      }
      DeskPicture(controller: display, height: 84)
      TrialBanner(display: display)
      ProblemText(display: display)
      gamingButton
      Divider()
      Toggle("Turn off built-in with external", isOn: turnsOff)
      ForEach(display.displays.filter { $0.isOn && !$0.isBuiltIn }, content: rates)
      Divider()
      Button("Quit Zeroframe") { NSApp.terminate(nil) }
        .buttonStyle(.borderless)
        .help("Every display comes back. Zeroframe Display starts again at the next login.")
    }
    .toggleStyle(WideSwitch())
    .padding(16)
    .frame(width: 300)
    .onAppear { display.refresh() }
  }

  private var turnsOff: Binding<Bool> {
    Binding(
      get: { display.settings.turnsOffBuiltIn }, set: { display.setTurnsOffBuiltIn($0) })
  }

  /// The most used control, so it is the largest.
  @ViewBuilder private var gamingButton: some View {
    let isOn = display.gamingIsOn
    Button {
      if display.canGame { display.setGaming(!isOn) } else { openMainWindow() }
    } label: {
      HStack(spacing: 10) {
        Image(systemName: "gamecontroller.fill").font(.title3)
        VStack(alignment: .leading, spacing: 1) {
          Text("Gaming mode").fontWeight(.semibold)
          Text(gamingText).font(.caption).opacity(0.85)
        }
        Spacer()
        if display.canGame { Text(isOn ? "On" : "Off").fontWeight(.semibold) }
      }
      .padding(10)
      .foregroundStyle(isOn ? .white : .primary)
      .background(isOn ? AnyShapeStyle(.green.gradient) : AnyShapeStyle(.quaternary), in: shape)
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .accessibilityValue(isOn ? "On" : "Off")
  }

  private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }

  private var gamingText: String {
    let modes = display.displays.filter(\.isOn).compactMap(display.gamingMode)
    guard !modes.isEmpty else { return "Choose a resolution first" }
    return modes.map(\.pixelText).joined(separator: ", ")
  }

  private func rates(_ external: Display) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(external.name).font(.subheadline.weight(.semibold))
      HStack { ModePickers(controller: display, display: external).labelsHidden() }
    }
    .disabled(display.gamingIsOn)
  }
}

/// A switch at the right edge, as in Control Center.
private struct WideSwitch: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack {
      configuration.label
      Spacer()
      Toggle("", isOn: configuration.$isOn)
        .toggleStyle(.switch)
        .controlSize(.small)
        .labelsHidden()
    }
    .accessibilityElement(children: .combine)
  }
}
