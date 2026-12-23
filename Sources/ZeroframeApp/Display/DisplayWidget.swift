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
      DisplaySwitch(
        isOn: display.settings.turnsOffBuiltIn, change: display.setTurnsOffBuiltIn
      ) {
        Text("Turn off built-in with external").frame(maxWidth: .infinity, alignment: .leading)
      }
      .disabled(!display.canTurnBuiltInOff)
      ForEach(display.displays.filter(\.isOn), content: pickers)
      Divider()
      Button("Quit Zeroframe") { NSApp.terminate(nil) }
        .buttonStyle(.borderless)
        .help("Every display comes back. Zeroframe Display starts again at the next login.")
    }
    .padding(16)
    .frame(width: 300)
    .onAppear { display.refresh() }
  }

  /// The most used control, so it is the largest.
  @ViewBuilder private var gamingButton: some View {
    let isOn = display.gamingIsOn
    let plan = display.gamingPlan.values.sorted { $0.pixels < $1.pixels }
    Button {
      if plan.isEmpty { openMainWindow() } else { display.setGaming(!isOn) }
    } label: {
      HStack(spacing: 10) {
        Image(systemName: "gamecontroller.fill").font(.title3)
        VStack(alignment: .leading, spacing: 1) {
          Text("Gaming mode").fontWeight(.semibold)
          Text(
            plan.isEmpty
              ? display.gamingHint : plan.map(\.pixelText).joined(separator: ", ")
          )
          .font(.caption).opacity(0.85)
        }
        Spacer()
        if !plan.isEmpty { Text(isOn ? "On" : "Off").fontWeight(.semibold) }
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

  private func pickers(_ shown: Display) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(shown.name).font(.subheadline.weight(.semibold))
      HStack { ModePickers(controller: display, display: shown).labelsHidden() }
    }
    .disabled(display.gamingIsOn)
  }
}
