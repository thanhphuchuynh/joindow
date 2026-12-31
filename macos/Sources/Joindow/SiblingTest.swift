import AppKit
import JoindowCore

/// For development: `open -n Joindow.app --args --sibling-test <pid> <pid> [tool]` checks a group when one of its apps has
/// other windows too, such as two browser windows of which only one is in the group. `tool` shows all windows (`app`),
/// Mission Control (`all`) or the desktop (`desktop`), and puts them away when it's run again.
extension FitWindows {
    func siblingTest(_ pid: pid_t, _ other: pid_t, _ tool: String?) async {
        let backdrop = TestBackdrop(), file = FileManager.default.temporaryDirectory.appendingPathComponent("Joindow-sibling-test.txt")
        backdrop.orderFrontRegardless()
        var out: [String] = []
        func save() { try? out.joined(separator: "\n").write(to: file.deletingPathExtension().appendingPathExtension("progress"), atomically: true, encoding: .utf8) }
        func check(_ name: String, _ ok: Bool, _ note: String = "") { out.append("\(ok ? "ok  " : "FAIL") \(name) \(ok ? "" : note)"); save() }
        func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        defer { try? out.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8); backdrop.orderOut(nil) }

        only = [pid, other]
        let mine = Windows.all(of: pid).sorted { $0.title < $1.title }, theirs = Windows.all(of: other).sorted { $0.title < $1.title }
        guard mine.count == 3, theirs.count == 3 else { return check("finds the windows", false, "\(mine.count) \(theirs.count)") }
        // A is joined with N. B and D belong to the same apps but aren't in the group.
        let a = mine[0], b = mine[1], n = theirs[0], d = theirs[1]
        let place = there(160, 150, 1200, 640), spotB = there(420, 260, 560, 420), spotD = there(520, 330, 620, 380)
        AX.setFrame(mine[2].element, there(1420, 800, 260, 180)); AX.setFrame(theirs[2].element, there(1420, 560, 260, 180))
        AX.setFrame(b.element, spotB); AX.setFrame(d.element, spotD)
        let x = newID(), y = newID()
        var g = make([x: a, y: n], TileGroup(frame: place, tree: JoindowCore.Layout.all(for: [x, y], in: place.size)[0].tree))
        await wait(2)

        func number(_ w: Win) -> Int { let f = AX.frame(w.element) ?? .zero; return Windows.visible().first { $0.pid == w.pid && Windows.close($0.frame, f) }?.number ?? -1 }
        let numbers = [number(a): "A", number(n): "N", number(b): "B", number(d): "D"], ids = Set([number(a), number(n)])
        check("the group is made", groups.count == 1 && ids == Set(g.numbers.values) && numbers.count == 4, "\(numbers)")
        /// The windows from front to back, with the glass as `_`.
        func order() -> String { Windows.order().compactMap { numbers[$0] ?? ($0 == g.plate.windowNumber ? "_" : nil) }.joined() }
        /// Nothing sits between the group's windows, and the glass is right behind them.
        func together() -> Bool { let s = order(); return s.contains("AN_") || s.contains("NA_") }
        func alive() -> Bool { groups.count == 1 && groups[0] === g && g.wins.count == 2 }
        func still() -> Bool { let r = g.tiles.layout().windows; return g.wins.allSatisfy { id, w in AX.frame(w.element).map { Windows.close($0, r[id] ?? .zero) } ?? false } && Windows.close(g.tiles.frame, place) }
        func focused() -> String {
            guard let app = NSWorkspace.shared.frontmostApplication, let e = AX.value(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedWindowAttribute) else { return "?" }
            return [("A", a), ("B", b), ("N", n), ("D", d)].first { CFEqual($0.1.element, e) }?.0 ?? app.localizedName ?? "?"
        }
        /// How long until the group is together for good, in milliseconds, and every order seen on the way.
        func settle(_ s: Double = 2.2) async -> (ms: Int, seen: [String]) {
            let t = Date()
            var since: Date?, seen: [String] = []
            while Date().timeIntervalSince(t) < s {
                let now = order()
                if seen.last != now { seen.append(now) }
                if together() { since = since ?? Date() } else { since = nil }
                await wait(0.015)
            }
            return (since.map { Int($0.timeIntervalSince(t) * 1000) } ?? -1, seen)
        }
        /// What clicking an app in the Dock or ⌘Tab does: all of its windows come forward.
        func switchTo(_ p: pid_t) { NSRunningApplication(processIdentifier: p)?.activate(options: .activateAllWindows); AXUIElementSetAttributeValue(AXUIElementCreateApplication(p), kAXFrontmostAttribute as CFString, kCFBooleanTrue) }
        /// Only this window comes forward, like a click on it.
        func click(_ w: Win) { AXUIElementSetAttributeValue(w.element, kAXMainAttribute as CFString, kCFBooleanTrue); AXUIElementPerformAction(w.element, kAXRaiseAction as CFString); AXUIElementSetAttributeValue(AXUIElementCreateApplication(w.pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue) }
        func run(_ what: String) async { guard let tool else { return }; let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = [what]; try? p.run(); await wait(0.1) }
        func report(_ name: String, _ ok: Bool, _ s: (ms: Int, seen: [String])) { check("\(name) (\(s.ms) ms, \(s.seen.count) steps)", ok && s.ms >= 0 && alive() && still(), "\(s.seen) focus \(focused()), alive \(alive()), still \(still())") }

        // Switching to an app with one window in the group and one outside it
        click(b); await wait(0.5); click(d); await wait(1.2)
        switchTo(pid); var s = await settle()
        // If the group was put in order meanwhile, the app takes A for the one used last. Either is fine, as long as nothing is in between.
        report("switching to the app, B was used last: the group is whole", focused() == "B" && order().hasPrefix("B") || focused() == "A" && order().hasPrefix("A"), s)
        click(a); await wait(0.6); click(d); await wait(1.2)
        switchTo(pid); s = await settle()
        report("switching to the app, A was used last: the whole group is in front", order().hasPrefix("AN") && focused() == "A", s)
        click(b); await wait(1.2)
        report("clicking B leaves the group whole behind it", order().hasPrefix("B") && focused() == "B", await settle(1))
        click(a); s = await settle()
        report("clicking A brings the whole group", order().hasPrefix("AN") && focused() == "A", s)
        click(b); await wait(1); click(d); await wait(1); click(n); s = await settle()
        report("clicking the other app's window brings the whole group", order().hasPrefix("N") && focused() == "N", s)
        click(b); await wait(1); bring(a); s = await settle()
        report("picking A from the Dock card brings the whole group", order().hasPrefix("A"), s)
        click(d); await wait(1); bring(b); s = await settle()
        report("picking B from the Dock card brings B only", order().hasPrefix("B") && focused() == "B", s)
        for _ in 0..<5 { click(a); await wait(0.12); click(b); await wait(0.12) }
        s = await settle()
        report("switching between A and B quickly ends with B in front", order().hasPrefix("B") && focused() == "B", s)
        for _ in 0..<5 { click(b); await wait(0.12); click(a); await wait(0.12) }
        s = await settle()
        report("and with A, the whole group in front", order().hasPrefix("A") && focused() == "A", s)
        // Taking hold of the glass
        click(a); await wait(0.8); click(n); await wait(0.8); click(a); await wait(1)
        g.plate.onStart(.edges(.right)); g.plate.onDrag(.edges(.right), .zero); await wait(0.6); g.plate.onEnd()
        s = await settle(1.5)
        report("dragging the glass keeps the group in one piece", order().hasPrefix("A") || order().hasPrefix("N"), s)

        // B on its own
        AXUIElementSetAttributeValue(b.element, kAXMinimizedAttribute as CFString, kCFBooleanTrue); await wait(1.6)
        check("minimising B leaves the group alone", alive() && still() && g.plate.isVisible, order())
        AXUIElementSetAttributeValue(b.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse); await wait(1.4)
        report("and so does bringing it back", true, await settle(1))
        a.app?.hide(); await wait(1.6)
        let hid = alive() && !g.plate.isVisible
        a.app?.unhide(); switchTo(pid); s = await settle()
        report("hiding the app and showing it again", hid, s)

        // Two groups that share both apps
        AX.setFrame(b.element, there(900, 420, 400, 400)); AX.setFrame(d.element, there(1320, 420, 400, 400)); await wait(0.5)
        let u = newID(), v = newID(), room = there(700, 400, 1000, 560)
        let h = make([u: b, v: d], TileGroup(frame: room, tree: JoindowCore.Layout.all(for: [u, v], in: room.size)[0].tree)); await wait(2)
        func pairs() -> Bool { let s = order().replacingOccurrences(of: "_", with: ""); return Set(s.prefix(2)) == ["A", "N"] && Set(s.suffix(2)) == ["B", "D"] || Set(s.prefix(2)) == ["B", "D"] && Set(s.suffix(2)) == ["A", "N"] }
        for (name, w, p) in [("A", a, pid), ("B", b, pid), ("N", n, other), ("D", d, other)] {
            click(w); await wait(1.4)
            let clicked = pairs() && order().replacingOccurrences(of: "_", with: "").hasPrefix(name)
            click(name == "A" || name == "N" ? d : a); await wait(1.4)
            switchTo(p); await wait(1.8)
            check("two groups share an app: \(name) brings its own group", clicked && pairs() && groups.count == 2 && h.plate.isVisible && g.plate.isVisible, "\(clicked) \(order())")
        }
        end(h); await wait(0.3)
        AX.setFrame(b.element, spotB); AX.setFrame(d.element, spotD); await wait(0.6)

        // Show all windows, Mission Control, Show Desktop
        if tool != nil {
            for (what, name) in [("app", "Show all windows"), ("all", "Mission Control"), ("desktop", "Show Desktop")] {
                click(a); await wait(1.2)
                await run(what); await wait(1)
                let during = Windows.snapshot().windows.filter { numbers[$0.number] != nil }.map { "\(numbers[$0.number]!) \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height))" }.joined(separator: "; ")
                let glass = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).first { $0[kCGWindowNumber as String] as? Int == g.plate.windowNumber }.map { "\($0[kCGWindowBounds as String] ?? "")".replacingOccurrences(of: "\n", with: "") } ?? "hidden"
                await wait(3)
                let kept = alive()
                await run(what); await wait(1)
                s = await settle(2)
                report("\(name) for a few seconds", kept, s)
                out.append("       while it was open: \(during); glass \(glass)"); save()
                if !alive() { groups.forEach(end); await wait(0.5); let x = newID(), y = newID(); g = make([x: a, y: n], TileGroup(frame: place, tree: JoindowCore.Layout.all(for: [x, y], in: place.size)[0].tree)); await wait(2) }
            }
        }

        // The group in the Dock, while B stays open
        click(b); await wait(1); click(d); await wait(1)
        sleep(g); await wait(2.6)
        click(b); await wait(2)
        check("with the group in the Dock, B opens alone", g.asleep && alive() && focused() == "B", "asleep \(g.asleep), focus \(focused())")
        click(d); await wait(1.2); switchTo(pid); await wait(2.4)
        check("switching to the app shows B and leaves the group in the Dock", g.asleep && alive() && focused() == "B", "asleep \(g.asleep), focus \(focused())")
        g.tile?.open(); await wait(2.4)
        s = await settle(1)
        report("clicking the group in the Dock brings it back whole", !g.asleep, s)
        click(a); await wait(1); sleep(g); await wait(2.6)
        check("putting the group away while in A moves on to another window", g.asleep && !["A", "N"].contains(focused()), "asleep \(g.asleep), focus \(focused())")
        click(d); await wait(1.4); switchTo(pid); await wait(2.6)
        check("then switching to the app shows B, not a hidden window", focused() == "B" && g.asleep || !g.asleep && together(), "asleep \(g.asleep), focus \(focused())")
        if g.asleep, tool != nil {
            await run("app"); await wait(3); await run("app"); await wait(1.6)
            check("Show all windows leaves a group in the Dock alone", g.asleep && alive() && Stash.items.count == 2, "asleep \(g.asleep), written down \(Stash.items.count)")
        }
        if g.asleep { click(b); await wait(1.4); click(a); await wait(2.8) }
        s = await settle(1)
        report("choosing A itself brings the group back", !g.asleep, s)

        // B exactly where A is
        let spotA = g.tiles.layout().windows.first { g.wins[$0.key]!.same(a) }!.value
        AX.setFrame(b.element, spotA); await wait(0.4); click(b); await wait(1.4)
        check("B can lie exactly on top of A", alive() && still() && Set(g.numbers.values) == ids, "\(g.numbers) \(ids)")
        AXUIElementSetAttributeValue(a.element, kAXMinimizedAttribute as CFString, kCFBooleanTrue); await wait(2.2)
        check("then minimising A doesn't put B in its place", find(b) == nil && AX.frame(b.element).map { Windows.close($0, spotA) } == true, "in the group: \(find(b) != nil)")
        groups.forEach(end)
        AXUIElementSetAttributeValue(a.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse); await wait(1)
        AX.setFrame(b.element, spotA); AX.setFrame(a.element, spotA); await wait(0.6); click(a); await wait(0.4)
        let p = newID(), q = newID()
        g = make([p: a, q: n], TileGroup(frame: place, tree: JoindowCore.Layout.all(for: [p, q], in: place.size)[0].tree)); await wait(2)
        click(b); await wait(1); click(a); await wait(1)
        check("a group made with B right behind A holds A", g.numbers[p] == numbers.first { $0.value == "A" }?.key, "\(numbers[g.numbers[p] ?? 0] ?? "nothing")")
        if let button = AX.value(a.element, kAXCloseButtonAttribute) { AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) }
        await wait(3)
        check("closing A doesn't put B in its place", find(b) == nil && groups.isEmpty, "in the group: \(find(b) != nil), groups \(groups.count)")
        groups.forEach(end)
    }
}
