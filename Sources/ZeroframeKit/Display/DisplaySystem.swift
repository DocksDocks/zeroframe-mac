import AppKit
import IOKit

struct DisplayError: LocalizedError, Equatable {
  let text: String
  var errorDescription: String? { text }

  static func check(_ code: CGError, _ step: String) throws {
    guard code == .success else {
      throw DisplayError(text: "macOS refused to \(step) (code \(code.rawValue)).")
    }
  }
}

/// The parts of macOS that read and change displays.
@MainActor
public struct DisplaySystem {
  var displays: @MainActor () throws -> [Display]
  /// An `on` lasts after this app ends. An `off` never becomes permanent.
  var turn: @MainActor (_ id: CGDirectDisplayID, _ on: Bool) throws -> Void
  var modes: @MainActor (_ id: CGDirectDisplayID) -> [DisplayMode]
  /// macOS brings the former mode back when this app ends.
  var setMode: @MainActor (_ id: CGDirectDisplayID, _ mode: DisplayMode) throws -> Void
  var lidIsClosed: @MainActor () -> Bool?
  var sessionIsActive: @MainActor () -> Bool
  /// The name of a running app that also turns displays off.
  var rival: @MainActor () -> String?
  var gameIsRunning: @MainActor () -> Bool
  /// False for a Mac without a lid, and for one that often cannot turn its
  /// built-in display on again.
  var canTurnBuiltInOff: Bool

  /// Nil when this macOS version lacks the private functions, or on an Intel
  /// Mac, where they do not turn a display off.
  public static let macOS: DisplaySystem? = {
    #if arch(arm64)
      guard let skyLight = SkyLight() else { return nil }
      return DisplaySystem(
        displays: { try readDisplays(skyLight) }, turn: skyLight.turn,
        modes: { id in allModes(of: id).filter { $0.isUsableForDesktopGUI() }.map(DisplayMode.init)
        },
        setMode: { id, mode in try setMode(mode, of: id) },
        lidIsClosed: readLid, sessionIsActive: readSession, rival: findRival,
        gameIsRunning: findGame,
        canTurnBuiltInOff: readLid() != nil && canReturn(chip: readChip()))
    #else
      return nil
    #endif
  }()

  // MARK: Reading

  private static func readDisplays(_ skyLight: SkyLight) throws -> [Display] {
    let active = Set(try list(CGGetActiveDisplayList))
    let online = Set(try list(CGGetOnlineDisplayList))
    let attached = Set(try list(skyLight.list)).union(online)
    let screenNumber = NSDeviceDescriptionKey("NSScreenNumber")
    let names = NSScreen.screens.reduce(into: [CGDirectDisplayID: String]()) { names, screen in
      if let id = screen.deviceDescription[screenNumber] as? NSNumber {
        names[id.uint32Value] = screen.localizedName
      }
    }
    let cables = readCables()
    let displays = attached.sorted().map { id in
      let isBuiltIn = CGDisplayIsBuiltin(id) != 0
      let vendor = CGDisplayVendorNumber(id)
      let model = CGDisplayModelNumber(id)
      let serial = CGDisplaySerialNumber(id)
      return Display(
        id: id, key: "\(vendor)-\(model)-\(serial == 0 ? CGDisplayUnitNumber(id) : serial)",
        name: names[id] ?? "", isBuiltIn: isBuiltIn,
        // A mirror shows a picture, but macOS does not call it active.
        isOn: active.contains(id) || (online.contains(id) && CGDisplayIsInMirrorSet(id) != 0),
        isOnline: online.contains(id),
        sleeps: online.contains(id) && CGDisplayIsAsleep(id) != 0,
        isReal: isBuiltIn || isReal(vendor: vendor, model: model),
        hasCable: !isBuiltIn && cables.contains(Cable(vendor: vendor, model: model)),
        mode: CGDisplayCopyDisplayMode(id).map(DisplayMode.init))
    }
    return addingHiddenBuiltIn(to: displays, lidIsOpen: readLid() == false)
  }

  private struct Cable: Hashable {
    let vendor: UInt32
    let model: UInt32
  }

  /// The monitors that the graphics hardware sees on its ports.
  private static func readCables() -> Set<Cable> {
    var ports: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(
        kIOMainPortDefault, IOServiceMatching("IOMobileFramebuffer"), &ports) == kIOReturnSuccess
    else { return [] }
    defer { IOObjectRelease(ports) }
    var cables: Set<Cable> = []
    while case let port = IOIteratorNext(ports), port != 0 {
      defer { IOObjectRelease(port) }
      let attributes = IORegistryEntryCreateCFProperty(
        port, "DisplayAttributes" as CFString, kCFAllocatorDefault, 0)
      let monitor = (attributes?.takeRetainedValue() as? [String: Any])?["ProductAttributes"]
      guard let monitor = monitor as? [String: Any],
        let vendor = monitor["LegacyManufacturerID"] as? NSNumber,
        let model = monitor["ProductID"] as? NSNumber
      else { continue }
      cables.insert(Cable(vendor: vendor.uint32Value, model: model.uint32Value))
    }
    return cables
  }

  private static func readChip() -> String {
    var size = 0
    let name = "machdep.cpu.brand_string"
    guard sysctlbyname(name, nil, &size, nil, 0) == 0 else { return "" }
    var bytes = [UInt8](repeating: 0, count: size)
    guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return "" }
    return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
  }

  /// The basic M3 gives the connection of the built-in display to a second
  /// monitor, and often cannot give it back. M3 Pro and M3 Max are fine.
  nonisolated static func canReturn(chip: String) -> Bool { chip != "Apple M3" }

  /// False for the two entries that macOS adds without a display. The second
  /// one replaces the last display that was unplugged.
  nonisolated static func isReal(vendor: UInt32, model: UInt32) -> Bool {
    let unknown: UInt32 = 0x756E_6B6E  // "unkn"
    let virtual: UInt32 = 0x7669_7274  // "virt"
    return (vendor, model) != (0, 0) && (vendor, model) != (unknown, virtual)
  }

  /// macOS lists a built-in display that is off only while another display is
  /// there. After an unplug it hides the one display that can still help.
  nonisolated static func addingHiddenBuiltIn(
    to displays: [Display], lidIsOpen: Bool
  ) -> [Display] {
    guard lidIsOpen, !displays.contains(where: { $0.isBuiltIn || $0.hasCable }) else {
      return displays
    }
    /// The number of the built-in display on every Mac with Apple silicon.
    let builtIn: CGDirectDisplayID = 1
    return displays + [
      Display(
        id: builtIn, key: "built-in", name: "", isBuiltIn: true, isOn: false, isOnline: false,
        sleeps: false, isReal: true, hasCable: false, mode: nil)
    ]
  }

  private typealias List = (
    UInt32, UnsafeMutablePointer<CGDirectDisplayID>?, UnsafeMutablePointer<UInt32>?
  ) -> CGError

  private static func list(_ read: List) throws -> [CGDirectDisplayID] {
    var count: UInt32 = 0
    try DisplayError.check(read(0, nil, &count), "list the displays")
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    try DisplayError.check(read(count, &ids, &count), "list the displays")
    return Array(ids.prefix(Int(count)))
  }

  private static func allModes(of id: CGDirectDisplayID) -> [CGDisplayMode] {
    let withLowResolution = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
    return CGDisplayCopyAllDisplayModes(id, withLowResolution) as? [CGDisplayMode] ?? []
  }

  private static func readLid() -> Bool? {
    let service = IOServiceGetMatchingService(
      kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }
    let state = IORegistryEntryCreateCFProperty(
      service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
    return state?.takeRetainedValue() as? Bool
  }

  /// An unknown state counts as inactive, because that never turns a display off.
  private static func readSession() -> Bool {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    let isOnConsole = session?["kCGSSessionOnConsoleKey"] as? Bool ?? false
    // macOS adds this key only while the screen is locked.
    let isLocked = session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    return isOnConsole && !isLocked
  }

  private static func findRival() -> String? {
    let bundleIDs = ["com.docksdocks.internal-display-auto-off", "pro.betterdisplay.BetterDisplay"]
    return bundleIDs.lazy
      .compactMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }
      .first.map { $0.localizedName ?? "Another app" }
  }

  private static func findGame() -> Bool {
    NSWorkspace.shared.runningApplications.contains { app in
      let category =
        app.bundleURL.flatMap(Bundle.init)?
        .object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
      return category?.hasSuffix("games") == true
    }
  }

  // MARK: Changing

  private static func setMode(_ mode: DisplayMode, of id: CGDirectDisplayID) throws {
    guard let match = allModes(of: id).first(where: { DisplayMode($0).matches(mode) }) else {
      throw DisplayError(text: "The display no longer offers this resolution.")
    }
    try DisplayError.check(CGDisplaySetDisplayMode(id, match, nil), "change the resolution")
  }
}

extension DisplayMode {
  fileprivate init(_ mode: CGDisplayMode) {
    self.init(
      width: mode.width, height: mode.height, pixelWidth: mode.pixelWidth,
      pixelHeight: mode.pixelHeight, refreshRate: mode.refreshRate)
  }
}

/// Two private functions of macOS that no public interface replaces. They are
/// looked up when the program runs, so the app also starts without them.
private struct SkyLight {
  typealias List =
    @convention(c) (
      UInt32, UnsafeMutablePointer<CGDirectDisplayID>?, UnsafeMutablePointer<UInt32>?
    ) -> CGError
  typealias Enable = @convention(c) (CGDisplayConfigRef, CGDirectDisplayID, Bool) -> CGError

  /// Also lists a display that is turned off.
  let list: List
  private let enable: Enable

  init?() {
    let path = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
    guard let library = dlopen(path, RTLD_LAZY),
      let list = dlsym(library, "SLSGetDisplayList"),
      let enable = dlsym(library, "SLSConfigureDisplayEnabled")
    else { return nil }
    self.list = unsafeBitCast(list, to: List.self)
    self.enable = unsafeBitCast(enable, to: Enable.self)
  }

  func turn(_ id: CGDirectDisplayID, on: Bool) throws {
    let step = "turn a display \(on ? "on" : "off")"
    var configuration: CGDisplayConfigRef?
    try DisplayError.check(CGBeginDisplayConfiguration(&configuration), step)
    guard let configuration else { return }
    do {
      try DisplayError.check(enable(configuration, id, on), step)
    } catch {
      CGCancelDisplayConfiguration(configuration)
      throw error
    }
    let scope: CGConfigureOption = on ? .permanently : .forAppOnly
    try DisplayError.check(CGCompleteDisplayConfiguration(configuration, scope), step)
  }
}
