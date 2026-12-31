import AppKit
import JoindowCore

/// For development: `open -n Joindow.app --args --fit-test <pid> [pid]` runs the real window code on the three windows of
/// a test app and writes the results to Joindow-fit-test.txt. It never moves other apps' windows.
extension FitWindows {
    func selfTest(_ pid: pid_t, _ other: pid_t? = nil) async {
        let backdrop = TestBackdrop(), pictures = FileManager.default.temporaryDirectory
        backdrop.orderFrontRegardless()
        defer { backdrop.orderOut(nil) }
        var out: [String] = []
        func save() { try? out.joined(separator: "\n").write(to: pictures.appendingPathComponent("Joindow-fit-progress.txt"), atomically: true, encoding: .utf8) }
        func check(_ name: String, _ ok: Bool, _ note: String = "") { out.append("\(ok ? "ok  " : "FAIL") \(name) \(ok ? "" : note)"); save() }
        func frames(_ g: Group) -> [Int: CGRect] { g.wins.compactMapValues { AX.frame($0.element) } }
        func matches(_ g: Group) -> Bool { let real = frames(g); return g.tiles.layout().windows.allSatisfy { id, r in real[id].map { Windows.close($0, r) } ?? false } }
        func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func seen(_ w: Win) -> Windows.Visible? { let f = AX.frame(w.element) ?? .zero; return Windows.visible().first { $0.pid == w.pid && Windows.close($0.frame, f) } }
        func shoot(_ name: String) async { await testPicture("Joindow-" + name, pid, pictures) }
        /// The items in the Dock that stand for minimised windows.
        func dockItems() -> [(title: String, element: AXUIElement)] {
            guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first,
                  let list = (AX.value(AXUIElementCreateApplication(dock.processIdentifier), kAXChildrenAttribute) as? [AXUIElement])?.first(where: { AX.value($0, kAXRoleAttribute) as? String == kAXListRole }) else { return [] }
            return (AX.value(list, kAXChildrenAttribute) as? [AXUIElement] ?? []).filter { AX.value($0, kAXSubroleAttribute) as? String == "AXMinimizedWindowDockItem" }.map { (AX.value($0, kAXTitleAttribute) as? String ?? "", $0) }
        }

        only = [pid]
        for (i, w) in Windows.all(of: pid).enumerated() { AX.setFrame(w.element, there(CGFloat(200 + 60 * i), CGFloat(200 + 50 * i), 500, 380)) }
        await wait(0.4)
        let wins = Windows.all(of: pid).sorted { $0.title < $1.title }
        check("finds the windows", wins.count == 3 && wins.allSatisfy(Windows.canFit), "\(wins.count)")
        guard wins.count == 3 else { return finish(out) }
        let area = Screen.area(at: CGPoint(x: wins[0].frame.midX, y: wins[0].frame.midY)), old = wins.compactMap { AX.frame($0.element) }
        let ids = wins.map { _ in newID() }, room = area.insetBy(dx: 90, dy: 90)
        let g = make(Dictionary(uniqueKeysWithValues: zip(ids, wins)), TileGroup(frame: room, tree: JoindowCore.Layout.all(for: ids, in: room.size)[0].tree))
        await wait(1.8)
        await shoot("group")

        // The group itself
        check("windows go where the layout says", matches(g), "\(frames(g)) \(g.tiles.layout().windows)")
        let order = Windows.order(), mine = Windows.visible().filter { $0.pid == pid }.compactMap { order.firstIndex(of: $0.number) }
        check("the glass is directly behind the windows", g.plate.isVisible && mine.max().map { order.firstIndex(of: g.plate.windowNumber) == $0 + 1 } == true, "\(mine)")
        if let bar = g.tiles.layout().bars.first(where: { $0.axis == .row }) {
            g.plate.onStart(.bar(bar.id))
            for i in 1...40 { g.plate.onDrag(.bar(bar.id), CGSize(width: -4 * i, height: 0)); await wait(0.008) }
            g.plate.onEnd(); await wait(0.7)
            check("dragging a gap resizes the windows beside it", matches(g) && g.tiles.layout().bars.first { $0.id == bar.id }?.first == bar.first - 160)
        }
        let was = g.tiles.frame
        g.plate.onStart(.edges([.right, .bottom])); g.plate.onDrag(.edges([.right, .bottom]), CGSize(width: -200, height: -120)); g.plate.onEnd()
        await wait(0.8)
        check("dragging a corner resizes the group", matches(g) && abs(g.tiles.frame.width - was.width + 200) < 2 && abs(g.tiles.frame.height - was.height + 120) < 2)
        let small = g.tiles.frame

        // Controls
        pointer = { CGPoint(x: small.midX, y: small.maxY - 40) }; pointed(); await wait(0.3)
        let quiet = !controls.isVisible
        pointer = { CGPoint(x: small.midX, y: small.minY + 14) }; await wait(0.05); pointed(); await wait(0.4)
        let bar = Screen.flip(controls.frame)
        check("controls show only at the top, above the windows", quiet && controls.isVisible && bar.maxY <= small.minY - PlatePanel.rim && abs(bar.midX - small.midX) < 2, "\(quiet) \(bar) \(small)")
        await shoot("controls")
        pointer = { CGPoint(x: bar.midX, y: bar.midY) }; await wait(0.6)
        let kept = controls.isVisible
        act(.layout); await wait(0.7)
        await shoot("layouts")
        let cardOpen = card.isOpen
        act(.layout); await wait(0.4)
        check("they stay while you use them, and Layout opens and closes its card", kept && cardOpen && !card.isOpen)
        act(.fill); await wait(1)
        let full = matches(g) && g.tiles.frame == filled(self.area(of: g)) && Screen.flip(controls.frame).minY >= area.minY
        act(.fill); await wait(1)
        check("Fill covers the screen and goes back", full && matches(g) && g.tiles.frame == small, "\(full) \(g.tiles.frame) \(small)")
        controls.onStart()
        for i in 1...40 { controls.onDrag(CGSize(width: 2 * i, height: i)); await wait(0.008) }
        let follows = abs(Screen.flip(controls.frame).midX - g.tiles.frame.midX) < 2
        controls.onEnd(); await wait(0.8)
        check("the handle moves the group, and the bar goes along", follows && matches(g) && abs(g.tiles.frame.minX - small.minX - 80) < 3 && abs(g.tiles.frame.minY - small.minY - 40) < 3, "\(follows) \(g.tiles.frame) \(small)")
        pointer = { CGPoint(x: small.midX, y: small.maxY - 60) }; await wait(0.7)
        check("they go away when you point elsewhere", !controls.isVisible && shownFor == nil)
        g.tiles.frame = small; apply(g); await wait(0.7)
        for l in JoindowCore.Layout.all(for: g.tiles.tree.windows, in: small.size) {
            let ok = arrange(g, l.tree); await wait(0.9)
            check("layout: \(l.name)", ok && matches(g) && g.tiles.tree.resembles(l.tree), "\(frames(g)) \(g.tiles.layout().windows)")
        }
        arrange(g, JoindowCore.Layout.all(for: ids, in: small.size)[0].tree); await wait(0.9)

        // Normal drags
        if let id = ids.first, let w = g.wins[id], let r = AX.frame(w.element), let v = seen(w) {
            let from = CGPoint(x: r.midX, y: r.minY + 14)
            pointer = { from }; begin(v)
            for i in 1...20 { pointer = { CGPoint(x: from.x + CGFloat(3 * i), y: from.y + CGFloat(2 * i)) }; AX.setFrame(w.element, r.offsetBy(dx: CGFloat(3 * i), dy: CGFloat(2 * i))); follow(visible()); await wait(0.012) }
            await wait(0.1); follow(visible()); release(); await wait(1)
            check("dragging a title bar moves the whole group", g.wins.count == 3 && matches(g) && abs(g.tiles.frame.minX - small.minX - 60) < 3 && abs(g.tiles.frame.minY - small.minY - 40) < 3, "\(g.tiles.frame) from \(small), \(g.wins.count)")
            g.tiles.frame = small; apply(g); await wait(0.7)
        }
        if let w = g.wins[ids[0]], let r = AX.frame(w.element), let v = seen(w), let next = g.wins[ids[1]] {
            begin(v)
            for i in 1...15 { AX.setFrame(w.element, CGRect(x: r.minX, y: r.minY, width: r.width - CGFloat(6 * i), height: r.height)); await wait(0.02); follow(visible()) }
            await wait(0.15)
            let live = abs((AX.frame(next.element)?.minX ?? 0) - (r.maxX - 90 + TileGroup.gap)) < 4
            release(); await wait(0.9)
            check("neighbours follow live while one is pulled by its edge", live && matches(g) && g.wins.count == 3, "\(live) \(matches(g))")
            g.tiles.frame = small; arrange(g, JoindowCore.Layout.all(for: ids, in: small.size)[0].tree); await wait(0.8)
        }

        // Shift inside a group
        func liftOver(_ id: Int, to p: CGPoint) async {
            guard let w = g.wins[id], let r = AX.frame(w.element), let v = seen(w) else { return }
            let from = CGPoint(x: r.midX, y: r.minY + 14)
            w.bringForward(); await wait(0.25)   // pressing on a window brings it to the front
            pointer = { from }; begin(v)
            for i in 1...12 {
                let k = CGFloat(i) / 12, now = CGPoint(x: from.x + (p.x - from.x) * k, y: from.y + (p.y - from.y) * k)
                pointer = { now }
                AX.setFrame(w.element, r.offsetBy(dx: now.x - from.x, dy: now.y - from.y)); await wait(0.02)
                follow(visible(), shift: true)
            }
            await wait(0.1); follow(visible(), shift: true)
        }
        let target = g.tiles.layout().windows[ids[2]]!
        await liftOver(ids[0], to: CGPoint(x: target.midX, y: target.midY)); await wait(0.25)
        let still = g.tiles.frame == small, hint = Tip.text, slotShown = slot.isVisible
        await shoot("swap")
        release(); await wait(1.1)
        check("Shift and drag onto another window swaps them", still && hint == "Let go to swap" && slotShown && g.tiles.tree.windows == [ids[2], ids[1], ids[0]] && matches(g) && !slot.isVisible, "\(still) \(hint ?? "no hint") \(slotShown) \(g.tiles.tree.windows) \(matches(g))")
        await liftOver(ids[2], to: CGPoint(x: small.midX, y: small.minY + 200)); release(); await wait(0.9)
        check("letting go in its own place puts it back", g.wins.count == 3 && matches(g) && g.tiles.frame == small)
        let whole = before(g)
        await liftOver(ids[0], to: CGPoint(x: small.maxX - 160, y: small.maxY + 70))
        let gone = g.wins.count == 2
        release(); await wait(1)
        check("Shift and drag outside takes it out", gone && matches(g) && find(wins[0]) == nil, "\(gone) \(matches(g))")
        undo(whole); await wait(1.9)
        let again = groups.first
        check("Undo puts it back", groups.count == 1 && again?.wins.count == 3 && again.map(matches) == true, "\(groups.count) \(again?.wins.count ?? 0)")
        groups.forEach(end)

        // Joining
        AX.setFrame(wins[0].element, there(120, 160, 700, 600))
        AX.setFrame(wins[2].element, there(200, 820, 300, 200))
        AX.setFrame(wins[1].element, there(1250, 260, 460, 380))
        await wait(0.8)
        func approach(_ w: Win, _ shift: Bool) async -> [String] {
            guard let v = seen(w) else { return [] }
            begin(v)
            var states: [String] = []
            for x in stride(from: CGFloat(1200), through: 840, by: -20) {
                AX.setFrame(w.element, there(x, 260, 460, 380)); await wait(0.03)
                follow(Windows.visible().filter { $0.pid == pid }, shift: shift)
                if shift, [960, 900, 860].contains(x) { await wait(0.2); await shoot("join-\(Int(x))") }
                let now = meeting == nil ? "apart" : meeting!.how.connected ? "connected" : "reaching"
                if states.last != now { states.append(now) }
            }
            return states
        }
        let plain = await approach(wins[1], false); release(); await wait(0.6)
        check("a normal drag never joins", plain == ["apart"] && !liquid.isVisible && groups.isEmpty, "\(plain)")
        AX.setFrame(wins[1].element, there(1250, 260, 460, 380)); await wait(0.5)
        let steps = await approach(wins[1], true)
        check("with Shift, glass reaches out, then connects", steps == ["apart", "reaching", "connected"] && liquid.isVisible && Tip.text == "Let go to join", "\(steps)")
        release(); await wait(1.6)
        let a = AX.frame(wins[0].element) ?? .zero, b = AX.frame(wins[1].element) ?? .zero
        check("letting go joins them at the same height", groups.count == 1 && Windows.close(a, there(120, 160, 700, 600)) && abs(b.height - a.height) <= 4 && abs(b.width - 460) <= 4 && abs(b.minX - a.maxX - TileGroup.gap) <= 4 && !liquid.isVisible && groups.first?.plate.isVisible == true, "\(a) \(b)")
        await shoot("joined")
        // A third one below, joining the whole group.
        AX.setFrame(wins[2].element, there(300, 818, 500, 200)); await wait(0.4)
        if let v = seen(wins[2]), let pair = groups.first {
            begin(v)
            for y in stride(from: CGFloat(812), through: 776, by: -6) { AX.setFrame(wins[2].element, there(300, y, 500, 200)); await wait(0.04); follow(Windows.visible().filter { $0.pid == pid }, shift: true) }
            release(); await wait(1.6)
            let c = AX.frame(wins[2].element) ?? .zero, f = pair.tiles.frame
            check("a third window joins the whole group", groups.count == 1 && pair.wins.count == 3 && matches(pair) && abs(c.width - f.width) <= 4 && c.minY > a.maxY - 4, "\(groups.count) \(pair.wins.count) \(c) \(f)")
        }

        // The Dock
        if let g = groups.first {
            let places = frames(g), items = dockItems().count
            showControls(g); act(.minimise); await wait(2.4)
            let now = dockItems(), hidden = g.wins.values.allSatisfy { AX.frame($0.element).map(Stash.parked) ?? false }
            let focus = NSWorkspace.shared.frontmostApplication.flatMap { AX.value(AXUIElementCreateApplication($0.processIdentifier), kAXFocusedWindowAttribute) }
            check("a minimised group is one item in the Dock", now.count == items + 1 && hidden && !g.plate.isVisible && Stash.items.count == 3 && Stash.watching != nil, "\(items) then \(now.count), hidden \(hidden), written down \(Stash.items.count), helper \(Stash.watching != nil)")
            check("typing doesn't go to a hidden window", !g.wins.values.contains { w in focus.map { CFEqual($0, w.element) } ?? false })
            check("the menu lists it too", inDock.count == 1 && place(of: wins[0]) == "In the Dock")
            if let item = now.first(where: { n in n.title == inDock.first?.title }) { AXUIElementPerformAction(item.element, kAXPressAction as CFString) }
            await wait(2.4)
            check("clicking it brings the whole group back", !g.asleep && dockItems().count == items && matches(g) && frames(g).allSatisfy { Windows.close($0.value, places[$0.key]!) } && g.plate.isVisible && Stash.items.isEmpty, "\(g.asleep) \(dockItems().count) \(matches(g)) \(g.plate.isVisible) \(Stash.items.count)")
            sleep(g); await wait(2.6)
            NSRunningApplication(processIdentifier: pid)?.activate()
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            await wait(3.2)
            check("switching to its app brings it back too", !g.asleep && matches(g) && dockItems().count == items, "\(g.asleep) \(matches(g))")
            sleep(g); await wait(2)
            putBack(); await wait(0.8)
            check("quitting puts everything back", matches(g) && dockItems().count == items && Stash.items.isEmpty)
            await wait(0.6)
            // The yellow button
            let whole = before(g)
            AXUIElementSetAttributeValue(wins[2].element, kAXMinimizedAttribute as CFString, kCFBooleanTrue); await wait(2)
            check("minimising one window takes it out of the group", g.wins.count == 2 && matches(g) && g.plate.isVisible && find(wins[2]) == nil, "\(g.wins.count) \(matches(g)) \(g.plate.isVisible)")
            undo(whole); await wait(2.4)
            check("Undo brings it back up", groups.count == 1 && groups[0].wins.count == 3 && matches(groups[0]), "\(groups.count)")
            await savedTest(pid, wins, check, wait, matches)
            await returnTest(check, wait)
        }
        groups.forEach(end)
        // The app was closed and opened again, so it has a new number.
        let pid = wins[0].app?.isTerminated == false ? pid : NSRunningApplication.runningApplications(withBundleIdentifier: "dev.local.jointest").first?.processIdentifier ?? pid
        if let other { only = [pid, other]; await mixedTest(Windows.all(of: pid), Windows.all(of: other), other, check, wait) }
        for (w, r) in zip(wins, old) { AX.setFrame(w.element, r) }

        let dock = DockWindows(), found = dock.selfTest()
        check("finds running apps in the Dock", found.apps > 0 && found.right == found.apps, "\(found)")
        await clipboardTest(check, wait)
        finish(out)
    }

    private func finish(_ out: [String]) { try? out.joined(separator: "\n").write(to: FileManager.default.temporaryDirectory.appendingPathComponent("Joindow-fit-test.txt"), atomically: true, encoding: .utf8) }

    private func savedTest(_ pid: pid_t, _ wins: [Win], _ check: (String, Bool, String) -> Void, _ wait: (Double) async -> Void, _ matches: (Group) -> Bool) async {
        guard let g = groups.first, let app = NSRunningApplication(processIdentifier: pid), app.bundleIdentifier != nil else { return check("the test app can be saved", false, "") }
        SavedGroups.all = []
        let tree = g.tiles.tree, size = g.tiles.frame.size
        save(g, as: "Test")
        guard let saved = SavedGroups.all.first else { return check("saves a group", false, "") }
        check("saves a group", saved.members.count == 3 && saved.apps == app.localizedName, "\(saved.members.count) \(saved.apps)")
        end(g)
        for (i, w) in wins.enumerated() { AX.setFrame(w.element, there(CGFloat(200 + 90 * i), CGFloat(150 + 70 * i), 500, 350)) }
        await wait(0.5)
        pointer = { there(500, 500).origin }
        open(saved); await wait(2.4)
        // The same windows in the same places, not just any three.
        let titles = groups.first.map { g in g.tiles.tree.windows.map { g.wins[$0]?.title ?? "" } }
        check("opening it puts the same windows back", groups.count == 1 && matches(groups[0]) && titles == saved.tree.windows.map { saved.members[$0]!.title } && abs(groups[0].tiles.frame.width - size.width) < 3 && saved.tree.windows.count == tree.windows.count, "\(groups.count) \(titles ?? [])")
        groups.forEach(end)
        app.terminate(); await wait(1.5)
        only = nil
        open(saved)
        for _ in 0..<30 where groups.isEmpty { await wait(0.4) }
        await wait(2.4)
        check("opening it starts apps that were closed", groups.count == 1 && groups.first?.wins.count == 3 && groups.first.map(matches) == true, "\(groups.count) \(groups.first?.wins.count ?? 0)")
        groups.forEach(end)
        SavedGroups.all = []
    }

    /// Groups come back after Joindow, or the whole Mac, restarts. A second FitWindows plays the part of the next run.
    private func returnTest(_ check: (String, Bool, String) -> Void, _ wait: (Double) async -> Void) async {
        func app() -> NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: "dev.local.jointest").first { !$0.isTerminated } }
        func windows() -> [Win] { app().map { Windows.all(of: $0.processIdentifier).sorted { $0.title < $1.title } } ?? [] }
        func written() -> OpenGroups? { Store.read(OpenGroups.self, OpenGroups.file) }
        func matches(_ g: Group?) -> Bool { g.map { g in g.tiles.layout().windows.allSatisfy { id, r in g.wins[id].flatMap { AX.frame($0.element) }.map { Windows.close($0, r) } ?? false } } ?? false }
        let wins = windows(), ids = wins.map { _ in newID() }, room = there(220, 140, 1100, 640)
        guard wins.count == 3 else { return check("the test app is open again", false, "\(wins.count)") }
        frozen = false
        let g = make(Dictionary(uniqueKeysWithValues: zip(ids, wins)), TileGroup(frame: room, tree: JoindowCore.Layout.all(for: ids, in: room.size)[0].tree))
        await wait(5.5)
        let old = written(), perms = (try? FileManager.default.attributesOfItem(atPath: Store.folder.appendingPathComponent(OpenGroups.file).path))?[.posixPermissions] as? Int
        check("open groups are written down", old?.groups.count == 1 && old?.start == OpenGroups.thisStart && old?.groups[0].members.values.map(\.what.title).sorted() == wins.map(\.title) && old?.groups[0].members.values.allSatisfy { $0.number != nil } == true && perms == 0o600, "\(String(describing: old))")
        guard let old, let first = old.groups.first else { return }
        let tree = first.tree.windows.map { first.members[$0]!.what.title }, places = Dictionary(uniqueKeysWithValues: first.tree.windows.map { (first.members[$0]!.what.title, first.members[$0]!.frame) })
        frozen = true   // from here on this one has "quit"
        end(g)
        func next(_ record: OpenGroups) -> FitWindows { let f = FitWindows(listening: false); Store.write(record, OpenGroups.file); f.frozen = true; return f }
        func titles(_ f: FitWindows) -> [String] { f.groups.first.map { g in g.tiles.tree.windows.map { g.wins[$0]?.title ?? "" } } ?? [] }

        let again = next(old)
        again.bringBack(until: 12); await wait(2.6)
        check("the group is back after Joindow restarts", again.groups.count == 1 && titles(again) == tree && matches(again.groups.first) && again.groups[0].plate.isVisible, "\(titles(again)) \(tree)")
        again.groups.forEach(again.end)

        AX.setFrame(wins[2].element, there(1380, 700, 380, 260)); await wait(0.6)
        let moved = next(old)
        moved.bringBack(until: 12); await wait(4)
        let patient = moved.groups.isEmpty
        await wait(6)
        check("a window you moved meanwhile stays where you put it", patient && moved.groups.count == 1 && moved.groups[0].wins.count == 2 && moved.find(wins[2]) == nil && AX.frame(wins[2].element).map { Windows.close($0, there(1380, 700, 380, 260)) } == true, "\(patient) \(titles(moved))")
        moved.groups.forEach(moved.end)

        // The Mac restarted: other window numbers, apps that open late, windows somewhere else.
        guard let was = app(), let url = was.bundleURL else { return check("the test app can be reopened", false, "") }
        was.terminate(); await wait(1.5)
        let later = next(OpenGroups(start: "another start", groups: old.groups))
        later.bringBack(until: 40); await wait(2)
        let waited = later.groups.isEmpty && later.awaited.count == 1
        let how = NSWorkspace.OpenConfiguration(); how.activates = false
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: how)
        for _ in 0..<30 where later.groups.isEmpty { await wait(0.4) }
        await wait(2)
        check("the group is back after the Mac restarts, once its app is open", waited && later.groups.count == 1 && titles(later) == tree && windows().allSatisfy { w in places[w.title].map { Windows.close($0, w.frame) } ?? false } && later.awaited.isEmpty, "\(waited) \(titles(later)) \(windows().map(\.frame)) \(places)")
        // Turning the Mac off closes the apps first. That mustn't look like closing the windows yourself.
        later.frozen = false
        later.freeze()
        app()?.terminate(); await wait(5)
        check("turning the Mac off keeps the groups written down", later.groups.isEmpty && written()?.groups.count == 1 && written()?.start == OpenGroups.thisStart, "\(later.groups.count) \(written()?.groups.count ?? -1)")
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: how); await wait(2)
        later.groups.forEach(later.end)
        frozen = false
        writeNow()
        check("nothing is left to bring back afterwards", written()?.groups.isEmpty == true, "")
    }

    /// Windows from two apps in one group. The second app adds a tab on SIGUSR1 and hides a window on SIGUSR2.
    private func mixedTest(_ a: [Win], _ b: [Win], _ other: pid_t, _ check: (String, Bool, String) -> Void, _ wait: (Double) async -> Void) async {
        // The first one is the one that won't shrink and gets the tab.
        let b = b.sorted { $0.title > $1.title }
        guard let mine = a.first, b.count == 3 else { return check("finds the second app", false, "\(a.count) \(b.count)") }
        for w in b.dropFirst() { AX.setFrame(w.element, there(1500, 700, 300, 220)) }
        let x = newID(), y = newID(), room = Screen.area(at: there(400, 400).origin).insetBy(dx: 60, dy: 60)
        let g = make([x: mine, y: b[0]], TileGroup(frame: room, tree: JoindowCore.Layout.all(for: [x, y], in: room.size)[0].tree))
        await wait(2.4)
        let real = g.wins.compactMapValues { AX.frame($0.element) }
        check("a window that won't shrink gets the room it needs", g.wins.count == 2 && g.tiles.layout().windows.allSatisfy { id, r in real[id].map { Windows.close($0, r) } ?? false } && (AX.frame(b[0].element)?.width ?? 0) >= 1099, "\(real) \(g.tiles.layout().windows)")
        // Freeze the second app for a while. Joindow has to stay quick and keep the group.
        kill(other, SIGSTOP)
        var slowest = 0.0
        for _ in 0..<80 { let t = Date(); await wait(0.03); slowest = max(slowest, Date().timeIntervalSince(t) - 0.03) }
        kill(other, SIGCONT)
        await wait(0.5)
        check("a frozen app doesn't slow Joindow down", slowest < 0.1 && g.wins.count == 2 && g.plate.isVisible, "\(Int(slowest * 1000)) ms")
        // Cover the group with a window of the first app, then bring only the second app's window forward.
        AX.setFrame(a[2].element, there(300, 250, 900, 500)); a[2].bringForward()
        await wait(0.9)
        func place(_ n: Int?) -> Int { n.flatMap { Windows.order().firstIndex(of: $0) } ?? 999 }
        let cover = Windows.visible().first { v in v.pid == a[2].pid && v.frame.width == 900 }?.number, ids = Array(g.wins.keys)
        let covered = ids.allSatisfy { place(g.numbers[$0]) > place(cover) }
        // Pointing at the top of a covered group mustn't bring up its controls.
        let top = g.tiles.frame
        pointer = { CGPoint(x: top.midX, y: there(0, 262).minY) }; g.tiles.frame.origin.y = there(0, 250).minY; pointed(); g.tiles.frame = top
        check("controls stay away from a covered group", covered && shownFor == nil, "\(covered)")
        hideControls()
        b[0].bringForward()
        await wait(1.2)
        check("bringing one window forward brings the group", covered && ids.allSatisfy { place(g.numbers[$0]) < place(cover) } && place(g.plate.windowNumber) < place(cover), "\(covered) cover \(place(cover)), group \(ids.map { place(g.numbers[$0]) }), glass \(place(g.plate.windowNumber))")
        let number = g.numbers.values.sorted()
        kill(other, SIGUSR1); await wait(1.8)
        check("switching to another tab keeps the group", groups.count == 1 && g.wins.count == 2 && g.numbers.values.sorted() != number && g.plate.isVisible, "\(groups.count) \(g.wins.count) \(g.numbers.values.sorted() != number) \(g.plate.isVisible)")
        mine.app?.hide(); await wait(1.4)
        let kept = g.wins.count == 2 && !g.plate.isVisible
        mine.app?.unhide(); await wait(1.6)
        check("hiding an app and showing it keeps the group", kept && groups.count == 1 && g.wins.count == 2 && g.plate.isVisible, "\(kept) \(g.wins.count) \(g.plate.isVisible)")
        kill(other, SIGUSR2); await wait(2.8)
        check("closing a window ends its place in the group", groups.isEmpty && !g.plate.isVisible, "\(groups.count) \(g.wins.count)")
        groups.forEach(end)
    }

    /// Uses a clipboard of its own, so yours isn't touched.
    /// `--clip-test` runs only the clipboard's part. It needs no windows and leaves the screen alone.
    func clipTestOnly() async {
        guard Store.folder.lastPathComponent == "Joindow-test" else { return }   // never near the real history
        var out: [String] = []
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Joindow-clip-test.txt")
        await clipboardTest({ out.append("\($1 ? "ok  " : "FAIL") \($0) \($1 ? "" : $2)"); try? out.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8) }, { try? await Task.sleep(for: .seconds($0)) })
    }

    private func clipboardTest(_ check: (String, Bool, String) -> Void, _ wait: (Double) async -> Void) async {
        let board = NSPasteboard(name: .init("joindow-test-\(getpid())"))
        // Only for this run, on top of the real settings, so nothing stays behind if it's cut off.
        func set(_ key: String, _ value: Any) { UserDefaults.standard.setVolatileDomain(UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain).merging([key: value]) { $1 }, forName: UserDefaults.argumentDomain) }
        for (key, value) in ClipSettings.defaults { set(key, value) }
        defer { board.releaseGlobally() }
        try? FileManager.default.removeItem(at: Store.folder.appendingPathComponent("clipboard.json"))
        let c = Clipboard(board)
        func items() -> [Clip] { c.model.history.items }
        board.clearContents(); board.setString("Hello", forType: .string); board.setData(Data("{\\rtf1 Hello}".utf8), forType: .rtf); c.look()
        check("remembers text with its formatting", items().first?.text == "Hello" && items().first?.extra.count == 1, "")
        // A file of our own: macOS asks for an administrator's permission when an app copies a protected one.
        let mine = Store.folder.appendingPathComponent("copied.txt")
        try? "x".write(to: mine, atomically: true, encoding: .utf8)
        board.clearContents(); board.setString("secret", forType: .string); board.setString("", forType: .init("org.nspasteboard.ConcealedType")); c.look()
        check("never remembers a password", items().count == 1, "\(items().count)")
        let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
        board.clearContents(); board.setData(picture, forType: .png); c.look(); await wait(0.5)
        check("remembers a picture", items().first?.kind == .image && items().first.flatMap(ClipPicture.of) != nil && items().first?.title == "Picture, 40 × 30", items().first?.title ?? "")
        board.clearContents(); board.writeObjects([mine as NSURL]); c.look()
        check("remembers a file", items().first?.kind == .files && items().first?.title == mine.lastPathComponent, items().first?.title ?? "")
        let text = items().last!, image = items()[1]
        let ok = c.put(text) && board.string(forType: .string) == "Hello" && board.data(forType: .rtf) != nil && c.put(image) && board.data(forType: .png) == picture && c.put(items()[0]) && (board.readObjects(forClasses: [NSURL.self]) as? [URL])?.first?.lastPathComponent == mine.lastPathComponent
        c.look()
        check("puts each one back, without remembering it twice", ok && items().count == 3, "\(ok) \(items().count)")
        set(ClipSettings.pictures, false); set(ClipSettings.files, false)
        board.clearContents(); board.setData(picture, forType: .png); c.look(); await wait(0.4)
        board.clearContents(); board.writeObjects([mine as NSURL]); c.look()
        check("pictures and files can be left out", items().count == 3, "\(items().count)")
        set(ClipSettings.plain, true)
        check("formatting can be removed", c.put(text) && board.string(forType: .string) == "Hello" && board.data(forType: .rtf) == nil, "")
        // The small test app has no id to ignore, so make sure one that has is in front.
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == nil { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate(); await wait(0.8) }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
        set(ClipSettings.ignored, [front])
        board.clearContents(); board.setString("From an app to ignore", forType: .string); c.look()
        check("apps can be left out", items().count == 3, "\(items().count) \(front)")
        set(ClipSettings.ignored, []); set(ClipSettings.on, false)
        board.clearContents(); board.setString("While off", forType: .string); c.look()
        check("it can be turned off", items().count == 3, "\(items().count)")
        for (key, value) in ClipSettings.defaults { set(key, value) }
        c.saveNow()
        check("keeps them for next time", Clipboard(board).model.history == c.model.history, "")
        let perms = (try? FileManager.default.attributesOfItem(atPath: Store.folder.appendingPathComponent("clipboard.json").path))?[.posixPermissions] as? Int
        check("only you can read the saved history", perms == 0o600, "\(perms ?? 0)")
    }

    /// `--perf-test <pid>` measures how much of the processor Joindow uses while nothing is happening.
    func perfTest(_ pid: pid_t) async {
        var out: [String] = []
        func used() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
        func measure(_ name: String, _ s: Double) async {
            let a = used(), t = Date()
            try? await Task.sleep(for: .seconds(s))
            out.append(String(format: "%@: %.2f%%", name, (used() - a) / Date().timeIntervalSince(t) * 100))
        }
        func time(_ name: String, _ n: Int, _ f: () -> Void) { let t = Date(); for _ in 0..<n { f() }; out.append(String(format: "%@: %.2f ms", name, Date().timeIntervalSince(t) / Double(n) * 1000)) }
        func memory(_ name: String) {
            var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
            _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
            out.append(String(format: "memory, %@: %.1f MB", name, Double(i.phys_footprint) / 1_048_576))
        }
        only = [pid]
        memory("at the start")
        var asked = used()
        let answer = await Updates.shared.test(as: "0.0.1")
        asked = used() - asked
        out.append(String(format: "checking for an update, %@: %.0f ms of work", answer.hasPrefix("found") ? "found" : "failed", asked * 1000))
        memory("after checking for an update")
        var full = ClipHistory()
        for i in 0..<500 { full.add(Clip(kind: .text, text: "Line \(i) " + String(repeating: "some words to look through ", count: 40), extra: ["public.html": Data(count: 4000)], app: "com.apple.Notes", appName: "Notes", date: Date()), limit: 500) }
        time("searching 500 items", 20) { _ = full.find("line 49 words") }
        time("saving 500 items, in the background", 5) { Store.write(full, "perf.json") }
        let model = ClipModel(full), panel = CardPanel()
        time("opening the clipboard with 500 items", 1) { panel.show(ClipView(model: model), near: there(700, 500), side: .below, key: false); panel.displayIfNeeded() }
        try? await Task.sleep(for: .seconds(1))
        await measure("the clipboard open", 3)
        panel.dismiss()
        try? await Task.sleep(for: .seconds(0.5))
        time("listing the windows", 50) { _ = Windows.visible() }
        await measure("no group", 5)
        let wins = Windows.all(of: pid), ids = wins.map { _ in newID() }, room = there(200, 150, 1200, 700)
        let g = make(Dictionary(uniqueKeysWithValues: zip(ids, wins)), TileGroup(frame: room, tree: JoindowCore.Layout.all(for: ids, in: room.size)[0].tree))
        try? await Task.sleep(for: .seconds(2.5))
        await measure("a group on screen", 6)
        sleep(g)
        try? await Task.sleep(for: .seconds(3))
        await measure("a group in the Dock", 6)
        end(g)
        try? await Task.sleep(for: .seconds(1))
        // One window of the app stays out of the group and lies over it, like a second browser window.
        if wins.count > 2 {
            let two = Dictionary(uniqueKeysWithValues: zip(ids, wins.prefix(2))), loose = wins[2]
            AX.setFrame(loose.element, there(500, 300, 500, 400))
            let h = make(two, TileGroup(frame: room, tree: JoindowCore.Layout.all(for: Array(ids.prefix(2)), in: room.size)[0].tree))
            loose.bringForward()
            try? await Task.sleep(for: .seconds(2.5))
            await measure("a group under another window of its app", 6)
            let before = used(), n = 10
            for i in 0..<n {
                (i % 2 == 0 ? wins[0] : loose).bringForward()
                try? await Task.sleep(for: .seconds(1))
            }
            out.append(String(format: "switching between the two: %.0f ms of work each time", (used() - before) / Double(n) * 1000))
            try? await Task.sleep(for: .seconds(2))
            await measure("after switching", 6)
            end(h)
        }
        memory("at the end")
        try? out.joined(separator: "\n").write(to: FileManager.default.temporaryDirectory.appendingPathComponent("Joindow-perf.txt"), atomically: true, encoding: .utf8)
    }

    /// `--park-test <pid>` puts a group in the Dock and stays there, to see what happens when Joindow is killed.
    func parkTest(_ pid: pid_t) async {
        let wins = Windows.all(of: pid), ids = wins.map { _ in newID() }, room = there(200, 150, 1200, 700)
        let g = make(Dictionary(uniqueKeysWithValues: zip(ids, wins)), TileGroup(frame: room, tree: JoindowCore.Layout.all(for: ids, in: room.size)[0].tree))
        try? await Task.sleep(for: .seconds(1.8))
        sleep(g)
        try? await Task.sleep(for: .seconds(2))
        Self.writeFrames(pid, "Joindow-parked.txt")
    }
    static func writeFrames(_ pid: pid_t, _ name: String) {
        let text = Windows.all(of: pid).sorted { $0.title < $1.title }.map { "\($0.title): \($0.frame) \(Stash.parked($0.frame) ? "AT THE EDGE" : "on screen")" }.joined(separator: "\n")
        try? text.write(to: FileManager.default.temporaryDirectory.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
}
