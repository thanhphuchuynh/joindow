import AppKit
import JoindowCore
import SwiftUI

/// Hold Shift, or the key chosen in Settings, and point at an app in the Dock to see its windows.
@MainActor
final class DockWindows {
    struct Item { let pid: pid_t, frame: CGRect }

    let panel = CardPanel()
    private var monitors: [Any] = []
    private var bounds: CGRect?, checkedBounds = Date.distantPast
    /// The app the pointer is resting on. It stays set after a click so the panel doesn't pop straight back.
    private var resting: pid_t?
    private var open: Item?, typable = false
    private var opening: Task<Void, Never>?, closing: Task<Void, Never>?

    static var enabled: Bool { UserDefaults.standard.object(forKey: "dockWindows") as? Bool ?? true }
    /// Where a window is, if it's in a group, and how to bring it forward.
    var place: (Win) -> String? = { _ in nil }, bring: (Win) -> Void = { $0.bringForward() }

    init() {
        let changed: (NSEvent) -> Void = { [weak self] e in MainActor.assumeIsolated { self?.shift = e.modifierFlags.contains(HoldKey.dock.flag) } }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: changed) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { changed($0); return $0 }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in MainActor.assumeIsolated { self?.opening?.cancel() } }) { monitors.append(m) }
        panel.onDismiss = { [weak self] in self?.open = nil; self?.watch() }
        panel.acceptsMouseMovedEvents = true
    }

    /// The running app whose Dock icon is at this point.
    func item(at p: CGPoint) -> Item? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.3)
        if Date().timeIntervalSince(checkedBounds) > 1 {
            checkedBounds = Date()
            let list = (AX.value(app, kAXChildrenAttribute) as? [AXUIElement])?.first { AX.value($0, kAXRoleAttribute) as? String == kAXListRole }
            bounds = list.flatMap(AX.frame)
        }
        guard let bounds, bounds.insetBy(dx: -4, dy: -4).contains(p) else { return nil }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(p.x), Float(p.y), &hit) == .success, let hit,
              AX.value(hit, kAXSubroleAttribute) as? String == kAXApplicationDockItemSubrole,
              let url = AX.value(hit, kAXURLAttribute) as? URL, let frame = AX.frame(hit) else { return nil }
        let path = url.resolvingSymlinksInPath().path
        guard let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.resolvingSymlinksInPath().path == path }) else { return nil }
        return Item(pid: running.processIdentifier, frame: frame)
    }

    /// The pointer only matters while Shift is held or a card is open. The rest of the time nothing runs.
    private var shift = false { didSet { if shift != oldValue { watch() } } }
    private var watching: Timer?
    private func watch() {
        let needed = Self.enabled && (shift || open != nil)
        if !needed { watching?.invalidate(); watching = nil; if resting != nil { rest(on: nil) }; return }
        moved()
        guard watching == nil else { return }
        watching = .scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.moved() } }
    }

    private func moved() {
        guard Self.enabled else { return }
        let p = Screen.pointer
        if let open {
            // Stay open over the icon, the panel and the gap between them.
            let card = Screen.flip(panel.cardFrame)
            let safe = card.insetBy(dx: -12, dy: -12).contains(p) || open.frame.insetBy(dx: -4, dy: -12).contains(p)
            if safe { closing?.cancel(); closing = nil }
            else if closing == nil {
                closing = Task { try? await Task.sleep(for: .seconds(0.35)); if !Task.isCancelled { self.closing = nil; self.panel.dismiss() } }
            }
            if card.contains(p) {
                if typable, !panel.isKeyWindow { panel.makeKey() }   // so typing filters
                return
            }
        }
        // Shift opens the card. After that it follows the pointer from app to app, so Shift can be let go.
        guard open != nil || shift else { return rest(on: nil) }
        // Ask the Dock only when the pointer is close to a screen edge, and not on every event.
        guard let screen = NSScreen.screens.first(where: { Screen.flip($0.frame).contains(p) }).map({ Screen.flip($0.frame) }),
              p.y > screen.maxY - 160 || p.x < screen.minX + 160 || p.x > screen.maxX - 160 else { return rest(on: nil) }
        rest(on: item(at: p))
    }

    private func rest(on item: Item?) {
        guard item?.pid != resting else { return }
        resting = item?.pid
        opening?.cancel()
        guard let item, item.pid != open?.pid else { return }
        opening = Task {
            try? await Task.sleep(for: .seconds(0.05))   // only passing over it isn't enough
            if !Task.isCancelled { self.show(item) }
        }
    }

    func show(_ item: Item) {
        guard let app = NSRunningApplication(processIdentifier: item.pid) else { return }
        let model = DockModel(app: app, wins: Windows.all(of: item.pid), place: place)
        model.onPick = { [weak self] win in self?.panel.dismiss(); self?.bring(win) }
        model.onEmpty = { [weak self] in self?.panel.dismiss() }
        closing?.cancel(); closing = nil
        panel.show(DockView(model: model), near: Screen.flip(item.frame), side: .dock, key: false)
        panel.onKey = { [weak model] in model?.key($0) ?? false }
        typable = model.needsFilter
        open = item
        watch()
        Task { await model.takePictures() }
    }
}

extension DockWindows {
    /// Where an app's icon is.
    func testItem(_ pid: pid_t) -> Item? { icons().first { $0.pid == pid } }
    func icons() -> [Item] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first,
              let list = (AX.value(AXUIElementCreateApplication(dock.processIdentifier), kAXChildrenAttribute) as? [AXUIElement])?.first(where: { AX.value($0, kAXRoleAttribute) as? String == kAXListRole }) else { return [] }
        return (AX.value(list, kAXChildrenAttribute) as? [AXUIElement] ?? []).compactMap(AX.frame).compactMap { item(at: CGPoint(x: $0.midX, y: $0.midY)) }
    }

    /// For development: looks up every running app's icon by position and checks the right app comes back.
    func selfTest() -> (apps: Int, right: Int) {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first,
              let list = (AX.value(AXUIElementCreateApplication(dock.processIdentifier), kAXChildrenAttribute) as? [AXUIElement])?.first(where: { AX.value($0, kAXRoleAttribute) as? String == kAXListRole }),
              let icons = AX.value(list, kAXChildrenAttribute) as? [AXUIElement] else { return (0, 0) }
        var apps = 0, right = 0
        for icon in icons {
            guard let url = AX.value(icon, kAXURLAttribute) as? URL, let frame = AX.frame(icon),
                  let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().path }) else { continue }
            apps += 1
            if item(at: CGPoint(x: frame.midX, y: frame.midY))?.pid == app.processIdentifier { right += 1 }
        }
        return (apps, right)
    }
}

@MainActor
enum Relaunch {
    static func now() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The path is passed as an argument, never as part of the script.
        p.arguments = ["-c", "n=0; while kill -0 \"$1\" 2>/dev/null && [ $n -lt 100 ]; do sleep 0.1; n=$((n+1)); done; /usr/bin/open \"$0\"", Bundle.main.bundlePath, String(getpid())]
        try? p.run()
        NSApp.terminate(nil)
    }
}

@MainActor
final class DockModel: ObservableObject {
    struct Entry: Identifiable { let id: Int, win: Win, note: String; var picture: NSImage? }

    let app: NSRunningApplication, canPicture = CGPreflightScreenCaptureAccess()
    @Published var entries: [Entry]
    @Published var query = ""
    @Published var hover: Int?
    var onPick: (Win) -> Void = { _ in }, onEmpty: () -> Void = {}

    /// Last pictures, so a card opens with something to show while fresh ones are taken.
    private static var recent: [String: NSImage] = [:]
    private func key(_ w: Win) -> String { "\(w.pid) \(w.title)" }

    init(app: NSRunningApplication, wins: [Win], place: (Win) -> String? = { _ in nil }) {
        self.app = app
        entries = []
        entries = wins.enumerated().map { Entry(id: $0.offset, win: $0.element, note: place($0.element) ?? ($0.element.minimized ? "In the Dock" : "Open"), picture: Self.recent[key($0.element)]) }
    }
    private static var askedBefore = false
    @Published var asked = DockModel.askedBefore
    func allowPictures() {
        if asked { return Relaunch.now() }
        Self.askedBefore = true
        asked = true
        if !CGRequestScreenCaptureAccess() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) }
    }
    var shown: [Entry] { entries.filter { query.isEmpty || $0.win.name.localizedCaseInsensitiveContains(query) } }
    var columns: Int { min(max(entries.count, 1), entries.count == 5 || entries.count == 6 ? 3 : 4) }
    var needsFilter: Bool { entries.count > 8 }

    /// A tile appearing under no pointer also reports "not hovering", which mustn't clear a choice made with the keyboard.
    private var pointed: Int?
    func point(at id: Int, _ on: Bool) {
        if on { pointed = id; hover = id } else if pointed == id { pointed = nil; if hover == id { hover = nil } }
    }

    func takePictures() async {
        let wins = entries.map(\.win), images = await Windows.pictures(of: wins)
        if Self.recent.count > 40 { Self.recent = [:] }
        for (i, image) in images {
            Self.recent[key(wins[i])] = image
            if let at = entries.firstIndex(where: { $0.id == i }) { entries[at].picture = image }
        }
    }

    func close(_ entry: Entry) {
        guard let button = AX.value(entry.win.element, kAXCloseButtonAttribute), CFGetTypeID(button) == AXUIElementGetTypeID() else { return }
        AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
        Task {
            try? await Task.sleep(for: .seconds(0.45))
            // Still there? It's probably asking whether to save, so show it.
            if Windows.all(of: entry.win.pid).contains(where: { $0.same(entry.win) }) { return onPick(entry.win) }
            entries.removeAll { $0.id == entry.id }
            if entries.isEmpty { onEmpty() }
        }
    }

    /// Arrow keys and Return, when opened from the keyboard.
    func key(_ event: NSEvent) -> Bool {
        let list = shown, at = list.firstIndex { $0.id == hover }
        func go(_ step: Int) -> Bool { if !list.isEmpty { hover = list[max(0, min(list.count - 1, (at ?? -1) + (at == nil ? 1 : step)))].id }; return true }
        switch event.keyCode {
        case 123 where query.isEmpty: return go(-1)
        case 124 where query.isEmpty: return go(1)
        case 125: return go(columns)
        case 126: return go(-columns)
        case 36: if let pick = at.map({ list[$0] }) ?? list.first { onPick(pick.win) }; return true
        default: return false
        }
    }
}

struct DockView: View {
    @ObservedObject var model: DockModel
    private let tile = CGSize(width: 196, height: 122)

    var body: some View {
        VStack(spacing: 8) {
            if model.needsFilter {
                TextField("Filter windows", text: $model.query).textFieldStyle(.plain).padding(.horizontal, 14).frame(width: 260, height: 34)
                    .background(.primary.opacity(0.09), in: Capsule())
            }
            if model.entries.isEmpty { Text("\(model.app.localizedName ?? "This app") has no open windows").foregroundStyle(.primary.opacity(0.8)).padding(.horizontal, 10).frame(height: 40) }
            else if model.shown.isEmpty { Text("No matching window").foregroundStyle(.primary.opacity(0.72)).frame(height: 60) }
            if model.entries.count > 12 { ScrollView { grid }.frame(height: 470) } else { grid }
            if !model.canPicture, !model.entries.isEmpty {
                // macOS gives this permission only to a fresh start, so offer one after asking.
                Button { model.allowPictures() } label: {
                    Label(model.asked ? "Turned it on? Restart Joindow to finish" : "Turn on window previews", systemImage: model.asked ? "arrow.clockwise" : "eye").font(.callout.weight(.medium)).padding(.horizontal, 14).frame(height: 30)
                        .background(.primary.opacity(0.09), in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain).padding(.bottom, 4)
            }
        }
        .padding(10)
        .frame(minWidth: 0)
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(tile.width + 12), spacing: 2), count: model.columns), spacing: 2) {
            ForEach(model.shown) { cell($0) }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func cell(_ entry: DockModel.Entry) -> some View {
        let on = model.hover == entry.id
        return Button { model.onPick(entry.win) } label: {
            VStack(spacing: 7) {
                ZStack {
                    if let image = entry.picture {
                        Image(nsImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                    } else { blank(entry) }
                }
                .frame(width: tile.width, height: tile.height)
                .scaleEffect(on ? 1.02 : 1)
                VStack(spacing: 1) {
                    Text(entry.win.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text(entry.note).font(.system(size: 12)).foregroundStyle(.primary.opacity(0.72))
                }
                .frame(width: tile.width - 8)
            }
            .padding(6).padding(.bottom, 2).contentShape(Rectangle())
            .modifier(SoftHighlight(on: on, radius: 16))
            .animation(.spring(duration: 0.25, bounce: 0.3), value: on)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topLeading) {
            if on {
                Button { model.close(entry) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white).frame(width: 22, height: 22).background(.black.opacity(0.6), in: Circle()).contentShape(Circle()) }
                    .buttonStyle(.plain).padding(4).help("Close window").accessibilityLabel("Close \(entry.win.name)")
            }
        }
        .onHover { model.point(at: entry.id, $0) }
        .accessibilityLabel(entry.win.name)
    }

    /// A little window in the real one's shape, for when there's no picture.
    private func blank(_ entry: DockModel.Entry) -> some View {
        let w = max(entry.win.frame.width, 1), h = max(entry.win.frame.height, 1), scale = min(tile.width / w, tile.height / h)
        return VStack(spacing: 0) {
            HStack(spacing: 4) { ForEach(0..<3, id: \.self) { _ in Circle().fill(.primary.opacity(0.22)).frame(width: 5, height: 5) }; Spacer() }.padding(.horizontal, 7).frame(height: 14).background(.primary.opacity(0.10))
            ZStack {
                if let icon = model.app.icon { Image(nsImage: icon).resizable().frame(width: 44, height: 44).opacity(entry.win.minimized ? 0.6 : 1) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(.primary.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.primary.opacity(0.18)) }
        .frame(width: max(110, w * scale), height: max(80, h * scale))
    }
}
