import Foundation
import Security

/// Who made a program that starts by itself.
public enum Signer: Equatable, Sendable {
  case apple
  case developer(String)
  /// Signed on this Mac, or not signed.
  case unknown
  /// A developer signed it, but a part is unsigned or changed.
  case altered(String)
  case missing

  public var text: String {
    switch self {
    case .apple: "Apple"
    case .developer(let name): printable(name)
    case .unknown: "no known developer"
    case .altered(let name): "\(printable(name)), but a part of it is unsigned or changed"
    case .missing: "the program is not there"
    }
  }
}

public struct StartupItem: Sendable {
  public let file: URL
  /// Nil when the file starts nothing.
  public let program: String?
  public let signer: Signer?
  public let runsScript: Bool

  /// Worth a look by a person. It does not mean that the item is harmful.
  public var needsReview: Bool {
    switch signer {
    case nil, .developer: false
    case .apple: runsScript
    case .unknown, .altered, .missing: true
    }
  }
}

/// Lists launch agents and daemons. It reads only.
public struct StartupReport: Sendable {
  static let interpreters: Set<String> = [
    "sh", "bash", "zsh", "osascript", "python3", "perl", "ruby", "node", "curl", "env",
  ]

  let folders: [URL]
  let sign: @Sendable (URL) -> Signer

  public init(home: URL, sign: @escaping @Sendable (URL) -> Signer = StartupReport.signer) {
    folders = [
      home.appendingPathComponent("Library/LaunchAgents"),
      URL(fileURLWithPath: "/Library/LaunchAgents"),
      URL(fileURLWithPath: "/Library/LaunchDaemons"),
    ]
    self.sign = sign
  }

  public func items() -> [StartupItem] {
    folders.flatMap { folder in
      let files = try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: nil)
      return (files ?? []).filter { $0.pathExtension == "plist" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
        .map(item)
    }
  }

  func item(_ file: URL) -> StartupItem {
    guard let program = Self.program(in: file) else {
      return StartupItem(file: file, program: nil, signer: nil, runsScript: false)
    }
    let url = URL(fileURLWithPath: program)
    return StartupItem(
      file: file, program: program, signer: sign(url),
      runsScript: Self.interpreters.contains(url.lastPathComponent))
  }

  /// `launchd` prefers `Program` over the first argument.
  static func program(in file: URL) -> String? {
    guard let data = try? Data(contentsOf: file),
      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
      let job = plist as? [String: Any]
    else { return nil }
    return job["Program"] as? String ?? (job["ProgramArguments"] as? [String])?.first
  }

  public static let signer: @Sendable (URL) -> Signer = { program in
    guard FileManager.default.fileExists(atPath: program.path) else { return .missing }
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(program as CFURL, [], &code) == errSecSuccess, let code else {
      return .unknown
    }
    if meets("anchor apple", code) { return .apple }
    guard let name = certificateName(code) else { return .unknown }
    // A certificate that Apple did not issue proves no developer.
    if meets("anchor apple generic", code) { return .developer(name) }
    return SecStaticCodeCheckValidity(code, [], nil) == errSecSuccess ? .unknown : .altered(name)
  }

  private static func certificateName(_ code: SecStaticCode) -> String? {
    var details: CFDictionary?
    let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
    guard SecCodeCopySigningInformation(code, flags, &details) == errSecSuccess,
      let info = details as? [CFString: Any],
      let certificate = (info[kSecCodeInfoCertificates] as? [SecCertificate])?.first
    else { return nil }
    return SecCertificateCopySubjectSummary(certificate) as String?
  }

  private static func meets(_ rule: String, _ code: SecStaticCode) -> Bool {
    var requirement: SecRequirement?
    guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess else {
      return false
    }
    return SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
  }
}
