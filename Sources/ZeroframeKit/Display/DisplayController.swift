import AppKit
import Observation
import os

/// Runs Zeroframe Display: it watches the displays and applies the settings.
@MainActor @Observable
public final class DisplayController {
  /// A new resolution that goes back unless the user keeps it.
  public struct Trial: Equatable, Sendable {
    public let display: Display.ID
    public let mode: DisplayMode
    public let deadline: Date
    let former: DisplayMode?
    let isForGames: Bool
  }

  /// Time to read the picture and find the button.
  public static let trialSeconds: TimeInterval = 15

  public private(set) var settings: DisplaySettings
  public private(set) var displays: [Display] = []
  public private(set) var gamingIsOn = false
  public private(set) var trial: Trial?
  public private(set) var problem: String?
  /// False when this Mac cannot turn its built-in display off.
  public var isSupported: Bool { system != nil }
  public var canTurnBuiltInOff: Bool { system?.canTurnBuiltInOff ?? false }

  private let system: DisplaySystem?
  private let file: DisplaySettingsFile
  private var isRunning = false
  /// Displays that this app turned off.
  private var turnedOff: Set<Display.ID> = []
  /// Displays that were on a cable since they appeared. A monitor that sleeps
  /// can hide its cable.
  private var cabled: Set<Display.ID> = []
  private var names: [String: String] = [:]
  /// Displays that already have the mode that they need.
  private var arranged: Set<Display.ID> = []
  /// The modes from before the gaming mode.
  private var everydayModes: [Display.ID: DisplayMode] = [:]
  /// The modes from before a display turned on or off.
  private var formerModes: [Display.ID: DisplayMode] = [:]
  @ObservationIgnored private var modeCache: [Display.ID: [DisplayMode]] = [:]
  private var gameWasRunning = false
  private var failures = 0
  /// Changes without a quiet check between them.
  private var changesInARow = 0
  private var nextCheck: Task<Void, Never>?
  private var trialEnd: Task<Void, Never>?
  private var events: SystemEvents?

  public init(home: URL, system: DisplaySystem? = .macOS) {
    self.system = system
    file = DisplaySettingsFile(home: home)
    settings = file.read()
  }

  // MARK: Running

  public func start() {
    guard !isRunning, system != nil else { return }
    isRunning = true
    events = SystemEvents(controller: self)
    evaluate()
    gamesChanged()
  }

  /// Brings back every display that this app turned off.
  public func stop() {
    guard isRunning else { return }
    isRunning = false
    nextCheck?.cancel()
    trialEnd?.cancel()
    trial = nil
    events?.stop()
    events = nil
    setGaming(false)
    for id in turnedOff { attempt { try turn(id, on: true, $0) } }
    turnedOff = []
    restoreBuiltIn()
    arranged = []
    formerModes = [:]
    refresh()
  }

  /// Turns the built-in display on at once. macOS refuses that later, when no
  /// other display shows a picture.
  func restoreBuiltIn() {
    attempt { system in
      try requireNoRival(system)
      try turnBuiltInOn(system)
    }
  }

  /// Two apps that turn the same display on and off would never stop.
  private func requireNoRival(_ system: DisplaySystem) throws {
    if let rival = system.rival() {
      throw DisplayError(text: "\(rival) also controls displays. Quit it first.")
    }
  }

  private func turnBuiltInOn(_ system: DisplaySystem) throws {
    guard let builtIn = try system.displays().first(where: \.isBuiltIn), !builtIn.isOn else {
      return
    }
    try turn(builtIn.id, on: true, system)
  }

  /// macOS remembers one mode for each combination of displays. So this change
  /// can also change the mode of every other display.
  private func turn(_ id: Display.ID, on: Bool, _ system: DisplaySystem) throws {
    let before = try system.displays().filter { $0.isOn && $0.isReal }
    try system.turn(id, on)
    for display in before {
      formerModes[display.id] = formerModes[display.id] ?? lastingMode(of: display)
    }
    arranged = []
    if on { turnedOff.remove(id) } else { turnedOff.insert(id) }
    log.log("Turned display \(id) \(on ? "on" : "off", privacy: .public).")
  }

  /// The mode of a display without the gaming mode and without a trial.
  private func lastingMode(of display: Display) -> DisplayMode? {
    if let trial, trial.display == display.id, !trial.isForGames { return trial.former }
    return everydayMode(of: display)
  }

  /// A display came or went, so macOS chose the modes again.
  func displaysChanged(_ id: Display.ID) {
    arranged = []
    modeCache[id] = nil
    evaluateSoon()
  }

  /// Waits until macOS finished a change, and combines several events.
  func evaluateSoon(after delay: Duration = .milliseconds(750)) {
    guard isRunning else { return }
    nextCheck?.cancel()
    nextCheck = Task { [weak self] in
      try? await Task.sleep(for: delay, tolerance: delay / 4)
      if !Task.isCancelled { self?.evaluate() }
    }
  }

  func evaluate() {
    guard isRunning, let system else { return }
    settings = file.read()
    var didChange = false
    do {
      try requireNoRival(system)
      let found = try readDisplays(system)
      didChange = try applyPolicy(found, system)
      problem = reasonToStayOn(found)
      failures = 0
    } catch {
      report(error)
      failures += 1
    }
    refresh()
    // The modes are only final when macOS finished the change. A change that
    // never takes effect must not repeat without end.
    changesInARow = didChange ? changesInARow + 1 : 0
    let quickRepeats = 5
    if didChange, changesInARow <= quickRepeats { return evaluateSoon() }
    arrange()
    if let pause { evaluateSoon(after: pause) } else { nextCheck?.cancel() }
  }

  /// macOS reports nearly every change. The next check catches the rest and
  /// repeats one failed change soon, because the lock screen refuses changes for
  /// a moment. Nothing can go wrong while only the built-in display is there.
  private var pause: Duration? {
    if failures == 1 { return .seconds(2) }
    if displays.contains(where: { $0.isBuiltIn && !$0.isOn }) { return .seconds(15) }
    return displays.count > 1 || failures > 0 ? .seconds(60) : nil
  }

  private func readDisplays(_ system: DisplaySystem) throws -> [Display] {
    let found = try system.displays()
    cabled.formIntersection(found.filter(\.isOnline).map(\.id))
    cabled.formUnion(found.filter(\.hasCable).map(\.id))
    return found
  }

  /// Explains why the built-in display stays on although the user turned the
  /// option on.
  private func reasonToStayOn(_ found: [Display]) -> String? {
    guard settings.turnsOffBuiltIn else { return nil }
    if events?.reportsSleep == false {
      return "macOS does not report sleep, so the built-in display stays on."
    }
    let external = found.filter { !$0.isBuiltIn && $0.isReal && $0.isOn }
    guard !external.isEmpty, !external.contains(where: { cabled.contains($0.id) }) else {
      return nil
    }
    return "No external display is on a cable, so the built-in display stays on."
  }

  /// Returns true after a change.
  private func applyPolicy(_ found: [Display], _ system: DisplaySystem) throws -> Bool {
    guard let builtIn = found.first(where: \.isBuiltIn) else { return false }
    let external = found.filter { cabled.contains($0.id) }
    let managed = found.filter { $0.isOnline && !turnedOff.contains($0.id) }
    let state = DisplayState(
      builtInIsAttached: true, builtInIsOn: builtIn.isOn,
      externalIsOn: external.contains(where: \.isOn),
      externalIsConnected: external.contains(where: \.isOnline),
      displaysSleep: !managed.isEmpty && managed.allSatisfy(\.sleeps),
      lidIsClosed: system.lidIsClosed(), sessionIsActive: system.sessionIsActive())
    let turnsOff =
      settings.turnsOffBuiltIn && events?.reportsSleep != false && system.canTurnBuiltInOff
    switch DisplayPolicy.action(for: state, turnsOffBuiltIn: turnsOff) {
    case .turnBuiltInOn: try turnBuiltInOn(system)
    case .turnBuiltInOff: try turnOff(builtIn.id, system)
    case nil: return false
    }
    return true
  }

  private func turnOff(_ id: Display.ID, _ system: DisplaySystem) throws {
    let others = try readDisplays(system).filter {
      $0.isOn && $0.id != id && ($0.isBuiltIn || cabled.contains($0.id))
    }
    guard !others.isEmpty else { throw DisplayError(text: "One display must stay on.") }
    try turn(id, on: false, system)
  }

  /// Reads the displays again for the window. It changes nothing.
  public func refresh() {
    guard let found = try? system?.displays() else { return }
    for display in found where !display.name.isEmpty { names[display.key] = display.name }
    turnedOff.formIntersection(found.map(\.id))
    displays =
      found
      .filter { $0.isReal && ($0.isBuiltIn || $0.isOnline || turnedOff.contains($0.id)) }
      .map { display in
        var display = display
        display.name =
          names[display.key] ?? (display.isBuiltIn ? "Built-in Display" : "External Display")
        return display
      }
      .sorted { ($0.isBuiltIn ? 1 : 0, $0.name) < ($1.isBuiltIn ? 1 : 0, $1.name) }
  }

  private func attempt(_ work: (DisplaySystem) throws -> Void) {
    guard let system else { return }
    do { try work(system) } catch { report(error) }
  }

  private func report(_ error: any Error) {
    let text = printable(error.localizedDescription)
    if problem != text { log.error("\(text, privacy: .public)") }
    problem = text
  }

  private func save(_ change: (inout DisplaySettings) -> Void) {
    settings = file.read()
    change(&settings)
    do { try file.write(settings) } catch {
      problem = "The settings were not saved: \(printable(error.localizedDescription))"
    }
  }

  // MARK: What the user changes

  public func setIsOn(_ isOn: Bool) {
    save { $0.isOn = isOn }
    if isOn { start() } else { stop() }
  }

  /// Turns the built-in display on from another program, for example over the
  /// network, and tells the app to leave it on.
  public func rescue() {
    save { $0.turnsOffBuiltIn = false }
    DistributedNotificationCenter.default().postNotificationName(
      DisplaySettingsFile.didChange, object: nil, deliverImmediately: true)
    restoreBuiltIn()
    refresh()
  }

  public func setTurnsOffBuiltIn(_ turnsOff: Bool) {
    save { $0.turnsOffBuiltIn = turnsOff }
    evaluate()
  }

  public func turnExternal(_ id: Display.ID, on: Bool) {
    attempt { system in
      if on { try turn(id, on: true, system) } else { try turnOff(id, system) }
    }
    refresh()
    evaluateSoon()
  }

  /// False for the last display that is on.
  public func canSwitch(_ display: Display) -> Bool {
    guard settings.isOn else { return false }
    guard display.isOn else { return true }
    return displays.count(where: \.isOn) > 1 && (!display.isBuiltIn || canTurnBuiltInOff)
  }

  /// Turns a display on or off. For the built-in display, this is the same
  /// choice as `setTurnsOffBuiltIn`, so that no rule works against the user.
  public func switchDisplay(_ display: Display) {
    guard canSwitch(display) else { return }
    if display.isBuiltIn {
      setTurnsOffBuiltIn(display.isOn)
    } else {
      turnExternal(display.id, on: !display.isOn)
    }
  }

  public func modes(of display: Display) -> [DisplayMode] {
    if let modes = modeCache[display.id] { return modes }
    let modes = system?.modes(display.id) ?? []
    modeCache[display.id] = modes
    return modes
  }

  /// Shows a mode and puts the former one back unless the user keeps it.
  public func tryMode(_ mode: DisplayMode, on display: Display) {
    if trial != nil { endTrial(keeping: false) }
    beginTrial(mode, on: display, isForGames: false)
  }

  private func beginTrial(_ mode: DisplayMode, on display: Display, isForGames: Bool) {
    let former = display.mode
    guard former?.matches(mode) != true else { return }
    attempt { system in
      try system.setMode(display.id, mode)
      trial = Trial(
        display: display.id, mode: mode, deadline: Date() + Self.trialSeconds, former: former,
        isForGames: isForGames)
      trialEnd = Task { [weak self] in
        try? await Task.sleep(for: .seconds(Self.trialSeconds))
        if !Task.isCancelled { self?.endTrial(keeping: false) }
      }
    }
    refresh()
  }

  public func endTrial(keeping isKept: Bool) {
    guard let trial else { return }
    trialEnd?.cancel()
    self.trial = nil
    guard let display = displays.first(where: { $0.id == trial.display }) else { return }
    if isKept {
      save { settings in
        settings.provenModes[display.key, default: []].insert(trial.mode)
        if !trial.isForGames { settings.modes[display.key] = trial.mode }
      }
      arrange()
    } else if trial.isForGames {
      setGaming(false)
    } else if let former = trial.former {
      attempt { try $0.setMode(display.id, former) }
    }
    refresh()
  }

  // MARK: Gaming

  public func gamingMode(of display: Display) -> DisplayMode? { settings.gamingModes[display.key] }

  /// The mode that the display has while the gaming mode is off.
  public func everydayMode(of display: Display) -> DisplayMode? {
    everydayModes[display.id] ?? display.mode
  }

  public func setGamingMode(_ mode: DisplayMode?, of display: Display) {
    let wasOn = gamingIsOn
    setGaming(false)
    save { $0.gamingModes[display.key] = mode }
    if wasOn { setGaming(true) }
  }

  public func setFollowsGames(_ follows: Bool) {
    save { $0.followsGames = follows }
    gameWasRunning = false
    gamesChanged()
  }

  /// The modes that the gaming mode sets. Without a choice of the user, this is
  /// the lowest mode of the built-in display, which has the most pixels.
  public var gamingPlan: [String: DisplayMode] {
    let on = displays.filter(\.isOn)
    let chosen = settings.gamingModes.filter { key, _ in on.contains { $0.key == key } }
    guard chosen.isEmpty, let builtIn = on.first(where: \.isBuiltIn),
      let everyday = everydayMode(of: builtIn),
      let lowest = DisplayModes.gaming(for: everyday, in: modes(of: builtIn)).first
    else { return chosen }
    return [builtIn.key: lowest]
  }

  public func setGaming(_ isOn: Bool) {
    guard isOn != gamingIsOn else { return }
    if trial != nil { endTrial(keeping: false) }
    let plan = gamingPlan
    if isOn { save { $0.gamingModes.merge(plan) { chosen, _ in chosen } } }
    gamingIsOn = isOn && !plan.isEmpty
    if !isOn {
      for display in displays where display.isOn {
        if let mode = everydayModes[display.id] { attempt { try $0.setMode(display.id, mode) } }
      }
      everydayModes = [:]
    }
    arranged = []
    refresh()
    arrange()
  }

  /// An app started or ended.
  func appsChanged() {
    if problem != nil { evaluateSoon() }
    gamesChanged()
  }

  /// A game covers the display, so only a mode that the user already kept may
  /// come on by itself.
  func gamesChanged() {
    guard isRunning, settings.followsGames, let system else { return }
    let gameRuns = system.gameIsRunning()
    guard gameRuns != gameWasRunning else { return }
    gameWasRunning = gameRuns
    let isProven = displays.contains { display in
      gamingMode(of: display).map { settings.provenModes[display.key]?.contains($0) == true }
        ?? false
    }
    setGaming(gameRuns && isProven)
  }

  /// Gives each display the mode that it needs. The lock screen refuses it.
  private func arrange() {
    guard isRunning || gamingIsOn, trial == nil, system?.sessionIsActive() == true else { return }
    let on = displays.filter(\.isOn)
    arranged.formIntersection(on.map(\.id))
    for display in on where arranged.insert(display.id).inserted {
      let former = formerModes.removeValue(forKey: display.id)
      if gamingIsOn, let mode = gamingMode(of: display) {
        everydayModes[display.id] = everydayModes[display.id] ?? former ?? display.mode
        if settings.provenModes[display.key]?.contains(mode) == true {
          apply(mode, to: display)
        } else {
          beginTrial(mode, on: display, isForGames: true)
          return
        }
      } else if let mode = settings.modes[display.key] ?? former {
        apply(mode, to: display)
      }
    }
  }

  private func apply(_ mode: DisplayMode, to display: Display) {
    guard display.mode?.matches(mode) != true else { return }
    attempt { try $0.setMode(display.id, mode) }
    refresh()
  }
}

public let log = Logger(subsystem: "com.docksdocks.zeroframe-mac", category: "display")
