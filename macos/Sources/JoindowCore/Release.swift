import CryptoKit
import Foundation

/// A version such as 0.2.1. Anything else in its name makes it no version at all.
public struct Version: Comparable, CustomStringConvertible, Sendable {
    public let parts: [Int]
    public init?(_ s: String) {
        let s = s.hasPrefix("v") ? s.dropFirst() : Substring(s), found = s.split(separator: ".", omittingEmptySubsequences: false)
        let parts = found.compactMap { $0.count < 6 && $0.allSatisfy { $0.isASCII && $0.isNumber } ? Int($0) : nil }
        guard (1...4).contains(found.count), parts.count == found.count else { return nil }
        self.parts = parts
    }
    public var description: String { parts.map(String.init).joined(separator: ".") }
    private func part(_ i: Int) -> Int { i < parts.count ? parts[i] : 0 }
    public static func < (a: Version, b: Version) -> Bool {
        for i in 0..<4 where a.part(i) != b.part(i) { return a.part(i) < b.part(i) }
        return false
    }
    public static func == (a: Version, b: Version) -> Bool { !(a < b) && !(b < a) }
}

/// Where new versions of Joindow are published, and how to tell that one is genuine.
public enum Release {
    #if UPDATE_TEST
    // A pretend GitHub on this Mac, with a key of its own. Only for trying an update out, never in a real build.
    static let site = "http://localhost:8471/releases"
    public static let latest = URL(string: "http://localhost:8471/latest")!
    static let key = ProcessInfo.processInfo.environment["JOINDOW_TEST_KEY"] ?? ""
    #else
    static let site = "https://github.com/thanhphuchuynh/joindow/releases"
    public static let latest = URL(string: "https://api.github.com/repos/thanhphuchuynh/joindow/releases/latest")!
    /// The other half is only on the Mac that makes the releases, so getting into the GitHub account isn't enough to send out an update.
    static let key = "pXGXPYukZ9toiJImni5KF3unvyNJuI9OijcHFogGqp0="
    #endif

    // Made from the number alone, so an answer can never send you to another site.
    public static func page(_ v: Version) -> URL { URL(string: "\(site)/tag/v\(v)")! }
    public static func app(_ v: Version) -> URL { URL(string: "\(site)/download/v\(v)/Joindow.zip")! }
    public static func signature(_ v: Version) -> URL { URL(string: "\(site)/download/v\(v)/Joindow.zip.sig")! }

    /// The version in GitHub's answer.
    public static func version(in answer: Data) -> Version? {
        struct Answer: Decodable { let tag_name: String, draft: Bool?, prerelease: Bool? }
        guard let a = try? JSONDecoder().decode(Answer.self, from: answer), a.draft != true, a.prerelease != true else { return nil }
        return Version(a.tag_name)
    }

    /// What is signed. The version is part of it, so an old release can't be passed off as a new one.
    public static func message(_ v: Version, _ zip: Data) -> Data { Data("Joindow \(v) \(SHA256.hash(data: zip).map { String(format: "%02x", $0) }.joined())".utf8) }
    public static func genuine(_ zip: Data, _ signature: Data, _ v: Version, key: String? = nil) -> Bool {
        guard let raw = Data(base64Encoded: key ?? Self.key), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
              let text = String(data: signature, encoding: .utf8), let signed = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        return key.isValidSignature(signed, for: message(v, zip))
    }
}
