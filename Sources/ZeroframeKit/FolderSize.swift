import Foundation
import os

enum FolderSize {
  /// Enough parts to keep every processor core busy until the end.
  private static let parts = 64
  /// More workers wait for each other inside macOS: on 12 cores, 8 workers need
  /// 10% more time than 12, but 44% less processor time.
  private static let workers = max(2, ProcessInfo.processInfo.activeProcessorCount * 2 / 3)
  private static let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isDirectoryKey]

  /// Space on disk. Files that APFS shares with a copy count in full, so the
  /// real gain can be smaller.
  static func bytes(of root: URL) -> Int64 {
    var total: Int64 = 0
    var folders = [root]
    while !folders.isEmpty, folders.count < parts {
      let children = folders.flatMap { folder in
        (try? FileManager.default.contentsOfDirectory(
          at: folder, includingPropertiesForKeys: Array(keys))) ?? []
      }
      folders = children.filter { child in
        let values = try? child.resourceValues(forKeys: keys)
        total += Int64(values?.totalFileAllocatedSize ?? 0)
        return values?.isDirectory == true
      }
    }
    return folders.concurrentMap(workers: workers, serialBytes).reduce(total, +)
  }

  private static func serialBytes(of folder: URL) -> Int64 {
    let files = FileManager.default.enumerator(
      at: folder, includingPropertiesForKeys: Array(keys), errorHandler: { _, _ in true })
    var total: Int64 = 0
    while let file = files?.nextObject() as? URL {
      total += autoreleasepool {
        Int64((try? file.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0)
      }
    }
    return total
  }
}

extension Array where Element: Sendable {
  func concurrentMap<Output: Sendable>(
    workers: Int = .max, _ transform: @Sendable (Element) -> Output
  ) -> [Output] {
    let work = OSAllocatedUnfairLock(
      initialState: (next: 0, outputs: [Output?](repeating: nil, count: count)))
    DispatchQueue.concurrentPerform(iterations: Swift.min(workers, count)) { _ in
      while true {
        let index = work.withLock { state in
          defer { state.next += 1 }
          return state.next
        }
        guard index < count else { return }
        let output = transform(self[index])
        work.withLock { $0.outputs[index] = output }
      }
    }
    return work.withLock { $0.outputs.compactMap(\.self) }
  }
}
