import AppKit
import JoindowCore

/// For development: `open -n Joindow.app --args --real-test <pid>` moves the real mouse and presses real keys over a test
/// app's three windows. It waits until nobody has used the Mac for a while, and writes Joindow-real-test.txt.
@MainActor
func realTest(_ pid: pid_t) async {
    var out: [String] = []
    func check(_ name: String, _ ok: Bool, _ note: String = "") { out.append("\(ok ? "ok  " : "FAIL") \(name) \(ok ? "" : note)") }
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func finish() { try? out.joined(separator: "\n").write(to: FileManager.default.temporaryDirectory.appendingPathComponent("Joindow-real-test.txt"), atomically: true, encoding: .utf8) }
    let any = CGEventType(rawValue: ~0)!
    var tries = 0
    while CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: any) < 12 {
        tries += 1
        if tries > 150 { out.append("SKIPPED: the Mac was in use"); return finish() }
        await wait(1)
    }

    let wins = Windows.all(of: pid).sorted { $0.title < $1.title }, folder = FileManager.default.temporaryDirectory, home = Screen.pointer
    guard wins.count == 3 else { out.append("FAIL finds the windows"); return finish() }
    let backdrop = TestBackdrop(), fit = FitWindows(), dock = DockWindows()
    let board = NSPasteboard(name: .init("joindow-test-\(getpid())")), pasted = folder.appendingPathComponent("Joindow-pasted.txt")
    try? FileManager.default.removeItem(at: pasted)
    try? FileManager.default.removeItem(at: Store.folder.appendingPathComponent("clipboard.json"))
    let clips = Clipboard(board), shortcut = Shortcuts { if $0.contains(.clipboard) { clips.toggle() } else { $0.forEach(fit.run) } }
    // Your own windows are covered, can't be clicked and don't count.
    fit.only = [pid]
    backdrop.level = .normal
    backdrop.ignoresMouseEvents = false
    backdrop.orderFrontRegardless()
    for (w, r) in zip(wins, [there(120, 160, 700, 600), there(1250, 260, 460, 380), there(1300, 720, 320, 200)]) { AX.setFrame(w.element, r); w.bringForward() }
    await wait(0.8)
    // The picture has to be behind the test windows, and nothing else in front of them.
    let front = Windows.visible().prefix(3)
    guard front.count == 3, front.allSatisfy({ $0.pid == pid }) else { out.append("SKIPPED: another window is in front"); return finish() }
    backdrop.order(.below, relativeTo: front.last!.number)
    await wait(0.3)

    let source = CGEventSource(stateID: .hidSystemState)
    var at = home, shift = false, off = 0, held: (code: CGKeyCode, flag: CGEventFlags) = (56, .maskShift)
    func mouse(_ type: CGEventType, _ p: CGPoint) {
        at = p
        let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
        e?.flags = shift ? held.flag : []
        e?.post(tap: .cghidEventTap)
    }
    func key(_ code: CGKeyCode, _ down: Bool, _ flags: CGEventFlags = []) {
        let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
        e?.flags = flags
        e?.post(tap: .cghidEventTap)
    }
    func hold(_ on: Bool) { shift = on; key(held.code, on, on ? held.flag : []) }
    func move(_ p: CGPoint, _ type: CGEventType = .mouseMoved, steps: Int = 30) async {
        let from = at
        for i in 1...steps {
            let k = CGFloat(i) / CGFloat(steps)
            mouse(type, CGPoint(x: from.x + (p.x - from.x) * k, y: from.y + (p.y - from.y) * k)); await wait(0.011)
            let now = Screen.pointer
            off = hypot(now.x - at.x, now.y - at.y) > 25 ? off + 1 : 0   // once can just be a late event
            guard off > 2 else { continue }
            // Someone took the mouse, so let go of everything and leave.
            let mine = at
            mouse(.leftMouseUp, now); key(held.code, false)
            out.append("STOPPED: the mouse was at \(now), not \(mine)"); finish(); exit(0)
        }
    }
    func press(_ p: CGPoint) async { await move(p, steps: 8); await wait(0.06); mouse(.leftMouseDown, p); await wait(0.06); mouse(.leftMouseUp, p) }
    /// Which window a click here would reach.
    func under(_ p: CGPoint) -> String {
        let n = NSWindow.windowNumber(at: Screen.flip(CGRect(origin: p, size: .zero)).origin, belowWindowWithWindowNumber: 0)
        if let w = NSApp.window(withWindowNumber: n) { return "\(type(of: w))" }
        return (CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(n)) as? [[String: Any]])?.first.map { "\($0[kCGWindowOwnerName as String] ?? "?") \($0[kCGWindowBounds as String] ?? "")".replacingOccurrences(of: "\n", with: "") } ?? "nothing"
    }
    func frame(_ i: Int) -> CGRect { AX.frame(wins[i].element) ?? .zero }
    func matches() -> Bool { fit.groups.first.map { g in g.tiles.layout().windows.allSatisfy { id, r in g.wins[id].flatMap { AX.frame($0.element) }.map { Windows.close($0, r) } ?? false } } ?? false }
    /// Clicks Undo in the message at the bottom.
    func undoClick() async {
        let m = Screen.flip(Toast.panel.frame)
        // It's the right end of a message in the middle, so ask what's there instead of guessing its width.
        guard let x = Toast.undoX else { return }
        await press(CGPoint(x: m.minX + x, y: m.maxY - 35)); await wait(1.2)
    }
    /// Drags a window by its title bar so that it moves this far.
    func drag(_ i: Int, _ dx: CGFloat, _ dy: CGFloat, shift on: Bool, then: () async -> Void = {}) async {
        let f = frame(i), p = CGPoint(x: f.midX + 40, y: f.minY + 14)
        await move(p, steps: 10)
        if on { hold(true); await wait(0.05) }
        mouse(.leftMouseDown, p); await wait(0.08)
        await move(CGPoint(x: p.x + dx, y: p.y + dy), .leftMouseDragged, steps: 45)
        await wait(0.2)
        await then()
        mouse(.leftMouseUp, at); await wait(0.03)
        if on { hold(false) }
        await wait(1.5)
    }

    await drag(1, -405, 0, shift: false)
    check("a normal drag beside a window doesn't join", fit.groups.isEmpty && abs(frame(1).minX - there(845, 0).minX) < 14, "\(fit.groups.count) \(frame(1))")
    await drag(1, 300, 0, shift: false)
    var hint: String?, connected = false
    await drag(1, -300, 0, shift: true) { hint = Tip.text; connected = fit.meeting?.how.connected == true; await testPicture("Joindow-real-join", pid, folder) }
    check("Shift and drag joins", fit.groups.count == 1 && matches() && hint == "Let go to join" && connected, "\(fit.groups.count) \(hint ?? "no hint") \(connected) \(frame(0)) \(frame(1))")
    if let g = fit.groups.first {
        let was = g.tiles.frame
        await drag(0, 60, 40, shift: false)
        check("a title bar moves both", matches() && abs(g.tiles.frame.minX - was.minX - 60) < 11 && abs(g.tiles.frame.minY - was.minY - 40) < 11 && g.wins.count == 2, "\(g.tiles.frame) \(was)")
        for (name, dx, dy) in [("right", 90.0, 0.0), ("left", -90.0, 0.0), ("down", 0.0, 60.0), ("up", 0.0, -60.0)] {
            let was = g.tiles.frame, one = name == "left" || name == "up" ? 1 : 0
            var apart: CGFloat = 0
            await drag(one, dx, dy, shift: false) { apart = abs(frame(1).minX - frame(0).maxX - 8) }
            check("slowly to the \(name), nothing sticks", matches() && abs(g.tiles.frame.minX - was.minX - dx) < 9 && abs(g.tiles.frame.minY - was.minY - dy) < 9 && apart < 3, "\(g.tiles.frame) from \(was), apart \(apart)")
        }
        let f = g.tiles.frame, gap = CGPoint(x: frame(0).maxX + 4, y: f.midY)
        await move(gap); let hit = under(gap)
        mouse(.leftMouseDown, gap); await wait(0.1)
        let held = g.held
        await move(CGPoint(x: gap.x - 100, y: gap.y), .leftMouseDragged); let during = frame(0).width
        mouse(.leftMouseUp, at); await wait(1)
        check("the gap resizes both", matches() && abs(frame(0).maxX + 4 - gap.x + 100) < 5, "\(frame(0)) \(gap), on \(hit), held \(held), width while dragging \(during)")
        var misses: [CGFloat] = []
        for dx in [60, -60, 60, -60] as [CGFloat] {
            let b = CGPoint(x: frame(0).maxX + 4, y: g.tiles.frame.midY), w = frame(0).width
            await move(CGPoint(x: b.x - 180, y: b.y + 90), steps: 8); await move(b, steps: 10)
            mouse(.leftMouseDown, b); await move(CGPoint(x: b.x + dx, y: b.y), .leftMouseDragged, steps: 12); mouse(.leftMouseUp, at); await wait(0.9)
            misses.append(frame(0).width - w - dx)
        }
        check("the gap follows a fast drag to the end", misses.allSatisfy { abs($0) < 2 }, "\(misses)")
        await move(CGPoint(x: f.midX, y: f.midY)); await wait(0.3)
        let hidden = !fit.controls.isVisible
        await move(CGPoint(x: f.midX, y: f.minY + 16)); await wait(0.5)
        check("pointing at the top shows the controls", hidden && fit.controls.isVisible, "\(hidden) \(fit.controls.isVisible)")
        let button = Screen.flip(fit.controls.box(of: .layout))
        await press(CGPoint(x: button.midX, y: button.midY)); await wait(0.6)
        let open = fit.card.isOpen
        await press(CGPoint(x: button.midX, y: button.midY)); await wait(0.5)
        check("Layout opens and closes", open && !fit.card.isOpen, "\(open) \(fit.card.isOpen)")
        await press(CGPoint(x: button.midX, y: button.midY)); await wait(0.7)
        let layouts = Screen.flip(fit.card.cardFrame), side = g.tiles.tree
        await testPicture("Joindow-real-layout", pid, folder)
        let last = CGPoint(x: layouts.minX + 10 + 108 * 3 + 52, y: layouts.midY)   // top and bottom
        await move(last, steps: 8); await wait(0.06); let on = "\(under(last)), through \(fit.card.ignoresMouseEvents)"
        await press(last); await wait(1)
        let stacked = matches() && frame(0).maxY < frame(1).minY && fit.card.isOpen, then = "\(frame(0)) \(frame(1)) open \(fit.card.isOpen), pointer \(Screen.pointer), message \(Toast.panel.isVisible), on \(on)"
        await testPicture("Joindow-real-layout2", pid, folder)
        await move(CGPoint(x: g.tiles.frame.midX, y: g.tiles.frame.maxY - 60)); await wait(0.5)
        fit.card.dismiss(); fit.arrange(g, side); await wait(1)
        check("clicking a layout uses it", stacked && matches(), "\(layouts) \(then)")
        let grip = Screen.flip(fit.controls.frame), before = g.tiles.frame, hand = CGPoint(x: grip.minX + 97, y: grip.midY)
        await move(hand); await wait(0.15)   // nobody clicks it before seeing it
        mouse(.leftMouseDown, hand); await move(CGPoint(x: hand.x + 50, y: hand.y + 30), .leftMouseDragged); mouse(.leftMouseUp, at); await wait(1)
        check("the handle moves the group", matches() && abs(g.tiles.frame.minX - before.minX - 50) < 4 && abs(g.tiles.frame.minY - before.minY - 30) < 4, "\(g.tiles.frame) \(before)")
        await drag(1, -350, 40, shift: true) { hint = Tip.text; await testPicture("Joindow-real-swap", pid, folder) }
        let swapped = frame(1).minX < frame(0).minX
        await undoClick()
        check("Undo in the message works", swapped && frame(1).minX > frame(0).minX && matches(), "\(swapped) \(frame(0)) \(frame(1))")
        await drag(1, -350, 40, shift: true) { hint = Tip.text }
        check("Shift and drag swaps", matches() && hint == "Let go to swap" && frame(1).minX < frame(0).minX && g.wins.count == 2, "\(hint ?? "no hint") \(frame(0)) \(frame(1))")
        let min = g.tiles.frame
        await move(CGPoint(x: min.midX, y: min.midY), steps: 10); await move(CGPoint(x: min.midX, y: min.minY + 16)); await wait(0.4)
        let small = Screen.flip(fit.controls.box(of: .minimise))
        await press(CGPoint(x: small.midX, y: small.midY)); await wait(2.4)
        let asleep = g.asleep && g.tile?.isMinimised == true
        g.tile?.open(); await wait(2)
        check("the minimise button works, and the group comes back", asleep && !g.asleep && matches(), "\(asleep) \(g.asleep) \(matches())")
        let mine = NSApp.windows.filter { $0.isVisible }.map { "\(type(of: $0)) \($0.level.rawValue) \(Screen.flip($0.frame))" }
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).prefix(12).map { "\($0["kCGWindowOwnerName"] ?? "") \($0["kCGWindowLayer"] ?? 0) \(($0["kCGWindowBounds"] as? [String: Any])?["X"] ?? 0) \(($0["kCGWindowBounds"] as? [String: Any])?["Width"] ?? 0)" }
        await drag(1, 200, 640, shift: true) { hint = Tip.text; await testPicture("Joindow-real-out", pid, folder) }
        check("Shift and drag outside takes it out", fit.find(wins[1]) == nil && fit.groups.isEmpty, "\(fit.groups.count) \(hint ?? "no hint") \(frame(1))\n\(mine.joined(separator: "\n"))\n--\n\(list.joined(separator: "\n"))")
    }

    // The Dock
    if let item = dock.testItem(pid) {
        await move(CGPoint(x: item.frame.midX, y: item.frame.midY)); await wait(0.6)
        let quiet = !dock.panel.isOpen
        hold(true); await wait(0.7)
        let open = dock.panel.isOpen
        hold(false); await wait(0.4)
        let stays = dock.panel.isOpen
        let card = Screen.flip(dock.panel.cardFrame)
        await testPicture("Joindow-real-dock", pid, folder)
        await move(CGPoint(x: item.frame.midX, y: 300)); await wait(0.9)
        check("the Dock card opens only with Shift, stays, and closes when you leave", quiet && open && stays && !dock.panel.isOpen, "\(quiet) \(open) \(stays) \(!dock.panel.isOpen)")
        // Open it again and click the last window in it.
        await move(CGPoint(x: item.frame.midX, y: item.frame.midY)); hold(true); await wait(0.6); hold(false); await wait(0.4)
        let last = Windows.all(of: pid).last
        await press(CGPoint(x: card.maxX - 100, y: card.midY - 20)); await wait(0.8)
        let front = Windows.visible().first { $0.pid == pid }
        check("clicking a window in the Dock card brings it forward", !dock.panel.isOpen && last.flatMap { AX.frame($0.element) }.map { Windows.close($0, front?.frame ?? .zero) } == true, "\(dock.panel.isOpen) \(String(describing: front))")
    } else { check("finds the test app in the Dock", false) }
    wins[0].bringForward()

    // Shift twice
    for text in ["Pink", "Blue"] { board.clearContents(); board.setString(text, forType: .string); clips.look() }
    let calm = frame(0)
    await press(CGPoint(x: calm.midX, y: calm.midY)); await wait(0.5)
    func twice() async { for _ in 0..<2 { key(56, true, .maskShift); await wait(0.05); key(56, false); await wait(0.08) } }
    for code in [0, 11] as [CGKeyCode] { hold(true); await wait(0.04); key(code, true, .maskShift); await wait(0.03); key(code, false, .maskShift); await wait(0.03); hold(false); await wait(0.06) }
    await wait(0.4)
    check("typing capitals doesn't open it", !clips.panel.isOpen)
    await twice(); await wait(0.6)
    let open = clips.panel.isOpen && clips.panel.isKeyWindow
    await twice(); await wait(0.5)
    check("Shift twice opens the clipboard, and closes it", open && !clips.panel.isOpen, "\(open) \(clips.panel.isOpen)")
    await twice(); await wait(0.6)
    if clips.panel.isKeyWindow {
        for code in [35, 34, 45] as [CGKeyCode] { key(code, true); key(code, false); await wait(0.05) }   // pin
        await wait(0.3)
        let found = clips.model.shown.map(\.text)
        await testPicture("Joindow-real-clipboard", pid, folder)
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { key(36, true); key(36, false) }
        await wait(0.8)
        check("typing searches", found == ["Pink"], "\(found) \(clips.model.query)")
        check("Return pastes into the app you were in", !clips.panel.isOpen && board.string(forType: .string) == "Pink" && FileManager.default.fileExists(atPath: pasted.path), "\(clips.panel.isOpen) \(FileManager.default.fileExists(atPath: pasted.path)) \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "")")
    } else { check("the clipboard takes the keyboard", false) }
    // Other keys than the usual ones, only for this run
    func set(_ key: String, _ value: String?) {
        var all = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        all[key] = value
        UserDefaults.standard.setVolatileDomain(all, forName: UserDefaults.argumentDomain)
        NotificationCenter.default.post(name: Shortcuts.changed, object: nil)
    }
    func combo(_ code: CGKeyCode) async { for on in [true, false] { key(59, on, on ? [.maskControl] : []); key(58, on, on ? [.maskControl, .maskAlternate] : []); if on { key(code, true, [.maskControl, .maskAlternate]); await wait(0.05); key(code, false, [.maskControl, .maskAlternate]) } } }
    set("shortcut-clipboard", "keys 38 control,option J"); set("shortcut-fill", "keys 3 control,option F"); set("shortcut-layout", "keys 37 control,option L"); set("shortcut-separate", "keys 1 control,option S")
    await twice(); await wait(0.5)
    let old = clips.panel.isOpen
    await combo(38); await wait(0.6)
    let new = clips.panel.isOpen
    await combo(38); await wait(0.5)
    check("a shortcut of your own replaces the old one", !old && new && !clips.panel.isOpen, "\(old) \(new) \(clips.panel.isOpen) \(Shortcuts.refused)")
    set("shortcut-clipboard", "twice option")
    for _ in 0..<2 { key(58, true, .maskAlternate); await wait(0.05); key(58, false); await wait(0.08) }
    await wait(0.6)
    check("another key tapped twice works", clips.panel.isOpen)
    clips.panel.dismiss(); await wait(0.4)

    // Joining with ⌘ held instead of Shift
    set(HoldKey.joinKey, "command")
    for (w, r) in zip(wins.prefix(2), [there(120, 160, 700, 600), there(1145, 260, 460, 380)]) { AX.setFrame(w.element, r); w.bringForward() }
    await wait(0.8)
    await drag(1, -300, 0, shift: true)
    let shifted = fit.groups.count
    AX.setFrame(wins[1].element, there(1145, 260, 460, 380)); await wait(0.6)
    held = (55, .maskCommand)
    await drag(1, -300, 0, shift: true)
    held = (56, .maskShift)
    check("joining works with another key held", shifted == 0 && fit.groups.count == 1 && matches(), "\(shifted) \(fit.groups.count) \(frame(1))")
    if let g = fit.groups.first {
        await wait(0.5)
        let size = g.tiles.frame.size, tree = g.tiles.tree
        await combo(37); await wait(1.2)
        let next = !g.tiles.tree.resembles(tree) && matches()
        await combo(3); await wait(1.2)
        let filled = g.tiles.frame.width > size.width + 100 && matches()
        await combo(3); await wait(1.2)
        check("shortcuts change the layout and fill the screen", next && filled && abs(g.tiles.frame.width - size.width) < 4, "\(next) \(filled) \(g.tiles.frame)")
        await combo(1); await wait(1)
        check("a shortcut separates the group", fit.groups.isEmpty)
    }
    withExtendedLifetime(shortcut) {}
    board.releaseGlobally()
    mouse(.mouseMoved, home)
    fit.groups.forEach(fit.end)
    finish()
}
