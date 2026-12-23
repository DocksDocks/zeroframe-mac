import CoreGraphics

public struct Display: Equatable, Identifiable, Sendable {
  public let id: CGDirectDisplayID
  /// Names the hardware. The `id` of a display can change when it reconnects.
  public let key: String
  public var name: String
  public let isBuiltIn: Bool
  public let isOn: Bool
  let isOnline: Bool
  let sleeps: Bool
  /// False for the empty entry that macOS adds when no display is there.
  let isReal: Bool
  /// True for a monitor on a cable. AirPlay, Sidecar, and virtual displays have
  /// none, and nobody knows if a person sees them.
  public let hasCable: Bool
  public let mode: DisplayMode?
}

/// A resolution and refresh rate that a display offers.
public struct DisplayMode: Codable, Hashable, Sendable {
  /// The size of the desktop, in points.
  public let width: Int
  public let height: Int
  /// The size of the picture that apps and games draw.
  public let pixelWidth: Int
  public let pixelHeight: Int
  public let refreshRate: Double

  public init(
    width: Int, height: Int, pixelWidth: Int, pixelHeight: Int, refreshRate: Double
  ) {
    self.width = width
    self.height = height
    self.pixelWidth = pixelWidth
    self.pixelHeight = pixelHeight
    self.refreshRate = refreshRate
  }

  public var pixels: Int { pixelWidth * pixelHeight }
  /// True when several pixels draw one point, as on a Retina display.
  public var isSharp: Bool { pixelWidth > width }
  public var ratio: Double { Double(pixelWidth) / Double(pixelHeight) }

  /// Displays report the same rate as 59.94 or 60 Hz after a reconnect.
  func matches(_ other: DisplayMode) -> Bool {
    let tolerance = 0.75
    return hasSize(of: other) && abs(refreshRate - other.refreshRate) < tolerance
  }

  public func hasSize(of other: DisplayMode) -> Bool {
    width == other.width && height == other.height && pixelWidth == other.pixelWidth
      && pixelHeight == other.pixelHeight
  }
}

/// The choices that the app shows for one display.
public enum DisplayModes {
  /// One entry for each desktop size, largest first, with the best refresh rate.
  public static func sizes(in modes: [DisplayMode]) -> [DisplayMode] {
    fastestBySize(modes) { "\($0.width)x\($0.height)x\($0.isSharp)" }
      .sorted { ($0.width * $0.height, $0.pixels) > ($1.width * $1.height, $1.pixels) }
  }

  /// The refresh rates that a display offers at one size, fastest first.
  public static func rates(for mode: DisplayMode, in modes: [DisplayMode]) -> [DisplayMode] {
    modes.filter { $0.hasSize(of: mode) }.sorted { $0.refreshRate > $1.refreshRate }
  }

  /// Modes with fewer pixels than the display draws now, fewest first.
  ///
  /// One point is one pixel in them where possible. Some games ask for the size
  /// in points, and would otherwise draw only a quarter of the picture.
  public static func gaming(for current: DisplayMode, in modes: [DisplayMode]) -> [DisplayMode] {
    let sameShape = 0.09
    let smallestWidth = 1280
    let smaller = modes.filter {
      $0.pixels < current.pixels && $0.pixelWidth >= smallestWidth
        && abs($0.ratio / current.ratio - 1) < sameShape
    }
    let plain = Set(smaller.filter { !$0.isSharp }.map(\.pixels))
    return fastestBySize(smaller.filter { !$0.isSharp || !plain.contains($0.pixels) }) {
      "\($0.pixelWidth)x\($0.pixelHeight)"
    }
    .sorted { $0.pixels < $1.pixels }
  }

  private static func fastestBySize(
    _ modes: [DisplayMode], key: (DisplayMode) -> String
  ) -> [DisplayMode] {
    Dictionary(grouping: modes, by: key).values
      .compactMap { $0.max { $0.refreshRate < $1.refreshRate } }
  }
}
