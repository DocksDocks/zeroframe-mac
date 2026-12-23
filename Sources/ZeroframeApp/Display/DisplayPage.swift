import SwiftUI
import ZeroframeKit

struct DisplayPage: View {
  let display: DisplayController
  let loginStart: LoginStart
  @State private var loginIsBlocked = false
  @State private var loginProblem: String?

  private var isOn: Bool { display.settings.isOn }

  var body: some View {
    Form {
      Section {
        VStack(spacing: 10) {
          DeskPicture(controller: display, height: 130)
          if isOn {
            Text("Click a display to turn it on or off.").font(.caption).foregroundStyle(.secondary)
          }
        }
        .padding(.vertical, 12)
        TrialBanner(display: display)
        ProblemText(display: display)
        DisplaySwitch(isOn: isOn, change: turn) {
          Text("Zeroframe Display")
          Text("Shows the controls in the menu bar and starts at login. No password needed.")
        }
        .disabled(!display.isSupported)
        if !display.isSupported {
          Text("This Mac or macOS version does not support it.").foregroundStyle(.secondary)
        }
        if isOn, loginIsBlocked {
          LabeledContent("macOS must allow the start at login.") {
            Button("Open Login Items") { loginStart.openSettings() }
          }
        }
        if let loginProblem {
          Text("The start at login did not change: \(loginProblem)").foregroundStyle(.red)
        }
      }
      if isOn {
        builtInSection
        ForEach(display.displays.filter { !$0.isBuiltIn }, content: externalSection)
        gamingSection
      }
    }
    .formStyle(.grouped)
    .onAppear {
      display.refresh()
      loginIsBlocked = loginStart.isBlocked
    }
  }

  private func turn(_ isOn: Bool) {
    display.setIsOn(isOn)
    loginProblem = nil
    do { try loginStart.set(isOn) } catch { loginProblem = error.localizedDescription }
    loginIsBlocked = loginStart.isBlocked
  }

  @ViewBuilder private var builtInSection: some View {
    if let builtIn = display.displays.first(where: \.isBuiltIn) {
      Section(builtIn.name) {
        DisplaySwitch(
          isOn: display.settings.turnsOffBuiltIn, change: display.setTurnsOffBuiltIn
        ) {
          Text("Turn off while an external display is connected")
          Text(
            display.canTurnBuiltInOff
              ? "It comes back when you unplug the display, lock the Mac, or let it sleep."
              : DeskPicture.cannotTurnBuiltInOff)
        }
        .disabled(!display.canTurnBuiltInOff)
        if builtIn.isOn {
          ModePickers(controller: display, display: builtIn).disabled(display.gamingIsOn)
        }
      }
    }
  }

  private func externalSection(_ external: Display) -> some View {
    Section(external.name) {
      DisplaySwitch(isOn: external.isOn) {
        display.turnExternal(external.id, on: $0)
      } label: {
        Text("On")
      }
      .disabled(!display.canSwitch(external))
      if external.isOn {
        ModePickers(controller: display, display: external).disabled(display.gamingIsOn)
      }
    }
  }

  private var gamingSection: some View {
    Section {
      DisplaySwitch(isOn: display.gamingIsOn, change: display.setGaming) {
        Text("Gaming mode")
        Text(
          display.gamingPlan.isEmpty
            ? display.gamingHint
            : "Games draw fewer pixels, so they can draw more frames.")
      }
      .disabled(display.gamingPlan.isEmpty)
      Toggle(
        isOn: Binding(
          get: { display.settings.followsGames }, set: { display.setFollowsGames($0) })
      ) {
        Text("Turn on while a game runs")
        Text("Works after you kept the gaming resolution once.")
      }
      ForEach(display.displays) { GamingPicker(controller: display, display: $0) }
    } header: {
      Text("Gaming")
    } footer: {
      Text(
        "The frame rate rises only in games that use the resolution of the display. The former "
          + "resolution returns when the gaming mode or Zeroframe ends.")
    }
  }
}
