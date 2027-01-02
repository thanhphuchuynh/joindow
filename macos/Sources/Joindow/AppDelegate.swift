import AppKit
import JoindowCore
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var status: NSStatusItem!
    private let panel = EditPanel(), card = CardPanel(), window = Settings(), welcome = Welcome()
    private var shortcut: Shortcuts?
    private var dock: DockWindows?, fit: FitWindows?, clipboard: Clipboard?
    private var permissionTimer: Timer?, closed = Date.distantPast, asked = false

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.mainMenu = keys()
        addIcon()
        lookForIcon(in: 3)
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.fit?.freeze(); self?.fit?.putBack() } }
        center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { note in
            guard let bundle = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier, Stash.items.contains(where: { $0.bundle == bundle }) else { return }
            // Its windows take a moment to open.
            for wait in [1.5, 5.0] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { Stash.rescue(bundle) } }
        }
        Updates.shared.busy = { [weak self] in self?.panel.working == true ? "Still saving the last edit" : nil }
        Updates.shared.unused = { [weak self] in
            guard let self else { return false }
            return self.fit?.groups.isEmpty != false && !self.card.isOpen && !self.panel.isOpen && self.clipboard?.panel.isOpen != true && self.dock?.panel.isOpen != true && !NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
        }
        Updates.shared.start()
        welcome.joined = { [weak self] pid in self?.fit?.groups.contains { $0.wins.values.filter { $0.pid == pid }.count > 1 } == true }
        welcome.part = { [weak self] pid in self?.fit?.groups.filter { $0.wins.values.contains { $0.pid == pid } }.forEach { self?.fit?.end($0) } }
        welcome.onAllow = { [weak self] in self?.openPermission() }
        let before = Welcome.state
        if Pointer.allowed {
            start()
            // It may have been opened again halfway through, for the permission to count.
            if before == "open" { welcome.show(.practice) } else { Welcome.state = "done" }
        } else {
            Pointer.forgetOldPermission()
            waitForPermission()
            if before == "done" { welcome.show(.allow, again: true) } else { Welcome.state = "open"; welcome.show(.hello) }
        }
    }

    /// Files opened with Joindow, from Finder's Open With or `open -a Joindow file`.
    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first { edit(url, near: CGRect(origin: NSEvent.mouseLocation, size: .zero)) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        welcome.quit()
        fit?.writeNow()
        fit?.putBack()
        clipboard?.saveNow()
    }

    private func start() {
        Stash.rescue()   // windows left at the edge if the last run ended badly
        let fit = FitWindows(), dock = DockWindows()
        dock.place = { [weak fit] in fit?.place(of: $0) }
        dock.bring = { [weak fit] win in fit?.bring(win) }
        self.fit = fit
        self.dock = dock
        clipboard = Clipboard()
        clipboard?.model.onSettings = { [weak self] in self?.settings(.clipboard) }
        shortcut = Shortcuts { [weak self] in self?.run($0) }
        fit.bringBack()
        let updated = Updates.shared.justUpdated()
        // The welcome window says enough.
        if welcome.isOpen || Welcome.state == "open" { return }
        Toast.show(updated ? "Joindow is updated to \(Updates.shared.mine?.description ?? "the newest version")" : "Joindow is ready. Click its icon in the menu bar to see how it works")
    }

    private func run(_ commands: Set<Shortcuts.Command>) {
        for c in commands where c != .clipboard && c != .edit { fit?.run(c) }
        if commands.contains(.clipboard) || commands.contains(.edit) { open(clipboard: commands.contains(.clipboard), edit: commands.contains(.edit)) }
    }

    /// With the same shortcut for both, it edits when it's on a file, and anywhere else it's the clipboard. The same press closes either one.
    private func open(clipboard clips: Bool, edit edits: Bool) {
        if clips, clipboard?.panel.isOpen == true { return clipboard!.toggle() }
        if edits, panel.isOpen { return panel.dismissIfIdle() }
        if case .twice = Shortcuts.Command.clipboard.trigger, dock?.item(at: Screen.pointer) != nil { return }
        if edits, case .success(let hit) = Pointer.file(), FileKind(hit.url) != nil { return edit(hit.url, near: hit.frame) }
        if clips { if Clipboard.enabled { clipboard?.toggle() } } else { Toast.show("Point at a photo, video or PDF in Finder first") }
    }

    private func waitForPermission() {
        var turns = 0, asking = false
        permissionTimer = .scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if Pointer.allowed {
                    self.permissionTimer?.invalidate()
                    self.card.dismiss()
                    self.start()
                    self.showIcon()
                    self.welcome.allowed()
                    return
                }
                // You may just have allowed it without macOS telling us. Only worth asking while System Settings is open.
                turns += 1
                guard turns % 2 == 0, !asking, !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").isEmpty else { return }
                asking = true
                Task {
                    let yes = await Pointer.allowedForNew()
                    asking = false
                    // Once is enough, so it can never go round in circles.
                    guard yes, !Pointer.allowed, Date().timeIntervalSince(UserDefaults.standard.object(forKey: "reopenedForPermission") as? Date ?? .distantPast) > 60 else { return }
                    UserDefaults.standard.set(Date(), forKey: "reopenedForPermission")
                    Relaunch.now()
                }
            }
        }
    }

    private func edit(_ url: URL, near frame: CGRect) {
        guard let kind = FileKind(url) else { return Toast.show("Joindow edits photos, videos and PDFs") }
        panel.show(url, kind: kind, near: frame)
    }

    // MARK: Menu bar

    private func addIcon() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if UserDefaults.standard.bool(forKey: Self.moved) { status.autosaveName = "Joindow" }
        status.button?.target = self
        status.button?.action = #selector(clicked)
        status.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        status.button?.toolTip = "Joindow"
        showIcon()
    }

    private static let moved = "iconMoved"
    /// macOS hides the icons that don't fit, without a word: behind the notch, or under the menus of the app in front.
    private var iconHidden: Bool {
        guard let window = status.button?.window, let screen = window.screen else { return true }
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, window.frame.maxX > left.maxX, window.frame.minX < right.minX { return true }
        return !window.occlusionState.contains(.visible)
    }
    /// With an app filling the screen there's no menu bar, and then a hidden icon means nothing.
    private var menuBarShows: Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { $0[kCGWindowLayer as String] as? Int == 24 && $0[kCGWindowOwnerName as String] as? String == "Window Server" }
    }

    /// New icons start on the left, where they're the first to be hidden. If ours is, move it beside the clock, and if even
    /// that doesn't help, say how to get to Joindow without it.
    private func lookForIcon(in seconds: Double, again: Bool = false) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self else { return }
            guard self.menuBarShows else { return self.lookForIcon(in: 60) }
            guard self.iconHidden else { return }
            // It may only have been on its way.
            guard again else { return self.lookForIcon(in: 1.5, again: true) }
            if !UserDefaults.standard.bool(forKey: Self.moved) {
                UserDefaults.standard.set(true, forKey: Self.moved)
                // Counted from the right.
                UserDefaults.standard.set(1, forKey: "NSStatusItem Preferred Position Joindow")
                NSStatusBar.system.removeStatusItem(self.status)
                self.addIcon()
                return self.lookForIcon(in: 2)
            }
            Toast.show("No room for the menu bar icon. Open Joindow again to find it", button: "Show") { self.openCard() }
        }
    }

    /// Opening Joindow while it's already running shows its card, also when the icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !card.isOpen { openCard() }
        return false
    }

    private func showIcon() {
        status.button?.image = menuBarIcon(waiting: !Pointer.allowed)
    }

    /// For development: `--menu-test` starts Joindow as usual, opens this card, and saves a picture of it.
    func menuTest() async {
        try? await Task.sleep(for: .seconds(2.5))
        Updates.shared.state = .found(Version("9.9.9")!)   // to see how it looks
        let folder = FileManager.default.temporaryDirectory, before = CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown)
        clicked()
        try? await Task.sleep(for: .seconds(0.9))
        let button = status.button?.window?.frame ?? .zero
        await testPicture("Joindow-real-menu", getpid(), folder, around: card.cardFrame.insetBy(dx: -40, dy: -40), on: status.button?.window?.screen)
        let open = card.isOpen, frame = card.cardFrame, clicks = CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown) - before
        clicked()
        let backdrop = TestBackdrop()
        backdrop.orderFrontRegardless()
        for (tab, page) in SettingsModel.Page.allCases.enumerated() {
            settings(page)
            try? await Task.sleep(for: .seconds(0.8))
            if let w = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }) {
                w.setFrameOrigin(CGPoint(x: testScreen.frame.midX - 350, y: testScreen.frame.midY - 340))
                try? await Task.sleep(for: .seconds(0.3))
                await testPicture("Joindow-real-settings\(tab)", getpid(), folder, around: w.frame.insetBy(dx: -20, dy: -20), on: w.screen)
            }
        }
        // Choosing keys, with made-up key presses that only this page hears.
        var picked: [String] = []
        if let page = window.shortcuts {
            let mine = Shortcuts.Command.allCases.map { UserDefaults.standard.string(forKey: $0.key) }
            func press(_ code: UInt16, _ c: String, _ flags: NSEvent.ModifierFlags) { _ = page.take(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code)!) }
            func tap(_ code: UInt16, _ flag: NSEvent.ModifierFlags) { for (i, f) in [flag, [], flag, []].enumerated() { _ = page.take(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime + Double(i) * 0.08, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!) } }
            page.toggle(.fill); press(3, "f", []); picked.append("plain key: \(page.note), still recording \(page.recording == .fill), others wait \(Shortcuts.paused)")
            press(8, "c", .command); picked.append("⌘C: \(page.note)")
            press(3, "f", [.control, .option]); picked.append("⌃⌥F: \(Shortcuts.Command.fill.trigger.short), stopped \(page.recording == nil && !Shortcuts.paused)")
            page.toggle(.layout); press(3, "f", [.control, .option]); picked.append("again: \(page.note)"); page.stop()
            page.toggle(.clipboard); tap(58, .option); picked.append("twice: \(Shortcuts.Command.clipboard.trigger.short)")
            page.toggle(.separate); press(53, "", []); picked.append("Esc: \(Shortcuts.Command.separate.trigger.short)")
            settings(.shortcuts); page.toggle(.separate)
            try? await Task.sleep(for: .seconds(0.6))
            if let w = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }) { await testPicture("Joindow-real-settings-recording", getpid(), folder, around: w.frame.insetBy(dx: -20, dy: -20), on: w.screen) }
            press(51, "", []); page.toggle(.fill); press(51, "", []); picked.append("Delete: \(Shortcuts.Command.fill.trigger.short)")
            page.reset(); picked.append("original: \(Shortcuts.Command.clipboard.trigger.short), changed \(page.changed)")
            for (c, old) in zip(Shortcuts.Command.allCases, mine) { UserDefaults.standard.set(old, forKey: c.key) }
        }
        try? picked.joined(separator: "\n").write(to: folder.appendingPathComponent("Joindow-real-keys.txt"), atomically: true, encoding: .utf8)
        try? "icon \(button) \(String(describing: status.button?.image?.size)), card \(frame), open \(open), clicks meanwhile \(clicks), closes \(!card.isOpen), started \(fit != nil && dock != nil && clipboard != nil && shortcut != nil)".write(to: folder.appendingPathComponent("Joindow-real-menu.txt"), atomically: true, encoding: .utf8)
        exit(0)
    }

    @objc private func clicked() {
        if NSApp.currentEvent?.type == .rightMouseDown || NSApp.currentEvent?.modifierFlags.contains(.control) == true { card.dismiss(); return showMenu() }
        // The same click can already have closed it, as a click outside the card.
        if card.isOpen || Date().timeIntervalSince(closed) < 0.2 { return card.dismiss() }
        openCard()
    }

    private func openCard() {
        guard let button = status.button else { return }
        // Under the icon, or in the corner where it should have been.
        let corner = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        var spot = CGRect(x: corner.maxX - 60, y: corner.maxY, width: 30, height: 24)
        if !iconHidden, let window = button.window { spot = window.convertToScreen(button.convert(button.bounds, to: nil)) }
        let model = MenuModel(inDock: fit?.inDock ?? [])
        model.onOpen = { [weak self] g in self?.card.dismiss(); self?.fit?.open(g) }
        model.onDelete = { [weak self, weak model] g in
            let old = SavedGroups.all
            SavedGroups.all.removeAll { $0.name == g.name }
            Toast.show("Deleted “\(g.name)”") { SavedGroups.all = old; if self?.card.isOpen == true { model?.groups = old } }
        }
        model.onDock = { [weak self, weak model] i in self?.card.dismiss(); model?.inDock[i].open() }
        model.onAllow = { [weak self] in self?.card.dismiss(); self?.openPermission() }
        model.onUpdate = { [weak self] in self?.card.dismiss(); Updates.shared.install() }
        model.onQuit = { NSApp.terminate(nil) }
        model.onMore = { [weak self] in self?.settings(.general) }
        card.show(MenuCard(model: model), near: spot, side: .below, key: true)
        card.makeFirstResponder(nil)   // no ring around a button until Tab is pressed
        button.highlight(true)
        card.onDismiss = { [weak self, weak button] in button?.highlight(false); self?.closed = Date() }
    }

    /// A right click on the icon.
    private func showMenu() {
        let menu = NSMenu()
        if !Pointer.allowed { add("Allow Joindow in System Settings…", #selector(openPermission), to: menu); menu.addItem(.separator()) }
        add("Edit a File…", #selector(chooseFile), to: menu)
        add("Settings…", #selector(openSettings), to: menu)
        add(Updates.shared.found.map { "Update to Joindow \($0)" } ?? "Check for Updates…", #selector(update), to: menu)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Joindow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openPermission() {
        // Asking a second time means the switch didn't do it, so start over with a new one.
        if asked { Pointer.forgetOldPermission(always: true) }
        asked = true
        // Joindow is in the list already, and macOS's own message can end up behind other windows. Not checked before macOS 15.
        if #available(macOS 15, *) {} else { Pointer.askForPermission() }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func chooseFile() {
        card.dismiss()
        let open = NSOpenPanel()
        open.allowedContentTypes = [.image, .movie, .pdf]
        NSApp.activate(ignoringOtherApps: true)
        if open.runModal() == .OK, let url = open.url { edit(url, near: CGRect(origin: NSEvent.mouseLocation, size: .zero)) }
    }

    @objc private func openSettings() { settings(.general) }
    @objc private func update() {
        if Updates.shared.found != nil { return Updates.shared.install() }
        settings(.general)
        Updates.shared.check()
    }
    private func settings(_ page: SettingsModel.Page) {
        card.dismiss()
        clipboard?.panel.dismiss()
        window.onAllow = { [weak self] in self?.openPermission() }
        window.onFile = { [weak self] in self?.chooseFile() }
        window.onWelcome = { [weak self] in if Pointer.allowed { self?.welcome.show(.hello) } else { self?.welcome.show(.allow) } }
        window.show(clipboard: clipboard, page: page)
    }

    /// Never seen, but without it ⌘C, ⌘V, ⌘A and ⌘W do nothing in Joindow's own cards and windows.
    private func keys() -> NSMenu {
        let all = NSMenu(), edit = NSMenu(title: "Edit"), file = NSMenu(title: "File")
        for (title, action, key) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] { edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key) }
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let main = NSMenu(title: "Joindow")
        add("Settings…", #selector(openSettings), to: main).keyEquivalent = ","
        add("Check for Updates…", #selector(update), to: main)
        main.addItem(withTitle: "Quit Joindow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for m in [main, file, edit] { all.addItem(withTitle: m.title, action: nil, keyEquivalent: "").submenu = m }
        return all
    }
}
