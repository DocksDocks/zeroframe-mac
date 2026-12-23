import SwiftUI
import ZeroframeKit

extension DisplayMode {
  var sizeText: String { "\(width) × \(height)" }
  var rateText: String {
    "\(refreshRate.formatted(.number.precision(.fractionLength(0...2)))) Hz"
  }
  var pixelText: String { "\(pixelWidth) × \(pixelHeight)" }
}

extension DisplayController {
  /// Says why the gaming mode cannot turn on.
  var gamingHint: String {
    displays.contains { $0.isBuiltIn && $0.isOn }
      ? "Already at the lowest resolution" : "Choose a resolution first"
  }
}

/// All displays side by side, as on the desk. A click asks to turn one on or
/// off.
struct DeskPicture: View {
  let controller: DisplayController
  let height: CGFloat
  @State private var clicked: Display.ID?

  var body: some View {
    VStack(spacing: 12) {
      pictures
      if let display = controller.displays.first(where: { $0.id == clicked }),
        controller.canSwitch(display)
      {
        question(for: display)
      }
    }
    .animation(.smooth, value: controller.displays)
    .animation(.smooth, value: controller.gamingIsOn)
    .animation(.smooth(duration: 0.2), value: clicked)
    .onDisappear { clicked = nil }
  }

  /// A system dialog would close the panel of the menu bar.
  private func question(for display: Display) -> some View {
    HStack {
      Text("Turn \(display.name) \(display.isOn ? "off" : "on")?")
        .fontWeight(.semibold)
        .fixedSize(horizontal: false, vertical: true)
      Spacer()
      Button("No") { clicked = nil }.keyboardShortcut(.cancelAction)
      Button("Yes") {
        clicked = nil
        controller.switchDisplay(display)
      }
      .buttonStyle(.borderedProminent)
    }
    .padding(10)
    .background(.quaternary, in: .rect(cornerRadius: 10))
  }

  private var pictures: some View {
    HStack(alignment: .bottom, spacing: height * 0.18) {
      ForEach(controller.displays) { display in
        DisplayPicture(
          display: display,
          isGaming: controller.gamingIsOn && controller.gamingMode(of: display) != nil,
          height: height,
          action: controller.canSwitch(display) ? { clicked = display.id } : nil
        )
        .help(help(for: display))
      }
    }
    .frame(maxWidth: .infinity)
  }

  static let cannotTurnBuiltInOff =
    "This Mac cannot turn its built-in display on again reliably, so it always stays on."

  private func help(for display: Display) -> String {
    guard controller.settings.isOn else { return display.name }
    if display.isBuiltIn, !controller.canTurnBuiltInOff { return Self.cannotTurnBuiltInOff }
    guard controller.canSwitch(display) else { return "\(display.name): one display must stay on" }
    return "Turn \(display.name) \(display.isOn ? "off" : "on")"
  }
}

private struct DisplayPicture: View {
  let display: Display
  let isGaming: Bool
  let height: CGFloat
  /// Nil when a click must do nothing.
  let action: (() -> Void)?
  @State private var isHovered = false

  /// The built-in display is the smaller one on nearly every desk.
  private var screenHeight: CGFloat { height * (display.isBuiltIn ? 0.62 : 0.84) }
  private var screenWidth: CGFloat { screenHeight * min(display.mode?.ratio ?? 1.6, 2.4) }

  var body: some View {
    Button {
      action?()
    } label: {
      VStack(spacing: 0) {
        glass
          .frame(width: screenWidth, height: screenHeight)
          .overlay { label.padding(4) }
        foot
      }
      .contentShape(.rect)
    }
    .buttonStyle(DisplayButtonStyle())
    .disabled(action == nil)
    .pointerStyle(action == nil ? nil : .link)
    .onHover { isHovered = $0 }
    .animation(.easeOut(duration: 0.15), value: isHovered)
    .accessibilityLabel(display.name)
    .accessibilityValue(
      display.isOn
        ? [display.mode?.sizeText, display.mode?.rateText].compactMap(\.self).joined(
          separator: ", ")
        : "Off")
  }

  private var colors: [Color] {
    guard display.isOn else { return [Color.gray.opacity(0.18), Color.gray.opacity(0.1)] }
    return isGaming ? [.green, .teal] : [.blue, .indigo]
  }

  private var glass: some View {
    let shape = RoundedRectangle(cornerRadius: height * 0.06, style: .continuous)
    return
      shape
      .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
      .overlay { shape.strokeBorder(.primary.opacity(0.25), lineWidth: 1.5) }
      .shadow(color: colors[0].opacity(display.isOn ? 0.35 : 0), radius: height * 0.08, y: 2)
  }

  @ViewBuilder private var label: some View {
    if isHovered, action != nil {
      Label(display.isOn ? "Turn off" : "Turn on", systemImage: "power")
        .font(.system(size: max(10, height * 0.11), weight: .semibold))
        .foregroundStyle(display.isOn ? .white : .primary)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    } else if display.isOn, let mode = display.mode {
      VStack(spacing: 1) {
        if isGaming { Image(systemName: "gamecontroller.fill") }
        Text(mode.sizeText).fontWeight(.semibold)
        Text(mode.rateText).opacity(0.85)
      }
      .font(.system(size: max(9, height * 0.1)))
      .foregroundStyle(.white)
      .lineLimit(1)
      .minimumScaleFactor(0.6)
    } else {
      Label("Off", systemImage: "moon.fill")
        .font(.system(size: max(9, height * 0.1)))
        .foregroundStyle(.secondary)
    }
  }

  @ViewBuilder private var foot: some View {
    if display.isBuiltIn {
      Capsule().fill(.gray.opacity(0.6))
        .frame(width: screenWidth * 1.18, height: height * 0.045)
    } else {
      Rectangle().fill(.gray.opacity(0.45)).frame(width: height * 0.12, height: height * 0.11)
      Capsule().fill(.gray.opacity(0.6)).frame(width: height * 0.42, height: height * 0.04)
    }
  }
}

/// Shows a press. The standard styles would make the last display look off.
private struct DisplayButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.96 : 1)
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}

/// A switch that changes a display.
///
/// A display change in the middle of the animation leaves a switch without its
/// knob. So the change waits for the animation, and then the switch is new.
struct DisplaySwitch<Label: View>: View {
  let isOn: Bool
  let change: (Bool) -> Void
  @ViewBuilder let label: Label
  @State private var chosen: Bool?
  @State private var version = 0

  var body: some View {
    LabeledContent {
      Toggle(isOn: Binding(get: { chosen ?? isOn }, set: { choose($0) })) { label }
        .labelsHidden()
        .toggleStyle(.switch)
        .controlSize(.mini)
        .id(version)
    } label: {
      label
    }
  }

  private func choose(_ isOn: Bool) {
    guard chosen == nil else { return }
    chosen = isOn
    Task {
      try? await Task.sleep(for: .milliseconds(350))
      change(isOn)
      chosen = nil
      version += 1
    }
  }
}

/// Asks if the new picture is good. Without an answer, the former one returns.
struct TrialBanner: View {
  let display: DisplayController

  var body: some View {
    if let trial = display.trial {
      VStack(alignment: .leading, spacing: 8) {
        Text("Keep \(trial.mode.pixelText) at \(trial.mode.rateText)?").font(.headline)
        TimelineView(.periodic(from: .now, by: 1)) { context in
          let left = max(0, Int(trial.deadline.timeIntervalSince(context.date).rounded(.up)))
          Text("The former resolution returns in \(left) seconds.")
            .foregroundStyle(.secondary).monospacedDigit()
        }
        HStack {
          Button("Go Back") { display.endTrial(keeping: false) }
            .keyboardShortcut(.cancelAction)
          Button("Keep") { display.endTrial(keeping: true) }
            .buttonStyle(.borderedProminent)
        }
      }
      .padding(12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(.yellow.opacity(0.16), in: .rect(cornerRadius: 10))
      .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.yellow.opacity(0.5)) }
    }
  }
}

struct ProblemText: View {
  let display: DisplayController

  var body: some View {
    if let problem = display.problem {
      Label(problem, systemImage: "exclamationmark.triangle.fill")
        .symbolRenderingMode(.multicolor)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// The resolution and the refresh rate of one display.
struct ModePickers: View {
  let controller: DisplayController
  let display: Display

  var body: some View {
    let modes = controller.modes(of: display)
    if let current = display.mode {
      Picker("Resolution", selection: size(current)) {
        ForEach(DisplayModes.sizes(in: modes), id: \.self) { mode in
          Text(mode.sizeText + (looksCoarse(mode, modes) ? " (low resolution)" : "")).tag(mode)
        }
      }
      Picker("Refresh rate", selection: rate(current)) {
        ForEach(DisplayModes.rates(for: current, in: modes), id: \.self) { mode in
          Text(mode.rateText).tag(mode)
        }
      }
    }
  }

  /// On most external displays, one pixel for each point is the normal case.
  private func looksCoarse(_ mode: DisplayMode, _ modes: [DisplayMode]) -> Bool {
    !mode.isSharp
      && (display.isBuiltIn
        || modes.contains { $0.isSharp && ($0.width, $0.height) == (mode.width, mode.height) })
  }

  private func size(_ current: DisplayMode) -> Binding<DisplayMode> {
    let sizes = DisplayModes.sizes(in: controller.modes(of: display))
    return Binding(
      get: { sizes.first { $0.hasSize(of: current) } ?? current },
      set: { controller.tryMode($0, on: display) })
  }

  private func rate(_ current: DisplayMode) -> Binding<DisplayMode> {
    Binding(get: { current }, set: { controller.tryMode($0, on: display) })
  }
}

/// The resolution of one display while the gaming mode is on.
struct GamingPicker: View {
  let controller: DisplayController
  let display: Display

  var body: some View {
    let everyday = controller.everydayMode(of: display)
    let modes = everyday.map { DisplayModes.gaming(for: $0, in: controller.modes(of: display)) }
    Picker(display.name, selection: selection) {
      Text("No change").tag(DisplayMode?.none)
      ForEach(modes ?? [], id: \.self) { mode in
        Text(text(mode, everyday)).tag(DisplayMode?.some(mode))
      }
    }
  }

  private func text(_ mode: DisplayMode, _ everyday: DisplayMode?) -> String {
    let share = Double(mode.pixels) / Double(everyday?.pixels ?? mode.pixels)
    return
      "\(mode.pixelText), \(share.formatted(.percent.precision(.fractionLength(0)))) of the pixels"
  }

  private var selection: Binding<DisplayMode?> {
    Binding(
      get: { controller.gamingMode(of: display) },
      set: { controller.setGamingMode($0, of: display) })
  }
}
