import AppKit
import JoindowCore

/// The groups that are open now, written down so they can come back after Joindow or the Mac restarts.
struct OpenGroups: Codable {
    struct Member: Codable { let what: SavedGroup.Member, pid: pid_t, number: Int?, frame: CGRect }
    struct Group: Codable { let tree: Tile, frame: CGRect, members: [Int: Member] }
    /// Which start of the Mac this was. Window numbers mean nothing after another one.
    let start: String, groups: [Group]

    static let file = "open-groups.json", setting = "groupsReturn"
    static var enabled: Bool { UserDefaults.standard.object(forKey: setting) as? Bool ?? true }
    static let thisStart: String = {
        var size = 0
        sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0)
        var name = [CChar](repeating: 0, count: size + 1)
        sysctlbyname("kern.bootsessionuuid", &name, &size, nil, 0)
        return String(cString: name)
    }()

    /// Finds a group's windows. Right after a restart only the same title or file counts; `loose` also takes an app's only window.
    static func find(_ g: Group, same: Bool, loose: Bool) -> [Int: Win] {
        var found: [Int: Win] = [:]
        let screen = same ? Windows.visible() : []
        for id in g.tree.windows {
            guard let m = g.members[id] else { continue }
            // Joindow was closed for a while, but the window never was. If it has been moved since, leave it alone.
            if same, kill(m.pid, 0) == 0, NSRunningApplication(processIdentifier: m.pid)?.bundleIdentifier == m.what.bundle {
                if let v = screen.first(where: { $0.number == m.number && $0.pid == m.pid && Windows.close($0.frame, m.frame, 8) }) { found[id] = Windows.match(v) }
                continue
            }
            let all = NSRunningApplication.runningApplications(withBundleIdentifier: m.what.bundle).flatMap { Windows.all(of: $0.processIdentifier) }
            let open = all.filter { w in !w.minimized && !Stash.parked(w.frame) && !found.values.contains { $0.same(w) } && (!same || Windows.close(w.frame, m.frame, 8)) }
            let only = loose && all.count == 1 && g.members.values.filter { $0.what.bundle == m.what.bundle }.count == 1
            found[id] = open.first { !$0.title.isEmpty && $0.title == m.what.title } ?? open.first { m.what.document != nil && SavedGroups.document($0) == m.what.document } ?? (only ? open.first : nil)
        }
        return found.filter { Windows.canFit($0.value) }
    }
}

extension FitWindows {
    // MARK: Writing groups down

    /// Waits a little, so a drag or an app that's quitting doesn't write it down again and again.
    func writeSoon() {
        guard !frozen, writing == nil else { return }
        writing = Task {
            try? await Task.sleep(for: .seconds(3))
            writing = nil
            let now = open()
            let members = await ask { now.map { $0.wins.compactMapValues(Self.describe) } }
            guard !frozen else { return }
            write(now, members)
        }
    }
    /// Right now, before Joindow quits or the Mac turns off.
    func writeNow() {
        guard !frozen else { return }
        writing?.cancel()
        let now = open()
        write(now, now.map { $0.wins.compactMapValues(Self.describe) })
    }
    /// The Mac is about to turn off and will close every app. Remember the groups as they were before that.
    func freeze() {
        writeNow()
        frozen = true
        // Unless it was called off.
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in self?.frozen = false; self?.writeSoon() }
    }

    private func open() -> [Group] { groups.filter { $0.wins.count > 1 } }
    nonisolated static func describe(_ w: Win) -> SavedGroup.Member? {
        guard let app = w.app, let bundle = app.bundleIdentifier else { return nil }
        // Titles change, so read this one now.
        return SavedGroup.Member(bundle: bundle, app: app.localizedName ?? w.name, title: AX.value(w.element, kAXTitleAttribute) as? String ?? w.title, document: SavedGroups.document(w))
    }
    private func write(_ groups: [Group], _ described: [[Int: SavedGroup.Member]]) {
        let all = zip(groups, described).compactMap { g, what -> OpenGroups.Group? in
            let ids = g.tiles.tree.windows, places = g.tiles.layout().windows
            var members: [Int: OpenGroups.Member] = [:]
            for id in ids { if let w = g.wins[id], let m = what[id], let r = (g.asleep ? g.homes[id] : g.actual[id]) ?? places[id] { members[id] = .init(what: m, pid: w.pid, number: g.numbers[id], frame: r) } }
            return members.count == ids.count ? .init(tree: g.tiles.tree, frame: g.tiles.frame, members: members) : nil
        }
        Store.write(OpenGroups(start: OpenGroups.thisStart, groups: all + awaited), OpenGroups.file)
    }

    // MARK: Bringing them back

    /// Joins last time's groups again. After a restart the apps open one by one, so keep looking for five minutes.
    func bringBack(until limit: Double = 300) {
        guard OpenGroups.enabled, let old = Store.read(OpenGroups.self, OpenGroups.file), !old.groups.isEmpty else { return }
        awaited = old.groups
        let same = old.start == OpenGroups.thisStart, began = Date()
        Task {
            while !awaited.isEmpty, case let age = Date().timeIntervalSince(began), age < limit {
                // Wait for all of its windows at first, then make do with the ones that are there.
                for (n, g) in awaited.enumerated().reversed() {
                    let found = await ask { OpenGroups.find(g, same: same, loose: age > 20) }.filter { find($0.value) == nil && only?.contains($0.value.pid) != false }
                    guard found.count == g.tree.windows.count || found.count > 1 && age > (same ? 6 : 45) else { continue }
                    awaited.remove(at: n)
                    join(g, found)
                }
                try? await Task.sleep(for: .seconds(age < 20 ? 1 : 3))
            }
            awaited = []
            writeSoon()
        }
    }

    private func join(_ old: OpenGroups.Group, _ found: [Int: Win]) {
        var tree: Tile? = old.tree
        for id in old.tree.windows where found[id] == nil { tree = tree?.without(id) }
        guard let tree else { return }
        let names = Dictionary(uniqueKeysWithValues: tree.windows.map { ($0, newID()) })
        var tiles = TileGroup(frame: old.frame, tree: tree.renamed { names[$0]! })
        guard tiles.fit(in: room(at: CGPoint(x: old.frame.midX, y: old.frame.midY))) else { return }
        let g = make(Dictionary(uniqueKeysWithValues: tree.windows.map { (names[$0]!, found[$0]!) }), tiles, raising: false)
        Toast.show("Your group is back") { [weak self, weak g] in if let self, let g, self.alive(g) { self.end(g) } }
    }
}
