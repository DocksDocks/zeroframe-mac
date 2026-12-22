import Foundation

/// The list in System Settings > Spotlight > Search Privacy.
///
/// Apple documents no public way to change it. System Settings uses two private
/// functions, which need no password. A later macOS can remove them, so they
/// are looked up when the program runs, and `system` is nil without them.
public struct SpotlightExclusions: Sendable {
  public enum Failure: Error, Equatable, Sendable {
    case refused(code: Int32)
    case notApplied

    public var text: String {
      switch self {
      case .refused(let code): "macOS refused the change (code \(code))"
      case .notApplied: "macOS accepted the change but did not apply it"
      }
    }
  }

  let read: @Sendable () -> [String]
  let write: @Sendable (String, Bool) -> Int32

  public init(
    read: @escaping @Sendable () -> [String],
    write: @escaping @Sendable (String, Bool) -> Int32
  ) {
    self.read = read
    self.write = write
  }

  public func folders() -> [URL] {
    read().map { URL(fileURLWithPath: $0, isDirectory: true) }.sorted { $0.path < $1.path }
  }

  /// Reads the list again after the change, because the private function can
  /// report success without an effect.
  public func set(_ folder: URL, excluded: Bool) throws(Failure) {
    let code = write(folder.path, excluded)
    guard code == 0 else { throw .refused(code: code) }
    guard read().contains(folder.path) == excluded else { throw .notApplied }
  }

  public static let system: SpotlightExclusions? = {
    typealias Copy = @convention(c) () -> Unmanaged<CFArray>?
    typealias Change = @convention(c) (CFString, Bool) -> Int32
    let services = "/System/Library/Frameworks/CoreServices.framework/CoreServices"
    guard let library = dlopen(services, RTLD_LAZY),
      let copy = dlsym(library, "_MDCopyExclusionList"),
      let change = dlsym(library, "_MDSetExclusion")
    else { return nil }
    let list = unsafeBitCast(copy, to: Copy.self)
    let set = unsafeBitCast(change, to: Change.self)
    return SpotlightExclusions(
      read: { list()?.takeRetainedValue() as? [String] ?? [] },
      write: { set($0 as CFString, $1) })
  }()
}
