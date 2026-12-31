import AppKit
import JoindowCore
import SwiftUI

/// Moves other apps' windows off the main thread. While one move is running, newer ones replace the waiting one,
/// so dragging a bar never falls behind.
final class Mover: @unchecked Sendable {
    typealias Job = (frames: [(AXUIElement, CGRect)], done: (@Sendable () -> Void)?)
    private let queue = DispatchQueue(label: "joindow.windows", qos: .userInteractive), lock = NSLock()
    private var waiting: Job?, running = false
    /// Sizes already asked for during a live drag. Setting only the position is much quicker for most apps.
    private var sizes: [(AXUIElement, CGSize)] = []

    func move(_ frames: [(AXUIElement, CGRect)], done: (@Sendable () -> Void)? = nil) {
        lock.lock(); defer { lock.unlock() }
        // A replaced job's callback must not be lost.
        let earlier = waiting?.done
        // Nor its moves of other windows, which may belong to another group.
        let others = waiting?.frames.filter { old in !frames.contains { CFEqual($0.0, old.0) } } ?? []
        waiting = (others + frames, earlier == nil ? done : { earlier?(); done?() })
        if !running { running = true; queue.async { self.work() } }
    }

    private func work() {
        while true {
            lock.lock()
            guard let job = waiting else { running = false; lock.unlock(); return }
            waiting = nil
            lock.unlock()
            // A slow app mustn't hold up the others, so each app gets its own thread.
            let apps = Array(Dictionary(grouping: job.frames) { f in var pid: pid_t = 0; AXUIElementGetPid(f.0, &pid); return pid }.values)
            let live = job.done == nil, known = live ? sizes : []
            DispatchQueue.concurrentPerform(iterations: apps.count) { i in
                for (e, r) in apps[i] {
                    if known.contains(where: { CFEqual($0.0, e) && $0.1 == r.size }) { AX.setOrigin(e, r.origin) } else { AX.setFrame(e, r) }
                }
            }
            sizes = live ? job.frames.map { ($0.0, $0.1.size) } : []
            job.done?()
        }
    }
}

/// Joins other apps' windows and keeps them together, so they act as one large window.
@MainActor
final class FitWindows {
    final class Group {
        var tiles: TileGroup, wins: [Int: Win]
        /// Where each window really ended up, which can differ from where it was asked to go.
        var actual: [Int: CGRect] = [:]
        /// The system's number for each window. Looking windows up by number never waits for a busy app.
        var numbers: [Int: Int] = [:]
        /// A change has to look the same twice before it counts, so animations aren't mistaken for the result.
        var seen: [Int: CGRect] = [:], seenAt = Date.distantPast
        /// Windows that were on screen beside the whole group. When one of the group's goes away, these don't take its place.
        var others: Set<Int> = []
        var missingSince: Date?, lastDeepLook = Date.distantPast
        /// The size to go back to after filling the screen.
        var restore: CGRect?
        /// The front window the others were last raised for, and how often. Some windows always stay in front,
        /// so it's tried only a few times. `order` is what was in front of its last window, and since when.
        var raisedFor: Int?, tries = 0, order: [Int] = [], orderedAt = Date.distantPast
        /// The window that was chosen while the group was in the Dock.
        var chosen: Int?
        let plate = PlatePanel()
        var settling = false, corrections = 0
        /// Its glass or a window is being dragged, so windows lagging behind don't count as changes made by hand.
        var held = false
        /// Waiting for an app to answer. Nothing else is asked until it does.
        var looking = false
        /// In the Dock. `tile` is the item there, and `left` is set once you've moved on to another window.
        /// What the screen looked like when everything was last found in order. While that stays the same there's nothing to do.
        var calm: Windows.Snapshot?
        var asleep = false, tile: DockTile?, left = false, homes: [Int: CGRect] = [:]
        /// Where a drag of the glass began.
        var start = CGRect.zero, first: CGFloat = 0
        init(_ tiles: TileGroup, _ wins: [Int: Win]) { self.tiles = tiles; self.wins = wins }
    }

    static var enabled: Bool { UserDefaults.standard.object(forKey: "fitWindows") as? Bool ?? true }

    var groups: [Group] = []
    private var nextID = 1
    let mover = Mover(), liquid = LiquidPanel(), slot = SlotPanel(), controls = ControlsPanel(), card = CardPanel()
    /// Windows are being brought forward one by one. Until that's done, the order on screen means nothing.
    private var ordering = 0
    private let raising = DispatchQueue(label: "joindow.raise", qos: .userInteractive)
    private let asking = DispatchQueue(label: "joindow.ask", qos: .userInitiated, attributes: .concurrent)
    /// Seconds between looks at the pointer: 0 without groups, and slower while they're all in the Dock.
    private var pace = 0.0
    /// When the pointer last moved and the windows were last looked at, and until when to look at them often.
    private var movedAt = 0.0, checkedAt = 0.0, thoroughAt = 0.0, busyUntil = 0.0, hurryUntil = 0.0, overviewAt = 0.0, lastPlace = CGPoint.zero, lastSeen = Windows.Snapshot()
    private let news = WindowNews()
    /// Groups from last time whose windows aren't open yet, and whether what's written down has to stay as it is.
    var awaited: [OpenGroups.Group] = [], frozen = false, writing: Task<Void, Never>?
    private var timer: Timer?, monitors: [Any] = [], lastLook = Date.distantPast, pausedUntil = Date.distantPast
    /// Tests look only at their own windows.
    var only: Set<pid_t>?
    /// Tests act out the pointer.
    var pointer: () -> CGPoint = { Screen.pointer }

    /// Tests act out the mouse themselves, so the real one mustn't get in the way.
    private let listening: Bool
    private var pressed: Bool { listening && NSEvent.pressedMouseButtons != 0 }

    init(listening: Bool = true) {
        self.listening = listening
        if listening { listen() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.screensChanged() } }
        NotificationCenter.default.addObserver(forName: Look.changed, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.groups.forEach { $0.plate.restyle() }; self?.controls.restyle() } }
        news.onNews = { [weak self] in self?.stir(now: $0) }
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.stir(now: name == NSWorkspace.didActivateApplicationNotification) } }
        }
        controls.onAction = { [weak self] in self?.act($0) }
        controls.onStart = { [weak self] in if let self, let g = self.shownFor { self.card.dismiss(); self.startDrag(g, .move) } }
        controls.onDrag = { [weak self] in if let self, let g = self.shownFor { self.drag(g, .move, $0) } }
        controls.onEnd = { [weak self] in if let self, let g = self.shownFor { self.endDrag(g) } }
        controls.onDouble = { [weak self] in if let self, let g = self.shownFor { self.toggleFill(g) } }
        card.onDismiss = { [weak self] in self?.controls.mark(nil) }
    }

    private func listen() {
        let drags: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .flagsChanged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: drags, handler: { [weak self] e in MainActor.assumeIsolated { self?.watch(e) } }) { monitors.append(m) }
    }

    /// A screen was added, removed or resized. macOS moves windows about for a moment, so wait, then put the groups back together.
    private func screensChanged() {
        pausedUntil = Date().addingTimeInterval(1.5)
        hideControls()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, Date() >= self.pausedUntil else { return }
            for g in self.groups where !g.held {
                if g.asleep { self.park(g) } else { g.restore = nil; g.tiles.fit(in: self.area(of: g)); self.apply(g) }
            }
        }
    }

    /// Asks other apps something without making anything else wait for the answer.
    func ask<T>(_ work: @escaping () -> T) async -> T { await withCheckedContinuation { c in asking.async { c.resume(returning: work()) } } }

    /// Slides windows into place instead of jumping.
    func glide(_ wins: [Win], from: [CGRect], to: [CGRect], _ each: ([CGRect]) -> Void = { _ in }) async {
        guard from.count == wins.count, to.count == wins.count else { return }
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let steps = 14
            for i in 1..<steps {
                let t = 1 - pow(1 - CGFloat(i) / CGFloat(steps), 3)   // quick start, gentle stop
                let now = wins.indices.map { k in
                    let a = from[k], b = to[k]
                    return CGRect(x: a.minX + (b.minX - a.minX) * t, y: a.minY + (b.minY - a.minY) * t, width: a.width + (b.width - a.width) * t, height: a.height + (b.height - a.height) * t).integral
                }
                mover.move(zip(wins, now).map { ($0.element, $1) })
                each(now)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
        mover.move(zip(wins, to).map { ($0.element, $1) })
    }

    // MARK: Groups

    func newID() -> Int { defer { nextID += 1 }; return nextID }
    func alive(_ g: Group) -> Bool { groups.contains { $0 === g } }

    func find(_ win: Win) -> (Group, Int)? {
        for g in groups { if let hit = g.wins.first(where: { $0.value.same(win) }) { return (g, hit.key) } }
        return nil
    }

    /// Windows on screen, without the ones waiting at its edge.
    func visible(_ now: Windows.Snapshot? = nil) -> [Windows.Visible] {
        let hidden = Set(groups.filter(\.asleep).flatMap(\.numbers.values))
        return (now ?? Windows.snapshot()).windows.filter { !hidden.contains($0.number) && !Stash.parked($0.frame) && only?.contains($0.pid) != false }
    }

    /// The app's name, or the window's when the app has several in the group.
    func name(_ w: Win, in g: Group? = nil) -> String {
        let app = w.app?.localizedName ?? w.name, same = g?.wins.values.filter { $0.pid == w.pid }.count ?? 1
        return same > 1 && !w.title.isEmpty ? String(w.title.prefix(32)) : app
    }
    private func names(_ g: Group) -> String {
        var out: [String] = []
        for id in g.tiles.tree.windows { if let w = g.wins[id], case let n = name(w), !out.contains(n) { out.append(n) } }
        return out.formatted(.list(type: .and))
    }

    /// Makes a group and slides its windows into place. A group that comes back by itself does so without `raising` anything.
    @discardableResult
    func make(_ wins: [Int: Win], _ tiles: TileGroup, raising: Bool = true) -> Group {
        let g = Group(tiles, wins), ids = tiles.tree.windows.filter { wins[$0] != nil }, places = tiles.layout().windows
        g.settling = true
        groups.append(g)
        let list = ids.map { wins[$0]! }, to = ids.map { places[$0]! }
        Task {
            let from = await ask { list.map { w in
                if w.minimized { AXUIElementSetAttributeValue(w.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
                if raising { AXUIElementPerformAction(w.element, kAXRaiseAction as CFString) }
                return AX.frame(w.element) ?? w.frame
            } }
            if !zip(from, to).allSatisfy({ Windows.close($0, $1, 1) }) { await glide(list, from: from, to: to) }
            guard alive(g) else { return }
            adopt(g)
            apply(g)
            startTimer()
        }
        return g
    }

    func takeOut(_ id: Int, from g: Group) {
        g.wins[id] = nil
        g.actual[id] = nil
        g.numbers[id] = nil
        g.seen[id] = nil
        g.missingSince = nil
        if !g.tiles.remove(id) || g.wins.count < 2 { end(g) } else if !g.asleep { apply(g) }
    }

    func end(_ g: Group) {
        g.plate.orderOut(nil)
        if shownFor === g { hideControls() }
        if g.asleep { unpark(g) }
        g.tile?.remove()
        g.tile = nil
        groups.removeAll { $0 === g }
        news.follow(groups.flatMap(\.wins.values))
        startTimer()
        writeSoon()
    }

    /// Puts every window where the layout says, then learns from windows that wouldn't go.
    func apply(_ g: Group, live: Bool = false) {
        guard !g.asleep else { return }
        g.calm = nil
        let plan = g.tiles.layout()
        let jobs = plan.windows.compactMap { id, r in g.wins[id].map { ($0.element, r) } }
        g.plate.place(g.tiles.frame, plan.bars)
        placeControls(g)
        if live { return mover.move(jobs) }
        g.settling = true
        stir()
        writeSoon()
        mover.move(jobs) {
            // Some apps take a moment to finish resizing.
            Thread.sleep(forTimeInterval: 0.12)
            let results = jobs.map { AX.frame($0.0) }
            Task { @MainActor in self.settle(g, jobs, results) }
        }
    }

    private func settle(_ g: Group, _ jobs: [(AXUIElement, CGRect)], _ results: [CGRect?]) {
        g.settling = false
        guard !g.held, !g.asleep, alive(g) else { return }
        var refused = false
        for ((e, wanted), got) in zip(jobs, results) {
            guard let got, let id = g.wins.first(where: { CFEqual($0.value.element, e) })?.key else { continue }
            g.actual[id] = got
            if got.width > wanted.width + 4 || got.height > wanted.height + 4 {
                refused = true
                if g.corrections == 0 { continue }   // it may just be slow, so ask once more before believing it
                var least = g.tiles.minimum[id] ?? .zero
                if got.width > wanted.width + 4 { least.width = got.width }
                if got.height > wanted.height + 4 { least.height = got.height }
                g.tiles.minimum[id] = least
            } else if abs(got.minX - wanted.minX) > 4 || abs(got.minY - wanted.minY) > 4 {
                refused = true   // right size, wrong place: ask again
            }
        }
        g.seen = [:]
        // Give stubborn windows the room they insist on, but don't argue forever.
        guard refused, g.corrections < 4 else { g.corrections = 0; return }
        g.corrections += 1
        if !g.tiles.fit(in: area(of: g)), let last = g.wins.keys.max(), let win = g.wins[last] {
            Toast.show("There isn’t enough room for \(name(win, in: g))")
            takeOut(last, from: g)
        } else { apply(g) }
    }

    /// The part of a screen windows can use, once the glass around them fits too.
    private func inside(_ area: CGRect) -> CGRect { area.insetBy(dx: PlatePanel.rim + 1, dy: PlatePanel.rim + 1) }
    func area(of g: Group) -> CGRect { inside(Screen.area(at: CGPoint(x: g.tiles.frame.midX, y: g.tiles.frame.midY))) }
    func room(at p: CGPoint) -> CGRect { inside(Screen.area(at: p)) }
    /// Filling the screen leaves room above for the group's controls.
    func filled(_ area: CGRect) -> CGRect { let top = ControlsPanel.height + ControlsPanel.gap; return CGRect(x: area.minX, y: area.minY + top, width: area.width, height: area.height - top) }

    // MARK: Undo

    struct Before { var groups: [(tiles: TileGroup, wins: [Int: Win])] = [], loose: [(win: Win, frame: CGRect)] = [] }
    func before(_ g: Group?, _ loose: [(Win, CGRect)] = []) -> Before { Before(groups: g.map { [($0.tiles, $0.wins)] } ?? [], loose: loose) }

    func undo(_ b: Before) {
        let all = b.groups.flatMap(\.wins.values) + b.loose.map(\.win)
        for w in all { if let (g, id) = find(w) { takeOut(id, from: g) } }
        for old in b.groups {
            var wins = old.wins
            for (id, w) in wins { wins[id]!.minimized = AX.value(w.element, kAXMinimizedAttribute) as? Bool ?? false }
            make(wins, old.tiles)
        }
        mover.move(b.loose.filter { l in !b.groups.contains { $0.wins.values.contains { $0.same(l.win) } } }.map { ($0.win.element, $0.frame) })
    }

    // MARK: The glass

    /// Connects a group's glass to the mouse and slides it in behind the windows.
    func adopt(_ g: Group) {
        g.plate.onStart = { [weak self, weak g] in if let self, let g { self.startDrag(g, $0) } }
        g.plate.onDrag = { [weak self, weak g] in if let self, let g { self.drag(g, $0, $1) } }
        g.plate.onEnd = { [weak self, weak g] in if let self, let g { self.endDrag(g) } }
        g.plate.onDouble = { [weak self, weak g] part in
            guard let self, let g else { return }
            guard case .bar(let id) = part else { return self.toggleFill(g) }
            guard let bar = g.tiles.layout().bars.first(where: { $0.id == id }) else { return }
            g.tiles.setSplit(id, first: bar.total / 2)
            self.apply(g)
        }
        g.plate.place(g.tiles.frame, g.tiles.layout().bars)
        news.follow(groups.flatMap(\.wins.values))
        Task { await identify(g, visible()); if alive(g), !g.asleep { tuck(g) } }
    }

    func startDrag(_ g: Group, _ part: PlatePanel.Part) {
        g.held = true
        g.start = g.tiles.frame
        if case .bar(let id) = part { g.first = g.tiles.layout().bars.first { $0.id == id }?.first ?? 0 }
        Toast.hush()
        raise(g, activate: true)
    }

    func drag(_ g: Group, _ part: PlatePanel.Part, _ d: CGSize) {
        guard g.held else { return }
        let start = g.start
        switch part {
        case .bar(let id):
            guard let bar = g.tiles.layout().bars.first(where: { $0.id == id }) else { return }
            g.tiles.setSplit(id, first: g.first + (bar.axis == .row ? d.width : d.height))
        case .move:
            g.restore = nil
            g.tiles.frame.origin = CGPoint(x: start.minX + d.width, y: max(start.minY + d.height, Screen.area(at: pointer()).minY + PlatePanel.rim))
        case .edges(let e):
            g.restore = nil
            let area = self.area(of: g), w = g.tiles.needs(.row), h = g.tiles.needs(.column)
            var x0 = start.minX, x1 = start.maxX, y0 = start.minY, y1 = start.maxY
            if e.contains(.left) { x0 = max(area.minX, min(x0 + d.width, x1 - w)) }
            if e.contains(.right) { x1 = min(area.maxX, max(x1 + d.width, x0 + w)) }
            if e.contains(.top) { y0 = max(area.minY, min(y0 + d.height, y1 - h)) }
            if e.contains(.bottom) { y1 = min(area.maxY, max(y1 + d.height, y0 + h)) }
            g.tiles.frame = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        }
        apply(g, live: true)
    }

    func endDrag(_ g: Group) {
        g.held = false
        guard alive(g) else { return }
        g.tiles.fit(in: area(of: g))
        apply(g)
        tuck(g)
    }

    /// Fills the screen with the whole group, or goes back to the size before.
    func toggleFill(_ g: Group) {
        if let old = g.restore { g.tiles.frame = old; g.restore = nil } else { g.restore = g.tiles.frame; g.tiles.frame = filled(area(of: g)) }
        g.tiles.fit(in: area(of: g))
        apply(g)
    }

    /// Keeps the glass directly behind the group, so other windows cover both of them naturally.
    /// Hides it when a window of the group isn't on this desktop.
    /// Puts the glass right behind and in front of the windows. True if it already was.
    @discardableResult
    private func tuck(_ g: Group, _ now: Windows.Snapshot? = nil) -> Bool {
        let now = now ?? Windows.snapshot(), there = Set(visible(now).map(\.number)), numbers = g.wins.keys.compactMap { g.numbers[$0] }.filter(there.contains)
        guard numbers.count == g.wins.count else { g.plate.orderOut(nil); return false }
        let order = now.order
        let places = numbers.compactMap { order.firstIndex(of: $0) }
        guard let back = places.max(), let front = places.min() else { return false }
        if g.plate.isVisible, back + 1 < order.count, order[back + 1] == g.plate.windowNumber, front > 0, order[front - 1] == g.plate.topNumber { return true }
        g.plate.wrap(back: order[back], front: order[front])
        return false
    }

    /// Finds the numbers of windows that don't have one yet.
    private func identify(_ g: Group, _ screen: [Windows.Visible]) async {
        let unknown = g.wins.filter { g.numbers[$0.key] == nil }
        guard !unknown.isEmpty else { return }
        let frames = await ask { unknown.compactMapValues { AX.frame($0.element) } }
        for (id, now) in frames where g.numbers[id] == nil {
            guard let w = g.wins[id] else { continue }
            g.numbers[id] = screen.first { v in v.pid == w.pid && !g.numbers.values.contains(v.number) && Windows.close(v.frame, now) }?.number
        }
    }

    /// Brings every window of the group forward, keeping their order. `first` is the one to end up in front.
    private func raise(_ g: Group, activate: Bool = false, first: Int? = nil) {
        let order = Windows.visible().map(\.number)
        var ids = g.wins.keys.sorted { a, b in (g.numbers[a].flatMap(order.firstIndex) ?? .max) > (g.numbers[b].flatMap(order.firstIndex) ?? .max) }
        if let first, let at = ids.firstIndex(of: first) { ids.append(ids.remove(at: at)) }
        let elements = ids.map { g.wins[$0]!.element }, front = activate ? ids.last.flatMap { g.wins[$0] } : nil
        let there = front.map { $0.pid == NSWorkspace.shared.frontmostApplication?.processIdentifier } ?? true
        ordering += 1
        // A busy app can take a while to answer, and a drag has to start right away.
        raising.async {
            // An app that comes forward brings all of its windows, also those outside the group. So do that first.
            if !there { front?.bringForward() }
            for e in elements { AXUIElementPerformAction(e, kAXRaiseAction as CFString) }
            if let front { AXUIElementSetAttributeValue(front.element, kAXMainAttribute as CFString, kCFBooleanTrue) }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(60))
                self?.ordering -= 1
                if let self, !g.asleep, self.alive(g) { self.tuck(g); self.stir(now: true) }
            }
        }
    }

    /// The group is one window to you, so nothing belongs between its windows. That happens when only one of them comes
    /// forward, or when you switch to an app that has other windows too: macOS brings all of those, but not the rest of the group.
    /// True when there's nothing left to do.
    private func gather(_ g: Group, _ screen: [Windows.Visible]) -> Bool {
        guard ordering == 0 else { return false }
        let mine = Set(g.numbers.values), places = screen.indices.filter { mine.contains(screen[$0].number) }
        guard let top = places.first, let bottom = places.last else { return true }
        let covers = { (v: Windows.Visible) in !mine.contains(v.number) && v.frame.intersects(g.tiles.frame) }
        guard let gap = screen[top..<bottom].firstIndex(where: covers) else { g.raisedFor = nil; g.tries = 0; g.order = []; return true }
        let front = screen[0].number, order = screen[...bottom].map(\.number)
        if g.raisedFor != front { g.raisedFor = front; g.tries = 0 }
        guard g.tries < 4 else { return true }
        // macOS brings an app's windows forward one by one, so wait until the order stays the same for a moment.
        if g.order != order { g.order = order; g.orderedAt = Date(); stir(soon: true); return false }
        guard Date().timeIntervalSince(g.orderedAt) > 0.045 * Double(g.tries + 1) else { stir(soon: true); return false }
        g.tries += 1
        g.order = []
        ordering += 1
        // Bring up the ones that were left behind, then whatever was in front again, so what you chose stays there.
        let behind = places.filter { $0 > gap }.reversed().compactMap { at in g.wins.first { g.numbers[$0.key] == screen[at].number }?.value.element }
        let ahead = Array(screen[..<top].filter(covers).reversed()), first = top == 0 ? g.wins.first { g.numbers[$0.key] == front }?.value.element : nil
        raising.async {
            let above = ahead.compactMap { Windows.match($0)?.element }
            for e in behind + above + (first.map { [$0] } ?? []) { AXUIElementPerformAction(e, kAXRaiseAction as CFString) }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(60))
                self?.ordering -= 1
                if let self, !g.asleep, self.alive(g) { self.tuck(g); self.stir(now: true) }
            }
        }
        return false
    }

    // MARK: Controls

    var shownFor: Group?
    private var hideAt: Date?, lastPoint = Date.distantPast

    /// The strip along the top of a group where pointing brings up its controls.
    private func strip(_ g: Group) -> CGRect { let p = PlatePanel.around(g.tiles.frame); return CGRect(x: p.minX, y: p.minY - 16, width: p.width, height: 16 + PlatePanel.rim + 36) }

    func pointed() {
        guard dragging == nil, !pressed, !groups.isEmpty, Date().timeIntervalSince(lastPoint) > 0.04 else { return }
        lastPoint = Date()
        guard overviewAt == 0 else { return }
        let p = pointer()
        if let g = shownFor {
            let bar = Screen.flip(controls.frame), top = min(bar.minY, strip(g).minY)
            let between = CGRect(x: bar.minX - 16, y: top - 8, width: bar.width + 32, height: strip(g).maxY - top + 8)
            if card.isOpen || between.contains(p) || strip(g).contains(p) { hideAt = nil; return }
            if hideAt == nil { hideAt = Date().addingTimeInterval(0.22) } else if Date() > hideAt! { hideControls() }
        }
        guard let g = groups.first(where: { !$0.asleep && $0 !== shownFor && $0.plate.isVisible && strip($0).contains(p) }) else { return }
        // Not if another window is in front of the group here.
        let all = visible(), mine = Set(g.numbers.values)
        guard let first = all.firstIndex(where: { mine.contains($0.number) }) else { return }
        if let at = all.firstIndex(where: { $0.frame.contains(p) }), !mine.contains(all[at].number), at < first { return }
        showControls(g)
    }

    func showControls(_ g: Group) {
        if shownFor !== g { card.dismiss() }
        shownFor = g
        hideAt = nil
        placeControls(g)
    }
    private func placeControls(_ g: Group) {
        guard shownFor === g else { return }
        controls.show(over: PlatePanel.around(g.tiles.frame), in: Screen.area(at: CGPoint(x: g.tiles.frame.midX, y: g.tiles.frame.midY)), filled: g.restore != nil)
    }
    func hideControls() {
        shownFor = nil
        hideAt = nil
        card.dismiss()
        controls.hide()
    }

    func act(_ action: ControlsPanel.Action) {
        guard let g = shownFor, alive(g) else { return hideControls() }
        let again = card.isOpen && opened == action
        card.dismiss()
        switch action {
        case .minimise: sleep(g)
        case .fill: toggleFill(g)
        case .layout: if !again { chooseLayout(g) }
        case .save: if !again { chooseName(g) }
        case .separate: separate(g)
        }
    }
    private var opened: ControlsPanel.Action?

    /// A shortcut for the group you're in.
    func run(_ command: Shortcuts.Command) {
        let front = visible().first?.number
        guard let front, let g = groups.first(where: { !$0.asleep && $0.numbers.values.contains(front) }) else { return Toast.show("Click a group first") }
        card.dismiss()
        switch command {
        case .minimise: sleep(g)
        case .fill: toggleFill(g)
        case .layout: nextLayout(g)
        case .separate: separate(g)
        case .clipboard, .edit: break
        }
    }
    /// The next one there's room for.
    private func nextLayout(_ g: Group) {
        let all = JoindowCore.Layout.all(for: g.tiles.tree.windows, in: g.tiles.frame.size).map(\.tree), now = all.firstIndex { $0.resembles(g.tiles.tree) } ?? -1
        guard !all.isEmpty else { return }
        for step in 1...all.count {
            let tree = all[(now + step) % all.count]
            var tiles = g.tiles
            tiles.arrange(tree)
            if tiles.fit(in: area(of: g)) { arrange(g, tree); return }
        }
    }

    private func icons(_ g: Group) -> [Int: NSImage] { g.wins.compactMapValues { $0.app?.icon } }

    private func chooseLayout(_ g: Group) {
        let model = LayoutModel(JoindowCore.Layout.all(for: g.tiles.tree.windows, in: g.tiles.frame.size), now: g.tiles.tree, icons: icons(g))
        model.onPick = { [weak self, weak g, weak model] tree in
            guard let self, let g, self.alive(g) else { return }
            if !self.arrange(g, tree) { model?.tree = g.tiles.tree }
        }
        opened = .layout
        card.show(LayoutCard(model: model), near: controls.box(of: .layout), side: .below, key: false)
        controls.mark(.layout)
    }

    @discardableResult
    func arrange(_ g: Group, _ tree: Tile) -> Bool {
        var tiles = g.tiles
        tiles.arrange(tree)
        guard tiles.fit(in: area(of: g)) else { Toast.show("There isn’t enough room for that layout"); return false }
        g.tiles = tiles
        apply(g)
        return true
    }

    private func chooseName(_ g: Group) {
        let model = SaveModel(names(g))
        model.onSave = { [weak self, weak g] name in
            guard let self, let g else { return }
            self.card.dismiss()
            self.save(g, as: name)
        }
        opened = .save
        card.show(SaveCard(model: model), near: controls.box(of: .save), side: .below, key: true)
        card.focusField()
        controls.mark(.save)
    }

    func save(_ g: Group, as name: String) {
        let members = g.wins.compactMapValues(Self.describe)
        guard members.count == g.wins.count else { return Toast.show("One of these apps can’t be saved") }
        let old = SavedGroups.all
        SavedGroups.save(SavedGroup(name: name, tree: g.tiles.tree, members: members, width: g.tiles.frame.width, height: g.tiles.frame.height))
        Toast.show("Saved “\(name)”") { SavedGroups.all = old }
    }

    private func separate(_ g: Group) {
        let b = before(g), places = g.tiles.layout().windows, ids = g.tiles.tree.windows, wins = g.wins, middle = CGFloat(ids.count - 1) / 2
        end(g)
        // A little apart, so it's clear they're separate again.
        mover.move(ids.enumerated().compactMap { n, id in
            guard let w = wins[id], let r = places[id] else { return nil }
            let k = CGFloat(n) - middle
            return (w.element, CGRect(x: r.minX + k * 28, y: max(r.minY + k * 14, Screen.area(at: r.origin).minY), width: r.width - 14, height: r.height))
        })
        Toast.show("Separated") { [weak self] in self?.undo(b) }
    }

    // MARK: Saved groups

    func open(_ saved: SavedGroup) {
        Task {
            let found = await SavedGroups.find(saved) { w in find(w) == nil || find(w)?.0.asleep == false }
            var tree: Tile? = saved.tree
            for id in saved.tree.windows where found[id] == nil { tree = tree?.without(id) }
            let missing = saved.tree.windows.filter { found[$0] == nil }.compactMap { saved.members[$0]?.app }
            guard let tree, found.count > 1 else { return Toast.show("Couldn’t open “\(saved.name)”") }
            for w in found.values { if let (g, id) = find(w) { takeOut(id, from: g) } }
            let whole = Screen.area(at: pointer()), room = inside(whole), names = Dictionary(uniqueKeysWithValues: tree.windows.map { ($0, newID()) })
            let size = CGSize(width: min(saved.width, room.width), height: min(saved.height, room.height))
            var tiles = TileGroup(frame: CGRect(x: (whole.midX - size.width / 2).rounded(), y: (whole.minY + (whole.height - size.height) / 2.4).rounded(), width: size.width, height: size.height), tree: tree.renamed { names[$0]! })
            guard tiles.fit(in: room) else { return Toast.show("This screen is too small for “\(saved.name)”") }
            raise(make(Dictionary(uniqueKeysWithValues: tree.windows.map { (names[$0]!, found[$0]!) }), tiles), activate: true)
            if !missing.isEmpty { Toast.show("Opened “\(saved.name)” without \(missing.formatted(.list(type: .and)))") }
        }
    }

    // MARK: The Dock

    /// Groups in the Dock, for the menu, in case the Dock itself is hidden.
    var inDock: [(title: String, open: () -> Void)] { groups.filter(\.asleep).map { g in (names(g), { g.tile?.open() }) } }

    /// Where a window is now, for the Dock's card.
    func place(of win: Win) -> String? { find(win).map { $0.0.asleep ? "In the Dock" : "In a group" } }

    /// Brings a window forward, with its group if that's in the Dock.
    func bring(_ win: Win) {
        guard let (g, id) = find(win) else { return raising.async { win.bringForward() } }
        if g.asleep { g.chosen = id; g.tile?.open() } else { raise(g, activate: true, first: id) }
    }

    /// Puts the whole group in the Dock as one item.
    func sleep(_ g: Group) {
        guard !g.asleep, alive(g) else { return }
        g.asleep = true
        g.left = false
        hideControls()
        let ids = g.tiles.tree.windows.filter { g.wins[$0] != nil }, places = g.tiles.layout().windows, whole = PlatePanel.around(g.tiles.frame)
        let wins = ids.map { id in var w = g.wins[id]!; w.frame = g.actual[id] ?? places[id]!; return w }
        Task {
            let pictures = await Windows.pictures(of: wins, width: 1200)
            guard alive(g), g.asleep, g.tile == nil else { return }
            let cells = ids.map { (id: $0, rect: places[$0]!.offsetBy(dx: -whole.minX, dy: -whole.minY)) }
            let view = GroupPicture(cells: cells, pictures: Dictionary(uniqueKeysWithValues: pictures.map { (ids[$0.key], $0.value) }), icons: icons(g))
            let tile = DockTile(title: names(g), frame: whole, picture: view) { [weak self, weak g] in if let self, let g { self.wake(g) } }
            g.tile = tile
            tile.cover()
            try? await Task.sleep(for: .milliseconds(50))
            guard alive(g), g.asleep else { return }
            g.plate.orderOut(nil)
            g.homes = places
            Stash.add(ids.compactMap { id in g.wins[id].map { ($0, places[id]!) } })
            writeSoon()
            park(g)
            tile.drop()
            focusNext()
            startTimer()
        }
    }

    /// Moves the windows out of sight.
    private func park(_ g: Group) {
        let wins = Array(g.wins.values), corner = Stash.corner
        asking.async { for w in wins { AX.setOrigin(w.element, corner) } }
    }
    /// Puts them back right away.
    private func unpark(_ g: Group) {
        for (id, w) in g.wins { if let r = g.homes[id] { AX.setFrame(w.element, r) } }
        g.asleep = false
        Stash.remove(Array(g.wins.values))
    }
    /// Called before Joindow quits.
    func putBack() {
        for g in groups where g.asleep { unpark(g); g.tile?.remove(); g.tile = nil; apply(g) }
    }

    /// Typing mustn't go to a window you can't see, so move on to the next one.
    private func focusNext() {
        let next = visible().first
        raising.async {
            if let next, let win = Windows.match(next) { win.bringForward() }
            else { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate() }
        }
    }

    /// Its picture has risen from the Dock. Put the real windows there and take the picture away.
    private func wake(_ g: Group) {
        guard g.asleep, let tile = g.tile else { return }
        g.tile = nil
        g.settling = true
        g.tiles.fit(in: area(of: g))
        let plan = g.tiles.layout(), jobs = plan.windows.compactMap { id, r in g.wins[id].map { ($0.element, r) } }
        g.plate.place(g.tiles.frame, plan.bars)
        Task {
            await ask { for (e, r) in jobs { AX.setFrame(e, r) } }
            Stash.remove(Array(g.wins.values))
            g.asleep = false
            startTimer()
            if alive(g) { raise(g, activate: true, first: g.chosen) }
            g.chosen = nil
            try? await Task.sleep(for: .milliseconds(180))
            tile.remove()
            g.settling = false
            if alive(g) { apply(g) }
        }
    }

    /// Looks after a group in the Dock: its apps may quit, or you may switch to one of its windows another way.
    private func lookAsleep(_ g: Group) async {
        guard g.tile?.isMinimised == true else { return }
        let wins = g.wins, front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // Unless you're in one of its apps, only check now and then whether they're still there.
        if !wins.values.contains(where: { $0.pid == front }) {
            g.left = true
            guard Date().timeIntervalSince(g.lastDeepLook) > 4 else { return }
        }
        g.lastDeepLook = Date()
        let (gone, focused) = await ask { () -> ([Int], Int?) in
            let gone = wins.filter { Self.closed($0.value) }.map(\.key)
            guard let front, wins.values.contains(where: { $0.pid == front }), let e = AX.value(AXUIElementCreateApplication(front), kAXFocusedWindowAttribute) else { return (gone, nil) }
            return (gone, wins.first { CFEqual($0.value.element, e) }?.key)
        }
        guard g.asleep, alive(g), g.tile?.isMinimised == true else { return }
        for id in gone { takeOut(id, from: g) }
        guard gone.isEmpty else { return }
        if focused == nil { g.left = true } else if g.left { g.chosen = focused; g.tile?.open() }
    }

    // MARK: Following what the user does

    /// Something may have changed, so look closely for a moment. Without this, once a second is enough:
    /// the apps themselves say when their windows move.
    /// `now` looks right away, and `soon` a moment later.
    func stir(now: Bool = false, soon: Bool = false) {
        guard !groups.isEmpty else { return }
        let time = ProcessInfo.processInfo.systemUptime
        busyUntil = time + 1.2
        if now || soon { hurryUntil = time + 0.35 }
        startTimer()
        if now, time - checkedAt > 0.03 { check(time) }
    }

    func startTimer() {
        // Looking where the pointer is costs far less than being told about every movement, and less still while it rests.
        let now = ProcessInfo.processInfo.systemUptime, awake = shownFor != nil || now < busyUntil || now - movedAt < 1.5
        let want = groups.isEmpty ? 0 : groups.allSatisfy(\.asleep) ? 0.5 : awake ? 0.05 : 0.12
        guard want != pace else { return }
        pace = want
        timer?.invalidate()
        timer = want == 0 ? nil : .scheduledTimer(withTimeInterval: want, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        timer?.tolerance = want / 5
    }
    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime, p = pointer()
        if p != lastPlace { lastPlace = p; movedAt = now }
        if pace < 0.2, shownFor != nil || listening && movedAt == now { pointed() }
        if now - checkedAt > (now < hurryUntil ? 0.04 : pace > 0.2 || now < busyUntil ? 0.17 : 0.95) { check(now) } else { startTimer() }
    }

    private func check(_ time: Double) {
        checkedAt = time
        startTimer()   // a group may have left the Dock since
        guard !pressed, Date() >= pausedUntil else { return }
        let now = pace > 0.2 ? Windows.Snapshot() : Windows.snapshot(), screen = visible(now), thorough = time - thoroughAt > 1.9
        // Nothing has really moved while Mission Control is open, nor for a moment after, while the windows slide back.
        if now.overview { if overviewAt == 0 { hideControls() }; overviewAt = time; return }
        guard time - overviewAt > 0.4 else { return }
        overviewAt = 0
        if now != lastSeen { lastSeen = now; stir() }
        if thorough { thoroughAt = time }
        for g in groups where !g.looking && idle(g) && (g.asleep || g.calm != now || thorough) {
            g.looking = true
            Task { await look(g, now, screen); g.looking = false }
        }
    }
    private func idle(_ g: Group) -> Bool { !g.settling && !g.held && alive(g) }

    private func look(_ g: Group, _ all: Windows.Snapshot, _ screen: [Windows.Visible]) async {
        if g.asleep { return await lookAsleep(g) }
        let now = Dictionary(screen.map { ($0.number, $0.frame) }, uniquingKeysWith: { a, _ in a })
        await identify(g, screen)
        guard idle(g), !g.asleep, await !missing(g, screen, now), idle(g), !g.asleep, await !changed(g, now), idle(g), !g.asleep else { return }
        g.others = Set(screen.map(\.number)).subtracting(g.numbers.values)
        let done = gather(g, screen)
        g.calm = tuck(g, all) && done ? all : nil
    }

    nonisolated private static func closed(_ w: Win) -> Bool { w.app?.isTerminated ?? true || AX.gone(w.element) }

    /// Deals with windows that aren't on screen: minimised, closed, hidden, on another desktop, or behind another tab.
    private func missing(_ g: Group, _ screen: [Windows.Visible], _ now: [Int: CGRect]) async -> Bool {
        let away = g.wins.filter { id, _ in g.numbers[id].flatMap { now[$0] } == nil }
        guard !away.isEmpty else { g.missingSince = nil; return false }
        g.plate.orderOut(nil)
        if shownFor === g { hideControls() }
        // With the whole group away you're probably on another desktop, so there's no hurry.
        if away.count == g.wins.count, Date().timeIntervalSince(g.lastDeepLook) < 1 { return true }
        g.lastDeepLook = Date()
        let states = await ask { away.mapValues { w in (down: AX.value(w.element, kAXMinimizedAttribute) as? Bool == true, closed: Self.closed(w), siblings: Windows.all(of: w.pid)) } }
        guard idle(g), !g.asleep else { return true }
        for (id, w) in away {
            guard let state = states[id], g.wins[id] != nil else { continue }
            if state.down {
                let b = before(g), who = name(w, in: g)
                takeOut(id, from: g)
                Toast.show("\(who) left the group") { [weak self] in self?.undo(b) }
                return true
            }
            // Each tab is a window of its own. If another now sits in the same place, that's the one to keep.
            if let old = g.actual[id], let next = state.siblings.first(where: { !$0.minimized && Windows.close($0.frame, old) && find($0) == nil }),
               let v = screen.first(where: { $0.pid == w.pid && Windows.close($0.frame, next.frame) && !g.numbers.values.contains($0.number) && !g.others.contains($0.number) }) {
                g.wins[id] = next
                g.numbers[id] = v.number
                writeSoon()
                return true
            }
            if state.closed { takeOut(id, from: g); return true }
        }
        if away.count == g.wins.count || away.values.contains(where: { $0.app?.isHidden == true }) { g.missingSince = nil; return true }
        // Some are here and some aren't: closed without going away completely, or moved to another desktop.
        if let since = g.missingSince { if Date().timeIntervalSince(since) > 1 { takeOut(away.first!.key, from: g) } } else { g.missingSince = Date() }
        return true
    }

    /// Deals with windows that were moved or resized by something other than Joindow.
    private func changed(_ g: Group, _ now: [Int: CGRect]) async -> Bool {
        for (id, w) in g.wins {
            guard let new = g.numbers[id].flatMap({ now[$0] }), let old = g.actual[id], !Windows.close(new, old) else { continue }
            guard g.seen[id] == new else { g.seen[id] = new; g.seenAt = Date(); return true }
            guard Date().timeIntervalSince(g.seenAt) > 0.12 else { return true }
            g.seen[id] = nil
            let (full, real) = await ask { (AX.value(w.element, "AXFullScreen") as? Bool == true, AX.frame(w.element)) }
            guard idle(g), !g.asleep, g.wins[id] != nil else { return true }
            // The app itself knows nothing of it, so macOS only draws the window elsewhere for now.
            if !full, let real, Windows.close(real, old) { return true }
            if full { takeOut(id, from: g); return true }
            let x = (abs(new.minX - old.minX) > 4, abs(new.maxX - old.maxX) > 4), y = (abs(new.minY - old.minY) > 4, abs(new.maxY - old.maxY) > 4)
            let whole = Screen.area(at: CGPoint(x: new.midX, y: new.midY))
            if abs(new.width - old.width) <= 4, abs(new.height - old.height) <= 4 {
                // Moved: the group goes with it.
                g.restore = nil
                g.tiles.frame.origin.x += new.minX - old.minX
                g.tiles.frame.origin.y += new.minY - old.minY
                g.tiles.fit(in: area(of: g))
                apply(g)
            } else if new.width > whole.width * 0.95 && new.height > whole.height * 0.95 {
                toggleFill(g)   // the green button, or a double click on the title
            } else if (x.0 && x.1) || (y.0 && y.1) {
                // Placed somewhere else entirely, for example by macOS tiling. Going back from full size looks like this too.
                if g.restore != nil { toggleFill(g) } else { takeOut(id, from: g) }
            } else {
                g.restore = nil
                g.tiles.minimum = [:]   // sizes may be possible again, so find out afresh
                g.tiles.resized(id, from: old, to: new)
                g.tiles.fit(in: area(of: g))
                apply(g)
            }
            return true
        }
        return false
    }

    // MARK: Dragging a window

    struct Drag {
        let number: Int, start: CGRect
        var group: Group?, tiles: TileGroup?, moved = false, resizing = false
        /// Shift is lifting it out of its place in the group. `target` is the window it would swap with.
        var lifted = false, target: Int?
        /// It was pulled out of a group during this drag.
        var taken = false
        var before = Before()
        /// Where the pointer began, and how far it had gone before the window came along.
        let pointer: CGPoint
        var slack = CGSize(width: CGFloat.infinity, height: CGFloat.infinity), last = CGSize.zero, stuck = 0
        init(_ v: Windows.Visible, _ g: Group?, _ p: CGPoint) { number = v.number; start = v.frame; group = g; tiles = g?.tiles; pointer = p }
    }
    enum Target { case window(Windows.Visible), group(Group) }
    struct Meeting { let target: Target, frame: CGRect, numbers: Set<Int>, how: Liquid.Meeting }

    var dragging: Drag?, meeting: Meeting?
    /// Whether windows near this drag can be joined, so glass never appears for one that can't.
    private var joinable: [Int: Bool] = [:]
    /// Windows that were already close when it left its group. They're ignored until it has moved off.
    private var neighbours: Set<Int> = []
    /// Letting go of Shift a moment before the mouse still counts.
    private var lastMeeting: (Meeting, Date)?, lastTarget: (Int, Date)?
    private var dimmed: Group?, shifted = false, trailing: Timer?

    /// A normal drag moves a window, or its whole group. With Shift, glass reaches out to join what's near,
    /// and a window in a group can be swapped with another or taken out.
    private func watch(_ e: NSEvent) {
        let shift = e.modifierFlags.contains(HoldKey.join.flag)   // Shift, unless you chose another
        switch e.type {
        case .leftMouseDown:
            stopDragging()
            let p = pointer(), now = Windows.snapshot()
            if !now.overview, let top = visible(now).first(where: { $0.frame.contains(p) }) { begin(top) }
        case .leftMouseUp:
            stir()
            // Dropped in Mission Control, perhaps on another desktop. What came of it shows once that closes.
            if dragging != nil, Windows.snapshot().overview { return stopDragging() }
            // A quick flick can end before the window was seen moving.
            if let d = dragging, d.group != nil || d.moved || shift { follow(visible(), shift: shift) }
            release()
        case .flagsChanged:
            if dragging != nil { follow(visible(), shift: shift) }
        default:
            // Most drags aren't windows being moved, so look less often until one is.
            guard let d = dragging, Date().timeIntervalSince(lastLook) > (d.moved ? 0.012 : 0.05) else { return }
            // Without Shift, a window that isn't in a group can go anywhere it likes.
            if d.group == nil, !shift, !d.taken, meeting == nil, !shifted { return }
            lastLook = Date()
            let now = Windows.snapshot()
            if now.overview { return }
            follow(visible(now), shift: shift)
            // The window arrives a moment after the pointer, so look a few more times once it stops.
            var looks = 0
            trailing?.invalidate()
            trailing = .scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] t in
                MainActor.assumeIsolated {
                    looks += 1
                    let now = Windows.snapshot()
                    guard let self, self.dragging != nil, looks < 7, !now.overview else { return t.invalidate() }
                    self.follow(self.visible(now), shift: self.shifted)
                }
            }
        }
    }

    func begin(_ top: Windows.Visible) {
        shifted = false
        dragging = Drag(top, groups.first { !$0.asleep && $0.numbers.values.contains(top.number) }, pointer())
        joinable = [:]
        neighbours = []
        lastMeeting = nil
        lastTarget = nil
    }

    func follow(_ all: [Windows.Visible], shift: Bool = false) {
        guard var d = dragging, overviewAt == 0 else { return }
        shifted = shift
        guard let top = all.first(where: { $0.number == d.number }) else { return stopDragging() }
        if !d.moved {
            let sized = abs(top.frame.width - d.start.width) > 1 || abs(top.frame.height - d.start.height) > 1
            // It has to be the window itself moving, not something being dragged or resized inside it.
            guard sized ? d.group != nil : hypot(top.frame.minX - d.start.minX, top.frame.minY - d.start.minY) > 3 else { return }
            d.moved = true
            d.resizing = sized
            d.before = before(d.group)
            d.group?.held = true
            d.group?.restore = nil
            Toast.hush()
            hideControls()
            dragging = d
        }
        guard let g = d.group else { return reach(d, top, all, shift: shift) }
        if d.resizing { return stretch(g, d, top.frame) }
        if shift, Self.enabled { return lift(g, d, top) }
        if d.lifted {
            if let t = d.target { lastTarget = (t, Date()) }
            d.lifted = false; d.target = nil
            dragging = d
            slot.orderOut(nil)
            Tip.show(nil)
        }
        carry(g, d, top.frame)
    }

    /// Moves the rest of the group along with the window being dragged.
    private func carry(_ g: Group, _ d: Drag, _ frame: CGRect) {
        // macOS shrinks a window it's about to tile. Its place means nothing then.
        guard abs(frame.width - d.start.width) < 1, abs(frame.height - d.start.height) < 1, let from = d.tiles?.frame.origin else { return }
        let real = CGSize(width: frame.minX - d.start.minX, height: frame.minY - d.start.minY)
        g.tiles.frame.origin = CGPoint(x: from.x + real.width, y: from.y + real.height)
        unstick(g, d, frame, real)
        moveOthers(g, d)
    }

    /// macOS makes a slowly dragged window stick to where the edges beside it were when the drag began, even once those have
    /// moved. In a group that's right next to it, so the whole group would stick. One nudge past the edge frees it.
    private func unstick(_ g: Group, _ d: Drag, _ frame: CGRect, _ real: CGSize) {
        let p = pointer(), ahead = CGSize(width: p.x - d.pointer.x - real.width, height: p.y - d.pointer.y - real.height)
        var d = d
        // The pointer moves a little before the window comes along. The smallest lead seen so far is close to that.
        if abs(ahead.width) < abs(d.slack.width) { d.slack.width = ahead.width }
        if abs(ahead.height) < abs(d.slack.height) { d.slack.height = ahead.height }
        let others = d.tiles?.layout().windows.filter { g.numbers[$0.key] != d.number }.map(\.value) ?? []
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) <= 2 }
        let x = abs(ahead.width - d.slack.width) > 3 && real.width == d.last.width && others.contains { near(frame.maxX, $0.minX) || near(frame.minX, $0.maxX) || near(frame.minX, $0.minX) || near(frame.maxX, $0.maxX) }
        let y = abs(ahead.height - d.slack.height) > 3 && real.height == d.last.height && frame.minY > Screen.area(at: p).minY + 1 && others.contains { near(frame.maxY, $0.minY) || near(frame.minY, $0.maxY) || near(frame.minY, $0.minY) || near(frame.maxY, $0.maxY) }
        // Twice in a row, because the window also trails a little behind a quick pointer.
        d.stuck = x || y ? d.stuck + 1 : 0
        d.last = real
        if d.stuck >= 2, let e = g.wins.first(where: { g.numbers[$0.key] == d.number })?.value.element {
            d.stuck = 0
            let to = CGPoint(x: frame.minX + (x ? ahead.width - d.slack.width : 0), y: frame.minY + (y ? ahead.height - d.slack.height : 0))
            raising.async { AX.setOrigin(e, to) }
        }
        dragging = d
    }

    /// Makes room as one window is pulled by its own edge.
    private func stretch(_ g: Group, _ d: Drag, _ frame: CGRect) {
        guard var tiles = d.tiles, let id = g.numbers.first(where: { $0.value == d.number })?.key else { return }
        tiles.minimum = [:]   // sizes may be possible again, so find out afresh
        tiles.resized(id, from: d.start, to: frame)
        g.tiles = tiles
        moveOthers(g, d)
    }

    private func moveOthers(_ g: Group, _ d: Drag) {
        let plan = g.tiles.layout()
        g.plate.place(g.tiles.frame, plan.bars)
        mover.move(plan.windows.compactMap { id, r in g.numbers[id] == d.number ? nil : g.wins[id].map { ($0.element, r) } })
    }

    /// Shift is held, so only this window moves. Over another it swaps; outside the group it's free.
    private func lift(_ g: Group, _ d: Drag, _ top: Windows.Visible) {
        guard let id = g.numbers.first(where: { $0.value == d.number })?.key, let win = g.wins[id] else { return }
        var d = d
        let p = pointer(), places = g.tiles.layout().windows
        guard PlatePanel.around(g.tiles.frame).insetBy(dx: -26, dy: -26).contains(p) else {
            slot.orderOut(nil)
            g.held = false
            d.before.loose = []
            d.group = nil; d.lifted = false; d.target = nil; d.taken = true
            dragging = d
            neighbours = [-1]
            takeOut(id, from: g)
            Tip.show("Let go to take \(name(win)) out")
            return
        }
        d.lifted = true
        d.target = places.first { $0.key != id && $0.value.contains(p) }?.key
        dragging = d
        slot.show(places[d.target ?? id] ?? top.frame, swap: d.target != nil, behind: d.number)
        Tip.show(d.target == nil ? "Drop on a window to swap, or drag outside" : "Let go to swap", go: d.target != nil)
    }

    /// With Shift, glass stretches from the dragged window to whatever is beside it.
    private func reach(_ d: Drag, _ top: Windows.Visible, _ all: [Windows.Visible], shift: Bool) {
        guard shift, Self.enabled else {
            if let m = meeting, m.how.connected { lastMeeting = (m, Date()) }
            forget()
            Tip.show(nil)
            return
        }
        let others = all.filter { $0.number != top.number }
        var best: Meeting?, near: Set<Int> = []
        func consider(_ target: Target, _ frame: CGRect, _ numbers: Set<Int>) {
            guard let m = Liquid.meeting(top.frame, frame) else { return }
            near.formUnion(numbers)
            if d.taken, !neighbours.isDisjoint(with: numbers) || neighbours == [-1] { return }
            guard m.closeness > best?.how.closeness ?? -1 else { return }
            // Skip windows whose facing side is hidden behind another one.
            let y = (max(top.frame.minY, frame.minY) + min(top.frame.maxY, frame.maxY)) / 2, x = (max(top.frame.minX, frame.minX) + min(top.frame.maxX, frame.maxX)) / 2
            let side = switch m.edge {
            case .right: CGPoint(x: frame.maxX - 40, y: y)
            case .left: CGPoint(x: frame.minX + 40, y: y)
            case .bottom: CGPoint(x: x, y: frame.maxY - 40)
            case .top: CGPoint(x: x, y: frame.minY + 40)
            }
            // The middle can be right on a gap between two of the group's windows, so look a little further along too.
            let along: CGFloat = TileGroup.gap * 2, sideways = m.edge == .left || m.edge == .right
            let spots = [0, along, -along].map { CGPoint(x: side.x + (sideways ? 0 : $0), y: side.y + (sideways ? $0 : 0)) }
            guard let seen = spots.lazy.compactMap({ p in others.first { $0.frame.contains(p) } }).first, numbers.contains(seen.number) else { return }
            // Ask about both at once, so there's only one wait.
            let (a, b) = (canJoin(seen), canJoin(top, moving: true))
            guard a, b else { return }
            best = Meeting(target: target, frame: frame, numbers: numbers, how: m)
        }
        let grouped = Set(groups.flatMap(\.numbers.values))
        for g in groups where !g.asleep { consider(.group(g), g.tiles.frame, Set(g.numbers.values)) }
        for v in others where !grouped.contains(v.number) { consider(.window(v), v.frame, [v.number]) }
        if neighbours == [-1] { neighbours = near } else { neighbours.formIntersection(near) }

        if case .group(let g)? = best?.target { if dimmed !== g { undim(); dimmed = g; g.plate.dimmed = true } } else { undim() }
        guard let m = best else {
            forget()
            Tip.show(d.taken ? "Let go to take it out" : "Bring it beside a window to join")
            return
        }
        if meeting?.how.connected != true, m.how.connected { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        meeting = m
        liquid.show(still: m.frame, moving: top.frame, m.how, behind: all.last { m.numbers.contains($0.number) || $0.number == top.number }?.number ?? top.number)
        Tip.show(m.how.connected ? "Let go to join" : "A little closer", go: m.how.connected)
    }

    private func forget() { if meeting != nil { liquid.fade() }; meeting = nil; undim() }
    private func undim() { dimmed?.plate.dimmed = false; dimmed = nil }

    private func canJoin(_ v: Windows.Visible, moving: Bool = false) -> Bool {
        if let known = joinable[v.number] { return known }
        joinable[v.number] = false   // until its app answers
        let asked = dragging?.number
        Task {
            let yes = await ask { (moving ? Windows.matchMoving(v) : Windows.match(v)).map(Windows.canFit) ?? false }
            guard dragging?.number == asked else { return }
            joinable[v.number] = yes
            // Look again now, in case the pointer has stopped.
            if yes, joinable.values.allSatisfy({ $0 }) { follow(visible(), shift: shifted) }
        }
        return false
    }

    func release() {
        trailing?.invalidate()
        let d = dragging, recent = lastMeeting.flatMap { Date().timeIntervalSince($0.1) < 0.25 ? $0.0 : nil }, m = meeting ?? recent
        let target = d?.target ?? lastTarget.flatMap { Date().timeIntervalSince($0.1) < 0.25 ? $0.0 : nil }
        dragging = nil; meeting = nil
        slot.orderOut(nil)
        Tip.show(nil)
        undim()
        guard let d, d.moved else { return liquid.fade() }
        if let g = d.group {
            liquid.fade()
            // macOS may still be moving or tiling the window you let go of.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self, self.dragging?.group !== g else { return }
                g.held = false
                guard self.alive(g) else { return }
                if let target, let id = g.numbers.first(where: { $0.value == d.number })?.key, let a = g.wins[id], let b = g.wins[target] {
                    g.tiles.swap(id, target)
                    Toast.show("Swapped \(self.name(a, in: g)) and \(self.name(b, in: g))") { [weak self, weak g] in
                        guard let self, let g, self.alive(g), g.wins[id] != nil, g.wins[target] != nil else { return }
                        g.tiles.swap(id, target)
                        self.apply(g)
                    }
                }
                // The window stays where you let go of it, and the others line up with that.
                if target == nil, !d.lifted, !d.resizing, let from = d.tiles?.frame.origin, let now = self.visible().first(where: { $0.number == d.number })?.frame,
                   abs(now.width - d.start.width) < 1, abs(now.height - d.start.height) < 1 {
                    g.tiles.frame.origin = CGPoint(x: from.x + now.minX - d.start.minX, y: from.y + now.minY - d.start.minY)
                }
                g.tiles.fit(in: self.area(of: g))
                self.apply(g)
            }
            return
        }
        if let m, m.how.connected { return join(d, m) }
        liquid.fade()
        if d.taken { let b = d.before; Toast.show("It’s out of the group") { [weak self] in self?.undo(b) } }
    }

    private func stopDragging() {
        trailing?.invalidate()
        if dragging?.moved == true { dragging?.group?.held = false }
        dragging = nil
        slot.orderOut(nil)
        Tip.show(nil)
        forget()
        liquid.fade()
    }

    private func join(_ d: Drag, _ m: Meeting) {
        // The window has moved a little since, so look it up again by number.
        guard let now = visible().first(where: { $0.number == d.number }), let win = Windows.matchMoving(now) else { return liquid.fade() }
        let edge = m.how.edge, sideways = edge == .left || edge == .right, length = sideways ? now.frame.width : now.frame.height, id = newID()
        var tiles: TileGroup, group: Group, still: [Int], b = d.before
        switch m.target {
        case .group(let g):
            guard alive(g) else { return liquid.fade() }
            (tiles, group, still) = (g.tiles, g, Array(g.wins.keys))
            if !d.taken { b = before(g, [(win, d.start)]) }
        case .window(let v):
            guard let other = Windows.match(v) else { return liquid.fade() }
            let first = newID()
            tiles = TileGroup(frame: v.frame, window: first)
            (group, still) = (Group(tiles, [first: other]), [first])
            group.numbers[first] = v.number
            if !d.taken { b = Before(loose: [(win, d.start), (other, v.frame)]) }
        }
        tiles.add(id, at: edge, length: length)
        guard tiles.fit(in: inside(Screen.area(at: CGPoint(x: m.frame.midX, y: m.frame.midY)))) else {
            liquid.fade()
            return Toast.show("There isn’t enough room to join another window here")
        }
        group.tiles = tiles
        group.restore = nil
        group.wins[id] = win
        group.numbers[id] = d.number
        group.settling = true
        if !alive(group) { groups.append(group) }
        Toast.show("Joined") { [weak self] in self?.undo(b) }
        let ids = Array(group.wins.keys), wins = ids.map { group.wins[$0]! }, places = tiles.layout().windows, to = ids.map { places[$0]! }, at = ids.firstIndex(of: id)!
        let behind = visible().last { m.numbers.contains($0.number) || $0.number == d.number }?.number ?? d.number
        Task {
            let from = await ask { wins.map { AX.frame($0.element) ?? $0.frame } }
            try? await Task.sleep(for: .milliseconds(40))   // macOS is still letting go of the window
            await glide(wins, from: from, to: to) { frames in
                let rest = ids.indices.filter { still.contains(ids[$0]) }.map { frames[$0] }.reduce(CGRect.null) { $0.union($1) }
                self.liquid.show(still: rest, moving: frames[at], Liquid.Meeting(edge: edge, closeness: 1), behind: behind)
            }
            guard alive(group) else { return liquid.fade() }
            adopt(group)
            apply(group)
            startTimer()
            try? await Task.sleep(for: .milliseconds(60))
            liquid.clear()
        }
    }
}
