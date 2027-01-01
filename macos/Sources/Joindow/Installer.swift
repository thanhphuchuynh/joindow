import AppKit
import JoindowCore

/// Downloads a new version, makes sure it's genuine and puts it where this one is. Nothing changes until all of that went well.
enum Installer {
    enum Problem: LocalizedError {
        case place, download, fake, damaged, system(String), replace
        var errorDescription: String? {
            switch self {
            case .place: "Move Joindow to your Applications folder first"
            case .download: "Couldn’t download it. Try again in a while"
            case .fake: "The download isn’t signed by Joindow, so it wasn’t installed"
            case .damaged: "The download is damaged, so it wasn’t installed"
            case .system(let v): "It needs macOS \(v) or later"
            case .replace: "macOS didn’t let Joindow replace itself"
            }
        }
    }

    static func install(_ v: Version, over app: URL = Bundle.main.bundleURL) async throws {
        let files = FileManager.default
        // Opened straight from the download, macOS runs a hidden copy that can't be replaced.
        guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"), files.isWritableFile(atPath: app.deletingLastPathComponent().path),
              let room = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { throw Problem.place }
        defer { try? files.removeItem(at: room) }

        let signature = try await get(Release.signature(v), atMost: 1000), zip = try await get(Release.app(v), atMost: 100_000_000)
        guard Release.genuine(zip, signature, v) else { throw Problem.fake }

        let packed = room.appendingPathComponent("Joindow.zip"), open = room.appendingPathComponent("open"), new = open.appendingPathComponent("Joindow.app")
        do { try zip.write(to: packed) } catch { throw Problem.replace }
        guard await run("/usr/bin/ditto", ["-x", "-k", packed.path, open.path]),
              let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier, (info["CFBundleShortVersionString"] as? String).flatMap(Version.init) == v, whole(new) else { throw Problem.damaged }
        if let needs = info["LSMinimumSystemVersion"] as? String, let least = Version(needs) {
            let o = ProcessInfo.processInfo.operatingSystemVersion
            if let now = Version("\(o.majorVersion).\(o.minorVersion).\(o.patchVersion)"), now < least { throw Problem.system(needs) }
        }
        do { _ = try files.replaceItemAt(app, withItemAt: new, options: .usingNewMetadataOnly) } catch { throw Problem.replace }
    }

    private static func get(_ url: URL, atMost most: Int) async throws -> Data {
        let session = Updates.session(); defer { session.finishTasksAndInvalidate() }
        guard let (file, answer) = try? await session.download(for: Updates.request(url, wait: 60)) else { throw Problem.download }
        defer { try? FileManager.default.removeItem(at: file) }
        guard (answer as? HTTPURLResponse)?.statusCode == 200, let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= most,
              let data = try? Data(contentsOf: file) else { throw Problem.download }
        return data
    }

    /// Nothing in the app was changed after it was signed.
    private static func whole(_ app: URL) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode), nil) == errSecSuccess
    }

    private static func run(_ tool: String, _ arguments: [String]) async -> Bool {
        await withCheckedContinuation { c in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = arguments
            p.terminationHandler = { c.resume(returning: $0.terminationStatus == 0) }
            do { try p.run() } catch { p.terminationHandler = nil; c.resume(returning: false) }
        }
    }
}
