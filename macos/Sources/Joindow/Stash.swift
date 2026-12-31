import AppKit
import SwiftUI

/// Where Joindow keeps its own files.
enum Store {
    static let folder: URL = {
        // Tests keep theirs apart from the real ones.
        let test = CommandLine.arguments.contains { $0.hasSuffix("-test") }
        let base = test ? FileManager.default.temporaryDirectory.appendingPathComponent("Joindow-test") : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Joindow")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return base
    }()
    static func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? { (try? Data(contentsOf: folder.appendingPathComponent(name))).flatMap { try? JSONDecoder().decode(type, from: $0) } }
    static func write(_ value: some Encodable, _ name: String) {
        let url = folder.appendingPathComponent(name)
        guard let data = try? JSONEncoder().encode(value), (try? data.write(to: url, options: .atomic)) != nil else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// macOS gives every minimised window its own place in the Dock. To have one for a whole group, the group's windows
/// wait just past the edge of the screen while a single window of ours is minimised in their place.
///
/// They must never get lost there, so where each one belongs is written down first. If Joindow quits, crashes or is
/// forced to quit, a small helper puts them back. If an app is reopened with its window still at the edge, so does Joindow.
enum Stash {
    struct Item: Codable, Equatable { let pid: pid_t, bundle: String?, title: String, x: Double, y: Double, w: Double, h: Double, date: Date }
    private static let name = "stash.json"

    static var items: [Item] { Store.read([Item].self, name) ?? [] }

    /// The rightmost screen has nothing beside it, so its lower right corner is out of the way.
    static var corner: CGPoint {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &n)
        let last = ids.prefix(Int(n)).map(CGDisplayBounds).max { $0.maxX < $1.maxX } ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return CGPoint(x: last.maxX - 1, y: last.maxY - 1)
    }
    /// macOS may keep a strip of the window on screen.
    static func parked(_ r: CGRect) -> Bool { r.minX >= corner.x - 60 }

    static func add(_ wins: [(win: Win, home: CGRect)]) {
        let new = wins.map { Item(pid: $0.win.pid, bundle: $0.win.app?.bundleIdentifier, title: $0.win.title, x: $0.home.minX, y: $0.home.minY, w: $0.home.width, h: $0.home.height, date: Date()) }
        Store.write(items + new, name)
        watch()
    }
    static func remove(_ wins: [Win]) {
        var left = items
        for w in wins { if let i = left.firstIndex(where: { $0.pid == w.pid && $0.title == w.title }) ?? left.firstIndex(where: { $0.pid == w.pid }) { left.remove(at: i) } }
        Store.write(left, name)
        if left.isEmpty { helper?.terminate(); helper = nil }
    }

    /// Puts back any window that's still at the edge. `bundle` limits it to one app that was just reopened.
    static func rescue(_ bundle: String? = nil) {
        var left: [Item] = []
        for item in items where Date().timeIntervalSince(item.date) < 30 * 86400 {
            // A running app's window may be there on purpose, with its group in the Dock.
            if let bundle, item.bundle != bundle || kill(item.pid, 0) == 0 { left.append(item); continue }
            let pids = item.bundle.map { NSRunningApplication.runningApplications(withBundleIdentifier: $0).map(\.processIdentifier) } ?? [item.pid]
            let lost = (pids.isEmpty && item.bundle == nil ? [item.pid] : pids).flatMap(Windows.all).filter { parked($0.frame) }
            guard let win = lost.first(where: { $0.title == item.title }) ?? lost.first(where: { abs($0.frame.width - item.w) < 5 && abs($0.frame.height - item.h) < 5 }) ?? lost.first else {
                // Its app isn't running, so remember the window for when it is.
                if pids.isEmpty { left.append(item) }
                continue
            }
            AX.setFrame(win.element, CGRect(x: item.x, y: item.y, width: item.w, height: item.h))
        }
        Store.write(left, name)
    }

    // MARK: The helper

    nonisolated(unsafe) private static var helper: Process?
    static var watching: pid_t? { helper?.isRunning == true ? helper?.processIdentifier : nil }

    private static func watch() {
        guard watching == nil, let me = Bundle.main.executableURL else { return }
        let p = Process()
        p.executableURL = me
        p.arguments = ["--guard", String(getpid())] + (Store.folder.lastPathComponent == "Joindow-test" ? ["--of-test"] : [])
        try? p.run()
        helper = p
    }

    /// The helper's whole life: wait for Joindow to end, then put the windows back.
    static func guardProcess(_ pid: pid_t) -> Never {
        let done = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        done.setEventHandler { rescue(); exit(0) }
        done.resume()
        if kill(pid, 0) != 0 { rescue(); exit(0) }   // it ended before we started watching
        withExtendedLifetime(done) { dispatchMain() }
    }
}

/// The one window that stands in the Dock for a whole group.
@MainActor
final class DockTile: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private var onOpen: () -> Void

    /// `frame` counts from the top left.
    init(title: String, frame: CGRect, picture: some View, onOpen: @escaping () -> Void) {
        window = NSWindow(contentRect: Screen.flip(frame), styleMask: [.borderless, .miniaturizable], backing: .buffered, defer: false)
        self.onOpen = onOpen
        super.init()
        window.title = title
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.appearance = Look.current.appearance
        window.contentView = NSHostingView(rootView: picture)
        window.setFrame(Screen.flip(frame), display: true)
        window.delegate = self
    }

    var isMinimised: Bool { window.isMiniaturized }
    var number: Int { window.windowNumber }
    /// Covers the real windows with their picture.
    func cover() { window.orderFrontRegardless(); window.displayIfNeeded() }
    func drop() { window.miniaturize(nil) }
    /// Rises from the Dock, then calls `onOpen`. Clicking it in the Dock does the same.
    func open() { if window.isMiniaturized { window.deminiaturize(nil) } else { onOpen() } }
    func remove() { window.delegate = nil; onOpen = {}; window.orderOut(nil); window.contentView = nil }
    func windowDidDeminiaturize(_ notification: Notification) { onOpen() }
}

/// What the group looks like while it's on its way to the Dock.
struct GroupPicture: View {
    let cells: [(id: Int, rect: CGRect)], pictures: [Int: NSImage], icons: [Int: NSImage]
    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.regularMaterial)
            RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.white.opacity(0.35))
            RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.8), lineWidth: 2)
            ForEach(cells, id: \.id) { cell in
                ZStack {
                    if let picture = pictures[cell.id] { Image(nsImage: picture).resizable() } else {
                        Rectangle().fill(.background)
                        if let icon = icons[cell.id] { Image(nsImage: icon).resizable().frame(width: 96, height: 96) }
                    }
                }
                .frame(width: cell.rect.width, height: cell.rect.height)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .offset(x: cell.rect.minX, y: cell.rect.minY)
            }
        }
        .ignoresSafeArea()
    }
}
