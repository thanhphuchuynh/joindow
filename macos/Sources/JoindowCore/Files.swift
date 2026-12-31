import Foundation
import UniformTypeIdentifiers

public struct EditError: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

public enum FileKind: Sendable {
    case photo, video, pdf

    public init?(_ url: URL) {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return nil }
        if type.conforms(to: .pdf) { self = .pdf }
        else if type.conforms(to: .image), !type.conforms(to: .svg) { self = .photo }
        else if type.conforms(to: .movie) { self = .video }
        else { return nil }
    }
}

public enum Output {
    /// A free name next to the original: "Photo small.jpg", then "Photo small 2.jpg".
    public static func destination(for source: URL, suffix: String = "", ext: String? = nil) -> URL {
        let folder = source.deletingLastPathComponent()
        let base = source.deletingPathExtension().lastPathComponent + (suffix.isEmpty ? "" : " " + suffix)
        let ext = ext ?? source.pathExtension
        var url = folder.appendingPathComponent("\(base).\(ext)"), n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }

    /// Writes to a temporary file first, so a failed edit never leaves half a file behind.
    /// Moving fails if the name is taken, so nothing is ever overwritten.
    static func save(for source: URL, suffix: String = "", ext: String? = nil, _ write: (URL) async throws -> Void) async throws -> URL {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("Joindow-" + UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let temp = folder.appendingPathComponent("out." + (ext ?? source.pathExtension))
        try await write(temp)
        try Task.checkCancellation()
        let final = destination(for: source, suffix: suffix, ext: ext)
        try fm.moveItem(at: temp, to: final)
        return final
    }

    /// Saves several files in a new folder next to the original: "Quote pages/Quote 1.pdf".
    static func saveFolder(for source: URL, suffix: String, ext: String, count: Int, _ write: (Int, URL) async throws -> Void) async throws -> URL {
        let fm = FileManager.default, name = source.deletingPathExtension().lastPathComponent
        let folder = fm.temporaryDirectory.appendingPathComponent("Joindow-" + UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        for i in 0..<count {
            try Task.checkCancellation()
            // "01" before "10", so they stay in order everywhere.
            try await write(i, folder.appendingPathComponent("\(name) \(String(repeating: "0", count: String(count).count - String(i + 1).count))\(i + 1).\(ext)"))
        }
        let parent = source.deletingLastPathComponent()
        var final = parent.appendingPathComponent("\(name) \(suffix)"), n = 2
        while fm.fileExists(atPath: final.path) { final = parent.appendingPathComponent("\(name) \(suffix) \(n)"); n += 1 }
        try fm.moveItem(at: folder, to: final)
        return final
    }

    public static func size(of url: URL) -> Int {
        var isFolder: ObjCBool = false
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else { return (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0 }
        return (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil))?.reduce(0) { $0 + size(of: $1) } ?? 0
    }
}
