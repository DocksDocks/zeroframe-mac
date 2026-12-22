import SwiftUI
import ZeroframeKit

extension Int64 {
  var bytes: String { formatted(.byteCount(style: .file)) }
}

extension URL {
  var shortPath: String { (path as NSString).abbreviatingWithTildeInPath }
}

extension IndexedFolder {
  var shortPath: String { printable(url.shortPath) }
}

extension IndexedFolder.Content {
  var text: String {
    switch self {
    case .packageStore: "Files of a developer tool"
    case .repositories(1): "Holds 1 code repository"
    case .repositories(let count): "Holds \(count) code repositories"
    case .other: "Other files. Keep it if you search for files here"
    }
  }
}

extension StartupItem {
  var summary: String {
    guard let program, let signer else { return "Starts nothing" }
    let script = runsScript ? ". It runs a script" : ""
    return "\(printable(program))\nMade by: \(signer.text)\(script)"
  }
}

extension Binding where Value: SetAlgebra & Sendable, Value.Element: Sendable {
  @MainActor func contains(_ element: Value.Element) -> Binding<Bool> {
    Binding<Bool>(
      get: { wrappedValue.contains(element) },
      set: { isOn in
        if isOn { wrappedValue.insert(element) } else { wrappedValue.remove(element) }
      })
  }
}
