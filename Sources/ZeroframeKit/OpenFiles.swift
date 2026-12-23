import AppKit
import Darwin

/// Finds who uses a folder. It asks the system directly and starts no program.
public struct UsageProbe: Sendable {
  let runningApp: @Sendable (String) -> String?
  let openFiles: @Sendable () -> [OpenFile]

  public init(
    runningApp: @escaping @Sendable (String) -> String?,
    openFiles: @escaping @Sendable () -> [OpenFile]
  ) {
    self.runningApp = runningApp
    self.openFiles = openFiles
  }

  public static let system = UsageProbe(
    runningApp: { bundleID in
      NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        .map { $0.localizedName ?? bundleID }
    },
    openFiles: { OpenFile.all() })
}

public struct OpenFile: Sendable {
  let path: String
  let process: String

  public init(path: String, process: String) {
    self.path = path
    self.process = process
  }

  func isInside(_ folder: URL) -> Bool {
    path == folder.path || path.hasPrefix(folder.path + "/")
  }

  /// Files that each process of the current user holds open, the program that
  /// it runs, and its working folder. A running program is not an open file.
  static func all() -> [OpenFile] {
    processIDs().flatMap { pid in
      let paths =
        openPaths(of: pid) + [program(of: pid), workingFolder(of: pid)].compactMap(\.self)
      guard !paths.isEmpty else { return [OpenFile]() }
      let process = name(of: pid)
      return paths.map { OpenFile(path: $0, process: process) }
    }
  }

  private static func program(of pid: pid_t) -> String? {
    var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
    let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
    return length > 0 ? buffer.withUnsafeBytes { text($0) } : nil
  }

  private static func workingFolder(of pid: pid_t) -> String? {
    var info = proc_vnodepathinfo()
    let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
    return withUnsafeBytes(of: &info.pvi_cdir.vip_path) { text($0) }
  }

  private static func processIDs() -> [pid_t] {
    let room = 64
    let expected = proc_listallpids(nil, 0)
    guard expected > 0 else { return [] }
    var pids = [pid_t](repeating: 0, count: Int(expected) + room)
    let found = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
    return Array(pids.prefix(max(0, Int(found))))
  }

  private static func openPaths(of pid: pid_t) -> [String] {
    let stride = MemoryLayout<proc_fdinfo>.stride
    let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
    guard size > 0 else { return [] }
    var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride)
    let used = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &files, size)
    return files.prefix(max(0, Int(used)) / stride)
      .filter { $0.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) }
      .compactMap { path(of: $0.proc_fd, in: pid) }
  }

  private static func path(of file: Int32, in pid: pid_t) -> String? {
    var info = vnode_fdinfowithpath()
    let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
    guard proc_pidfdinfo(pid, file, PROC_PIDFDVNODEPATHINFO, &info, size) == size else {
      return nil
    }
    return withUnsafeBytes(of: &info.pvip.vip_path) { text($0) }
  }

  private static func name(of pid: pid_t) -> String {
    var buffer = [UInt8](repeating: 0, count: Int(MAXCOMLEN) * 2)
    let length = proc_name(pid, &buffer, UInt32(buffer.count))
    return length > 0 ? buffer.withUnsafeBytes { text($0) } : "process \(pid)"
  }

  private static func text(_ bytes: UnsafeRawBufferPointer) -> String {
    String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
  }
}
