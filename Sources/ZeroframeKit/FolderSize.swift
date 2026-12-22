import Foundation
import os

enum FolderSize {
  /// Enough parts to keep every processor core busy until the end.
  private static let parts = 64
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
    return folders.concurrentMap(serialBytes).reduce(total, +)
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
    _ transform: @Sendable (Element) -> Output
  ) -> [Output] {
    let results = OSAllocatedUnfairLock(initialState: [Output?](repeating: nil, count: count))
    DispatchQueue.concurrentPerform(iterations: count) { index in
      let output = transform(self[index])
      results.withLock { $0[index] = output }
    }
    return results.withLock { $0.compactMap(\.self) }
  }
}
