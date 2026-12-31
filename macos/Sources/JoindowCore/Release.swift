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

/// Where new versions of Joindow are published.
public enum Release {
    public static let latest = URL(string: "https://api.github.com/repos/thanhphuchuynh/joindow/releases/latest")!
    /// Made from the number alone, so an answer can never send you to another site.
    public static func page(_ v: Version) -> URL { URL(string: "https://github.com/thanhphuchuynh/joindow/releases/tag/v\(v)")! }
    /// The version in GitHub's answer.
    public static func version(in answer: Data) -> Version? {
        struct Answer: Decodable { let tag_name: String, draft: Bool?, prerelease: Bool? }
        guard let a = try? JSONDecoder().decode(Answer.self, from: answer), a.draft != true, a.prerelease != true else { return nil }
        return Version(a.tag_name)
    }
}
