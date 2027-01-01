import AppKit
import JoindowCore

/// Asks GitHub once a day whether there's a newer Joindow, and installs it when you say so. It's the only thing Joindow
/// uses the internet for, and it says nothing about you or your Mac.
@MainActor
final class Updates: ObservableObject {
    enum State: Equatable { case idle, looking, newest, found(Version), failed }
    static let shared = Updates(), setting = "checkForUpdates", alone = "installUpdates"
    static var on: Bool { UserDefaults.standard.object(forKey: setting) as? Bool ?? true }
    @Published var state = State.idle
    /// It's being downloaded and put in place, and why that didn't work the last time.
    @Published private(set) var installing = false
    @Published private(set) var problem: String?
    var mine = Version(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
    /// Why Joindow can't restart right now, and whether nobody would notice if it did.
    var busy: () -> String? = { nil }, unused: () -> Bool = { true }
    private var timer: Timer?, looking: Task<Void, Never>?
    private static let last = "lastUpdateCheck", told = "toldAboutVersion", before = "updatedFrom"

    var found: Version? { if case .found(let v) = state { v } else { nil } }

    func start() {
        timer = .scheduledTimer(withTimeInterval: 1800, repeats: true) { _ in MainActor.assumeIsolated { Updates.shared.daily() } }
        timer?.tolerance = 300
        // Not while the Mac is busy starting up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self.daily() }
    }

    private func daily() {
        let since = Date().timeIntervalSince(UserDefaults.standard.object(forKey: Self.last) as? Date ?? .distantPast)
        guard Self.on, looking == nil, !installing else { return }
        // Joindow forgets what it found when it quits, so it also looks again after that.
        guard !(0..<86400).contains(since) || state == .idle && !(0..<3600).contains(since) else { return tell() }
        check { [weak self] in self?.tell() }
    }

    private func tell() {
        guard let v = found else { return }
        // By itself only when there's no group and nothing of Joindow's is open. Otherwise it asks once, and keeps trying.
        if UserDefaults.standard.bool(forKey: Self.alone), problem == nil, unused(), busy() == nil { return install(asked: false) }
        guard UserDefaults.standard.string(forKey: Self.told) != v.description else { return }
        UserDefaults.standard.set(v.description, forKey: Self.told)
        Toast.show("Joindow \(v) is out", button: "Update") { self.install() }
    }

    func check(then: @escaping () -> Void = {}) {
        guard looking == nil, !installing else { return }
        let before = state
        state = .looking
        looking = Task {
            let answer = await Self.ask()
            looking = nil
            if let answer, let mine {
                UserDefaults.standard.set(Date(), forKey: Self.last)
                let now = answer > mine ? State.found(answer) : .newest
                if now != before { problem = nil }
                state = now
            } else if case .found = before { state = before } else { state = .failed }
            then()
        }
    }

    /// Puts the new version in place of this one and opens it. Your groups come back by themselves.
    func install(asked: Bool = true) {
        guard let v = found, !installing else { return }
        if let why = busy() { if asked { Toast.show(why) }; return }
        installing = true
        problem = nil
        if asked { Toast.show("Updating Joindow…") }
        Task {
            do {
                try await Installer.install(v)
                // Something may have started while it was downloading.
                while busy() != nil { try? await Task.sleep(for: .seconds(1)) }
                UserDefaults.standard.set(mine?.description, forKey: Self.before)
                Relaunch.now()
            } catch {
                installing = false
                problem = error.localizedDescription
                Toast.show("Couldn’t update Joindow. \(error.localizedDescription)", button: "Download") { self.open() }
            }
        }
    }

    /// The version this one replaced, the first time it's opened.
    func justUpdated() -> Bool {
        guard let old = UserDefaults.standard.string(forKey: Self.before) else { return false }
        UserDefaults.standard.removeObject(forKey: Self.before)
        return Version(old) != mine
    }

    nonisolated static func session() -> URLSession {
        let how = URLSessionConfiguration.ephemeral
        how.httpShouldSetCookies = false
        how.timeoutIntervalForResource = 600
        return URLSession(configuration: how)
    }
    nonisolated static func request(_ url: URL, wait: Double = 15) -> URLRequest {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: wait)
        // Without these, macOS adds its own version and your languages.
        r.setValue("Joindow", forHTTPHeaderField: "User-Agent")
        r.setValue("en", forHTTPHeaderField: "Accept-Language")
        return r
    }
    private static func ask() async -> Version? {
        let session = session(); defer { session.finishTasksAndInvalidate() }
        guard let (data, answer) = try? await session.data(for: request(Release.latest)), (answer as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return Release.version(in: data)
    }

    /// For development: `--install-test` updates right away, as if you had clicked.
    func installNow() async {
        await withCheckedContinuation { c in check { c.resume() } }
        install()
        while installing { try? await Task.sleep(for: .milliseconds(100)) }
        print("not updated: \(problem ?? "\(state)")")
        exit(1)
    }

    func open() { if let found { NSWorkspace.shared.open(Release.page(found)) } }

    /// For development: `--update-test 0.1.0` asks as if this were that version, and changes nothing.
    func test(as version: String) async -> String {
        mine = Version(version)
        await withCheckedContinuation { c in check { c.resume() } }
        return "\(state) \(found.map { Release.page($0).absoluteString } ?? "")"
    }
}
