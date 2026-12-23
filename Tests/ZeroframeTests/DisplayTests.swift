import CoreGraphics
import Foundation
import Testing

@testable import ZeroframeKit

/// Displays that exist only in a test.
@MainActor
private final class Desk {
  static let native = mode(1512, 982, scale: 2, 120)
  static let small = mode(1920, 1200, scale: 1, 120)
  static let laptop: CGDirectDisplayID = 1
  static let monitor: CGDirectDisplayID = 2
  static let secondMonitor: CGDirectDisplayID = 3

  var isOn: [CGDirectDisplayID: Bool] = [laptop: true]
  var modes: [CGDirectDisplayID: DisplayMode] = [
    laptop: native, monitor: mode(1920, 1080, scale: 1, 60),
  ]
  var lidIsClosed: Bool? = false
  var sessionIsActive = true
  var rival: String?
  var gameIsRunning = false
  var refusesToTurnOn = false
  /// The empty entry that macOS adds without a real display.
  var hasEmptyEntry = false
  /// A display of a remote-control app, for example.
  var hasVirtualDisplay = false
  var monitorHidesItsCable = false
  var canTurnBuiltInOff = true
  /// The mode that macOS remembers for the monitor and gives it after a change.
  var remembered: DisplayMode?
  private(set) var changes: [String] = []

  static func mode(_ width: Int, _ height: Int, scale: Int, _ rate: Double) -> DisplayMode {
    DisplayMode(
      width: width, height: height, pixelWidth: width * scale, pixelHeight: height * scale,
      refreshRate: rate)
  }

  var system: DisplaySystem {
    DisplaySystem(
      displays: { [self] in
        var list = isOn.keys.sorted().map { id in
          Display(
            id: id, key: "display-\(id)", name: "", isBuiltIn: id == Self.laptop,
            isOn: isOn[id] == true, isOnline: isOn[id] == true || id == Self.monitor,
            sleeps: false, isReal: true, hasCable: id != Self.laptop && !monitorHidesItsCable,
            mode: modes[id])
        }
        if hasVirtualDisplay {
          list.append(
            Display(
              id: 8, key: "virtual", name: "Virtual", isBuiltIn: false, isOn: true, isOnline: true,
              sleeps: false, isReal: true, hasCable: false, mode: nil))
        }
        if hasEmptyEntry {
          list.append(
            Display(
              id: 9, key: "0-0-0", name: "", isBuiltIn: false, isOn: true, isOnline: true,
              sleeps: false, isReal: false, hasCable: false, mode: nil))
        }
        return list
      },
      turn: { [self] id, on in
        if on, refusesToTurnOn { throw DisplayError(text: "refused") }
        isOn[id] = on
        if let remembered { modes[Self.monitor] = remembered }
        changes.append("\(id) \(on ? "on" : "off")")
      },
      modes: { id in
        id == Self.laptop
          ? [Self.native, Self.small]
          : [60, 144].map { Self.mode(1920, 1080, scale: 1, $0) }
      },
      setMode: { [self] id, mode in modes[id] = mode },
      lidIsClosed: { [self] in lidIsClosed }, sessionIsActive: { [self] in sessionIsActive },
      rival: { [self] in rival }, gameIsRunning: { [self] in gameIsRunning },
      canTurnBuiltInOff: canTurnBuiltInOff)
  }

  func controller(_ test: TestHome) -> DisplayController {
    let controller = DisplayController(home: test.home, system: system)
    controller.setTurnsOffBuiltIn(true)
    controller.setIsOn(true)
    return controller
  }
}

@Suite struct DisplayPolicyTests {
  @Test(
    arguments: [
      // An external display shows a picture.
      (
        DisplayState(externalIsOn: true, externalIsConnected: true, lidIsClosed: false),
        .turnBuiltInOff
      ),
      // Every doubt keeps the built-in display on.
      (DisplayState(lidIsClosed: false), nil),
      (DisplayState(externalIsOn: true, externalIsConnected: true, lidIsClosed: true), nil),
      (DisplayState(externalIsOn: true, externalIsConnected: true, lidIsClosed: nil), nil),
      (
        DisplayState(
          externalIsOn: true, externalIsConnected: true, lidIsClosed: false, sessionIsActive: false),
        nil
      ),
      (
        DisplayState(
          externalIsOn: true, externalIsConnected: true, displaysSleep: true, lidIsClosed: false),
        nil
      ),
      // The last display is gone, or the lock screen can follow.
      (DisplayState(builtInIsOn: false, displaysSleep: true, lidIsClosed: false), .turnBuiltInOn),
      (
        DisplayState(
          builtInIsOn: false, externalIsOn: true, externalIsConnected: true, lidIsClosed: false,
          sessionIsActive: false), .turnBuiltInOn
      ),
      // An external display that sleeps is still there.
      (DisplayState(builtInIsOn: false, externalIsConnected: true, lidIsClosed: false), nil),
      (DisplayState(builtInIsAttached: false, builtInIsOn: false, lidIsClosed: true), nil),
    ] as [(DisplayState, DisplayAction?)])
  func turnsTheBuiltInDisplayOffOnlyWhenItCanComeBack(state: DisplayState, action: DisplayAction?) {
    #expect(DisplayPolicy.action(for: state, turnsOffBuiltIn: true) == action)
    if action == .turnBuiltInOff {
      #expect(DisplayPolicy.action(for: state, turnsOffBuiltIn: false) == nil)
    }
  }
}

@MainActor @Suite struct DisplayControllerTests {
  @Test func followsTheExternalDisplayAndRestoresAtTheEnd() throws {
    let test = try TestHome()
    let desk = Desk()
    let controller = desk.controller(test)
    #expect(desk.changes.isEmpty)

    desk.isOn[Desk.monitor] = true
    controller.evaluate()
    #expect(desk.changes == ["1 off"])
    #expect(controller.displays.map(\.isOn) == [true, false])

    desk.isOn[Desk.monitor] = nil
    controller.evaluate()
    #expect(desk.changes == ["1 off", "1 on"])

    desk.isOn[Desk.monitor] = true
    controller.evaluate()
    controller.stop()
    #expect(desk.isOn[Desk.laptop] == true)
  }

  /// The state that macOS 26.5 reported after a real unplug.
  @Test func findsTheBuiltInDisplayThatMacOSHidesAfterAnUnplug() throws {
    func display(_ id: UInt32, vendor: UInt32, model: UInt32, hasCable: Bool) -> Display {
      Display(
        id: id, key: "\(id)", name: "", isBuiltIn: false, isOn: true, isOnline: true,
        sleeps: false, isReal: DisplaySystem.isReal(vendor: vendor, model: model),
        hasCable: hasCable, mode: nil)
    }
    let placeholder = display(31, vendor: 1_970_170_734, model: 1_986_622_068, hasCable: false)
    let monitor = display(2, vendor: 4268, model: 41218, hasCable: true)
    #expect(!placeholder.isReal && monitor.isReal)

    let unplugged = DisplaySystem.addingHiddenBuiltIn(to: [placeholder], lidIsOpen: true)
    let builtIn = try #require(unplugged.first { $0.isBuiltIn })
    #expect(builtIn.id == 1 && !builtIn.isOn)

    let connected = DisplaySystem.addingHiddenBuiltIn(to: [monitor], lidIsOpen: true)
    #expect(connected == [monitor])
    let closed = DisplaySystem.addingHiddenBuiltIn(to: [placeholder], lidIsOpen: false)
    #expect(closed == [placeholder])
  }

  @Test func onlyAMonitorOnACableTurnsTheBuiltInDisplayOff() throws {
    let test = try TestHome()
    let desk = Desk()
    desk.hasVirtualDisplay = true
    let controller = desk.controller(test)
    #expect(desk.isOn[Desk.laptop] == true)
    #expect(controller.problem?.contains("cable") == true)

    desk.isOn[Desk.monitor] = true
    controller.evaluate()
    #expect(desk.isOn[Desk.laptop] == false)
    #expect(controller.problem == nil)

    // The virtual display stays after the unplug, but nobody sees it.
    desk.isOn[Desk.monitor] = nil
    controller.evaluate()
    #expect(desk.isOn[Desk.laptop] == true)
  }

  @Test func aMonitorThatHidesItsCableInSleepStaysConnected() throws {
    let test = try TestHome()
    let desk = Desk()
    desk.isOn[Desk.monitor] = true
    let controller = desk.controller(test)
    desk.monitorHidesItsCable = true
    controller.evaluate()
    #expect(desk.changes == ["1 off"])
  }

  @Test func theBuiltInDisplayWaitsForTheLastOfSeveralMonitors() throws {
    let test = try TestHome()
    let desk = Desk()
    desk.isOn[Desk.monitor] = true
    desk.isOn[Desk.secondMonitor] = true
    let controller = desk.controller(test)
    desk.isOn[Desk.monitor] = nil
    controller.evaluate()
    #expect(desk.isOn[Desk.laptop] == false)
    desk.isOn[Desk.secondMonitor] = nil
    controller.evaluate()
    #expect(desk.isOn[Desk.laptop] == true)
  }

  @Test func aMacThatCannotTurnItOnAgainKeepsTheBuiltInDisplayOn() throws {
    #expect(!DisplaySystem.canReturn(chip: "Apple M3"))
    #expect(DisplaySystem.canReturn(chip: "Apple M3 Pro"))
    let test = try TestHome()
    let desk = Desk()
    desk.isOn[Desk.monitor] = true
    desk.canTurnBuiltInOff = false
    let controller = desk.controller(test)
    let laptop = try #require(controller.displays.first { $0.isBuiltIn })
    #expect(!controller.canSwitch(laptop))
    #expect(desk.changes.isEmpty)
  }

  @Test func thePlaceholderAfterAnUnplugDoesNotKeepTheBuiltInDisplayOff() throws {
    let test = try TestHome()
    let desk = Desk()
    desk.isOn[Desk.monitor] = true
    let controller = desk.controller(test)
    #expect(desk.isOn[Desk.laptop] == false)
    desk.isOn[Desk.monitor] = nil
    desk.hasEmptyEntry = true
    controller.evaluate()
    #expect(desk.isOn[Desk.laptop] == true)
  }

  @Test func anEmptyEntryIsNoReasonToTurnTheBuiltInDisplayOff() throws {
    let test = try TestHome()
    let desk = Desk()
    desk.hasEmptyEntry = true
    let controller = desk.controller(test)
    controller.evaluate()
    #expect(desk.changes.isEmpty)
    #expect(controller.problem == nil)
    #expect(controller.displays.count == 1)
  }

  @Test func bringsBackADisplayThatWasOffBeforeACrash() throws {
    let test = try TestHome()
    let desk = Desk()
    desk.isOn = [Desk.laptop: false, Desk.monitor: true]
    let controller = desk.controller(test)
    #expect(desk.changes.isEmpty)
    controller.stop()
    #expect(desk.isOn[Desk.laptop] == true)
  }

  @Test func turningTheSettingOffBringsTheDisplayBack() throws {
    let test = try TestHome()
    let desk = Desk()
    desk.isOn[Desk.monitor] = true
    let controller = desk.controller(test)
    #expect(desk.isOn[Desk.laptop] == false)
    controller.setTurnsOffBuiltIn(false)
    #expect(desk.isOn[Desk.laptop] == true)
  }

  @Test(arguments: [true, false])
  func aChangeOfOneDisplayKeepsTheModeOfTheOther(userChoseIt: Bool) throws {
    let test = try TestHome()
    let desk = Desk()
    let fast = Desk.mode(1920, 1080, scale: 1, 144)
    desk.isOn[Desk.monitor] = true
    desk.remembered = Desk.mode(1920, 1080, scale: 1, 60)
    if !userChoseIt { desk.modes[Desk.monitor] = fast }
    let controller = desk.controller(test)
    if userChoseIt {
      controller.evaluate()
      controller.tryMode(fast, on: try #require(controller.displays.first { !$0.isBuiltIn }))
      controller.endTrial(keeping: true)
    }
    func expectFast() {
      controller.evaluate()
      #expect(desk.modes[Desk.monitor] == fast)
    }
    expectFast()

    // A lock turns the built-in display on, and refuses a new mode.
    desk.sessionIsActive = false
    controller.evaluate()
    controller.evaluate()
    #expect(desk.modes[Desk.monitor] == desk.remembered)
    desk.sessionIsActive = true
    controller.evaluate()
    #expect(desk.isOn[Desk.laptop] == false)
    expectFast()
  }

  @Test func aClickTurnsADisplayOffAndOnButNeverTheLastOne() throws {
    let test = try TestHome()
    let desk = Desk()
    desk.isOn[Desk.monitor] = true
    let controller = desk.controller(test)
    controller.setTurnsOffBuiltIn(false)
    func click(_ id: CGDirectDisplayID) throws {
      controller.switchDisplay(try #require(controller.displays.first { $0.id == id }))
      #expect(controller.problem == nil)
      controller.evaluate()
    }
    try click(Desk.laptop)
    #expect(desk.isOn == [Desk.laptop: false, Desk.monitor: true])
    try click(Desk.monitor)
    #expect(desk.isOn == [Desk.laptop: false, Desk.monitor: true])
    try click(Desk.laptop)
    try click(Desk.monitor)
    #expect(desk.isOn == [Desk.laptop: true, Desk.monitor: false])
    try click(Desk.monitor)
    #expect(desk.isOn == [Desk.laptop: true, Desk.monitor: true])
  }

  @Test func theLastDisplayCannotBeTurnedOff() throws {
    let test = try TestHome()
    let desk = Desk()
    desk.isOn[Desk.monitor] = true
    let controller = desk.controller(test)
    controller.turnExternal(Desk.monitor, on: false)
    #expect(desk.isOn[Desk.monitor] == true)
    #expect(controller.problem != nil)
  }

  @Test func reportsAFailedRestoreAndTriesAgain() throws {
    let test = try TestHome()
    let desk = Desk()
    desk.isOn[Desk.monitor] = true
    let controller = desk.controller(test)
    desk.isOn[Desk.monitor] = nil
    desk.refusesToTurnOn = true
    controller.evaluate()
    #expect(controller.problem == "refused")
    desk.refusesToTurnOn = false
    controller.evaluate()
    #expect(controller.problem == nil)
    #expect(desk.isOn[Desk.laptop] == true)
  }

  @Test func aRescueKeepsTheBuiltInDisplayOnInTheRunningApp() throws {
    let test = try TestHome()
    let desk = Desk()
    desk.isOn[Desk.monitor] = true
    let app = desk.controller(test)
    #expect(desk.isOn[Desk.laptop] == false)
    DisplayController(home: test.home, system: desk.system).rescue()
    app.evaluate()
    #expect(desk.isOn[Desk.laptop] == true)
  }

  @Test func leavesTheDisplaysToAnotherDisplayApp() throws {
    let test = try TestHome()
    let desk = Desk()
    desk.isOn[Desk.monitor] = true
    desk.rival = "BetterDisplay"
    let controller = desk.controller(test)
    #expect(controller.problem?.contains("BetterDisplay") == true)
    desk.isOn[Desk.laptop] = false
    controller.stop()
    #expect(desk.changes.isEmpty)
  }

  @Test func aDamagedSettingsFileTurnsNothingOff() throws {
    let test = try TestHome()
    try test.write("Library/Application Support/Zeroframe/display.json", "{ broken")
    let desk = Desk()
    desk.isOn[Desk.monitor] = true
    let controller = DisplayController(home: test.home, system: desk.system)
    controller.start()
    #expect(desk.changes.isEmpty)
  }

  @Test func aKeptModeComesBackAfterAReconnectAndARejectedOneDoesNot() throws {
    let test = try TestHome()
    let desk = Desk()
    desk.isOn[Desk.monitor] = true
    let controller = desk.controller(test)
    let slow = Desk.mode(1920, 1080, scale: 1, 60)
    let fast = Desk.mode(1920, 1080, scale: 1, 144)
    func monitor() throws -> Display { try #require(controller.displays.first { !$0.isBuiltIn }) }

    controller.tryMode(fast, on: try monitor())
    #expect(desk.modes[Desk.monitor] == fast)
    controller.endTrial(keeping: false)
    #expect(desk.modes[Desk.monitor] == slow)

    controller.tryMode(fast, on: try monitor())
    controller.endTrial(keeping: true)
    desk.modes[Desk.monitor] = slow
    controller.displaysChanged(Desk.monitor)
    controller.evaluate()
    #expect(desk.modes[Desk.monitor] == fast)
  }
}

@Suite struct LoginStartTests {
  @Test func startsTheCurrentBuildWithoutAWarningUntilItIsOff() throws {
    let test = try TestHome()
    let program = try test.write("Zeroframe.app/Contents/MacOS/Zeroframe", "first build")
    let login = LoginStart(home: test.home, program: program, trash: test.trash)
    func needsReview() -> Bool {
      let known = KnownStartup(home: test.home).fingerprints()
      return StartupReport(home: test.home).item(login.file, known: known).needsReview
    }

    try login.set(true)
    #expect(StartupReport.command(in: login.file) == [program.path, LoginStart.backgroundArgument])
    #expect(!needsReview())

    try test.write("Zeroframe.app/Contents/MacOS/Zeroframe", "second build")
    #expect(needsReview())
    try login.set(true)
    #expect(!needsReview())

    try login.set(false)
    #expect(!FileManager.default.fileExists(atPath: login.file.path))
    try login.set(false)
  }
}

@MainActor @Suite struct GamingTests {
  @Test func lowersTheResolutionAndBringsItBack() throws {
    let test = try TestHome()
    let desk = Desk()
    let controller = desk.controller(test)
    controller.setGaming(true)
    #expect(desk.modes[Desk.laptop] == Desk.small)
    #expect(controller.trial?.isForGames == true)
    controller.endTrial(keeping: false)
    #expect(desk.modes[Desk.laptop] == Desk.native)
    #expect(!controller.gamingIsOn)

    controller.setGaming(true)
    controller.endTrial(keeping: true)
    #expect(controller.gamingIsOn)
    controller.stop()
    #expect(desk.modes[Desk.laptop] == Desk.native)
  }

  @Test func aChoiceForOneDisplayLeavesTheOtherAlone() throws {
    let test = try TestHome()
    let desk = Desk()
    let slow = Desk.mode(1920, 1080, scale: 1, 60)
    desk.isOn[Desk.monitor] = true
    desk.modes[Desk.monitor] = Desk.mode(1920, 1080, scale: 1, 144)
    let controller = desk.controller(test)
    controller.setTurnsOffBuiltIn(false)
    controller.evaluate()
    controller.setGamingMode(slow, of: try #require(controller.displays.first { !$0.isBuiltIn }))
    controller.setGaming(true)
    controller.endTrial(keeping: true)
    #expect(desk.modes[Desk.monitor] == slow)
    #expect(desk.modes[Desk.laptop] == Desk.native)
  }

  @Test func followsGamesOnlyWithAModeThatTheUserKept() throws {
    let test = try TestHome()
    let desk = Desk()
    let controller = desk.controller(test)
    controller.setGamingMode(Desk.small, of: try #require(controller.displays.first))
    controller.setFollowsGames(true)
    desk.gameIsRunning = true
    controller.gamesChanged()
    #expect(desk.modes[Desk.laptop] == Desk.native)

    controller.setGaming(true)
    controller.endTrial(keeping: true)
    desk.gameIsRunning = false
    controller.gamesChanged()
    #expect(desk.modes[Desk.laptop] == Desk.native)
    desk.gameIsRunning = true
    controller.gamesChanged()
    #expect(desk.modes[Desk.laptop] == Desk.small)

    controller.setGaming(false)
    controller.gamesChanged()
    #expect(!controller.gamingIsOn)
  }

  @Test func offersFewerPixelsInTheSameShape() {
    let current = Desk.native
    let modes = [
      Desk.mode(960, 600, scale: 2, 120), Desk.mode(1920, 1200, scale: 1, 60), Desk.small,
      Desk.mode(1024, 665, scale: 2, 120), Desk.mode(1600, 1200, scale: 1, 120),
      Desk.mode(1024, 640, scale: 1, 120), Desk.mode(1800, 1169, scale: 2, 120), current,
    ]
    #expect(
      DisplayModes.gaming(for: current, in: modes) == [
        Desk.small, Desk.mode(1024, 665, scale: 2, 120),
      ])
  }
}
