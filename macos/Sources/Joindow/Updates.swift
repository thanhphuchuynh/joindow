import AppKit
import JoindowCore

/// Asks GitHub once a day whether there's a newer Joindow. It's the only thing Joindow uses the internet for:
/// it says nothing about you or your Mac, and downloads nothing by itself.
@MainActor
final class Updates: ObservableObject {
    enum State: Equatable { case idle, looking, newest, found(Version), failed }
    static let shared = Updates(), setting = "checkForUpdates"
    static var on: Bool { UserDefaults.standard.object(forKey: setting) as? Bool ?? true }
    @Published var state = State.idle
    var mine = Version(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
    private var timer: Timer?, looking: Task<Void, Never>?
    private static let last = "lastUpdateCheck", told = "toldAboutVersion"

    var found: Version? { if case .found(let v) = state { v } else { nil } }

    func start() {
        timer = .scheduledTimer(withTimeInterval: 1800, repeats: true) { _ in MainActor.assumeIsolated { Updates.shared.daily() } }
        timer?.tolerance = 300
        // Not while the Mac is busy starting up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self.daily() }
    }

    private func daily() {
        let since = Date().timeIntervalSince(UserDefaults.standard.object(forKey: Self.last) as? Date ?? .distantPast)
        // Joindow forgets what it found when it quits, so it also looks again after that.
        guard Self.on, looking == nil, !(0..<86400).contains(since) || state == .idle && !(0..<3600).contains(since) else { return }
        check { [weak self] in
            guard let self, let v = self.found, UserDefaults.standard.string(forKey: Self.told) != v.description else { return }
            UserDefaults.standard.set(v.description, forKey: Self.told)
            Toast.show("Joindow \(v) is out", button: "See it") { self.open() }
        }
    }

    func check(then: @escaping () -> Void = {}) {
        guard looking == nil else { return }
        let before = state
        state = .looking
        looking = Task {
            let answer = await Self.ask()
            looking = nil
            if let answer, let mine {
                UserDefaults.standard.set(Date(), forKey: Self.last)
                state = answer > mine ? .found(answer) : .newest
            } else if case .found = before { state = before } else { state = .failed }
            then()
        }
    }

    private static func ask() async -> Version? {
        let how = URLSessionConfiguration.ephemeral
        how.httpShouldSetCookies = false
        let session = URLSession(configuration: how)
        defer { session.finishTasksAndInvalidate() }
        var r = URLRequest(url: Release.latest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        // Without these, macOS adds its own version and your languages.
        r.setValue("Joindow", forHTTPHeaderField: "User-Agent")
        r.setValue("en", forHTTPHeaderField: "Accept-Language")
        guard let (data, answer) = try? await session.data(for: r), (answer as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return Release.version(in: data)
    }

    func open() { if let found { NSWorkspace.shared.open(Release.page(found)) } }

    /// For development: `--update-test 0.1.0` asks as if this were that version.
    func test(as version: String) async -> String {
        mine = Version(version)
        await withCheckedContinuation { c in check { c.resume() } }
        return "\(state) \(found.map { Release.page($0).absoluteString } ?? "")"
    }
}
