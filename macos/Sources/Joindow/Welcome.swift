import AppKit
import JoindowCore
import ServiceManagement
import SwiftUI

/// Return does what the blue button does, whatever has the focus.
private final class WelcomeWindow: NSWindow {
    var onReturn: () -> Void = {}
    override func keyDown(with event: NSEvent) { if [36, 76].contains(event.keyCode), !event.isARepeat { onReturn() } else { super.keyDown(with: event) } }
}

/// The first few minutes: what Joindow does, the permission it needs, and a first join with two windows made for practising.
@MainActor
final class Welcome: NSObject, NSWindowDelegate {
    private static let key = "welcome"
    /// Nothing yet, `open` while it isn't finished, and `done`.
    static var state: String? { get { UserDefaults.standard.string(forKey: key) } set { UserDefaults.standard.set(newValue, forKey: key) } }

    private var window: NSWindow?, timer: Timer?, monitors: [Any] = []
    let model = WelcomeModel(), practice = Practice()
    /// Whether two windows of this app are joined, and how to take them apart again.
    var joined: (pid_t) -> Bool = { _ in false }, part: (pid_t) -> Void = { _ in }
    var onAllow: () -> Void = {}
    var isOpen: Bool { window?.isVisible == true }

    func show(_ step: WelcomeModel.Step, again: Bool = false) {
        if window == nil {
            let w = WelcomeWindow(contentRect: CGRect(x: 0, y: 0, width: WelcomeView.width, height: 400), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
            let host = NSHostingView(rootView: WelcomeView(model: model))
            // Otherwise it adds the height of a title bar that isn't there.
            host.safeAreaRegions = []
            w.contentView = host
            w.onReturn = { [weak self] in self?.pressed() }
            w.title = "Welcome to Joindow"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.standardWindowButton(.miniaturizeButton)?.isHidden = true
            w.standardWindowButton(.zoomButton)?.isHidden = true
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.delegate = self
            window = w
            model.onNext = { [weak self] in self?.next() }
            model.onAllow = { [weak self] in self?.onAllow() }
            model.onAgain = { [weak self] in self?.practise(); self?.fit(true) }
        }
        window?.appearance = Look.current.appearance
        model.again = again
        go(step, animated: false)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(nil)
    }

    /// The permission came through.
    func allowed() {
        guard isOpen, model.step == .allow else { return }
        model.allowed = true
        // Long enough to see the tick.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
            guard let self, self.isOpen, self.model.step == .allow else { return }
            if self.model.again { self.window?.close() } else { self.show(.practice) }
        }
    }

    private func pressed() {
        switch model.step {
        case .allow: if !model.allowed { model.asked = true; onAllow() }
        case .practice: if model.joined { next() } else if model.gone { practise(); fit(true) }
        case .hello, .more: next()
        }
    }

    private func next() {
        switch model.step {
        case .hello: go(Pointer.allowed ? .practice : .allow)
        case .allow: break
        case .practice: go(.more)
        case .more: window?.close()
        }
    }

    private func go(_ step: WelcomeModel.Step, animated: Bool = true) {
        model.allowed = Pointer.allowed
        model.step = step
        model.login = SMAppService.mainApp.status == .enabled
        if step != .practice { stop() }
        fit(animated)
        if step == .practice { practise() }
    }

    /// The window is as tall as what it says. While practising it's at the top, with the two windows under it.
    private func fit(_ animated: Bool) {
        guard let window, let view = window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        let size = CGSize(width: WelcomeView.width, height: view.fittingSize.height), area = (window.isVisible ? window.screen : nil)?.visibleFrame ?? (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let y = model.step == .practice ? area.maxY - 24 - size.height : area.midY - size.height / 2 + min(60, (area.height - size.height) / 4)
        window.setFrame(CGRect(x: area.midX - size.width / 2, y: y, width: size.width, height: size.height).integral, display: true, animate: animated && window.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    // MARK: Practising

    private func practise() {
        guard let window, let area = window.screen?.visibleFrame else { return }
        stop()
        model.joined = false
        model.gone = false
        // Further apart than the glass can reach, so nothing happens until you do it.
        let size = CGSize(width: 340, height: 270), gap: CGFloat = 70, y = max(area.minY + 12, window.frame.minY - 28 - size.height)
        practice.start([CGRect(x: area.midX - gap - size.width, y: y, width: size.width, height: size.height), CGRect(x: area.midX + gap, y: y - 14, width: size.width - 30, height: size.height - 20)])
        let keys: (NSEvent) -> Void = { [weak self] e in MainActor.assumeIsolated { self?.model.pressed = e.modifierFlags.contains(HoldKey.join.flag) } }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: keys) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { keys($0); return $0 }) { monitors.append(m) }
        timer = .scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard let pid = self.practice.pid else { if !self.model.joined, !self.model.gone { self.model.gone = true; self.fit(true) }; return }
                if !self.model.joined, self.joined(pid) { self.model.joined = true; self.fit(true) }
            }
        }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        model.pressed = false
        if let pid = practice.pid {
            part(pid)
            // "Joined", with an Undo for windows that are gone.
            Toast.hush()
        }
        practice.stop()
    }

    /// Joindow is about to quit. The practice windows mustn't outlive it.
    func quit() { practice.stop() }

    func windowWillClose(_ notification: Notification) {
        stop()
        // Closed before it was allowed, it starts again next time.
        if Pointer.allowed { Self.state = "done" }
    }
}

@MainActor
final class WelcomeModel: ObservableObject {
    enum Step: Int, CaseIterable { case hello, allow, practice, more }
    @Published var step = Step.hello
    @Published var allowed = false
    /// Asked at least once already, so there's more to say.
    @Published var asked = false
    /// Only the permission went missing. The rest has been seen before.
    @Published var again = false
    @Published var joined = false
    @Published var gone = false
    @Published var pressed = false
    @Published var login = false
    var onNext: () -> Void = {}, onAllow: () -> Void = {}, onAgain: () -> Void = {}

    func openAtLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { Toast.show("macOS didn’t allow it: \(error.localizedDescription)") }
        login = SMAppService.mainApp.status == .enabled
    }
}

struct WelcomeView: View {
    static let width: CGFloat = 600
    @ObservedObject var model: WelcomeModel

    var body: some View {
        VStack(spacing: 0) {
            if model.step == .hello || model.step == .allow { JoinScene().frame(height: 300) }
            VStack(spacing: 0) {
                switch model.step {
                case .hello: hello
                case .allow: allow
                case .practice: practice
                case .more: more
                }
                if !model.again { dots.padding(.top, 20) }
            }
            .padding(.horizontal, 48).padding(.top, model.step == .hello || model.step == .allow ? 26 : 40).padding(.bottom, 20)
            .frame(maxWidth: .infinity)
        }
        .font(.system(size: 14))
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .ignoresSafeArea()
    }

    @ViewBuilder private var hello: some View {
        title("Make two windows one")
        words("Hold \(HoldKey.join.symbol) and drag a window beside another. They join, and from then on they move, resize and minimise together.")
        button("Continue", model.onNext)
    }

    @ViewBuilder private var allow: some View {
        title(model.again ? "Joindow needs your OK again" : "Let Joindow move your windows")
        words("macOS calls this “\(Pointer.permissionName)”. Joindow uses it to move windows and to notice when you hold \(HoldKey.join.symbol). What’s in them stays on your Mac.")
        if model.allowed {
            Label("Allowed", systemImage: "checkmark.circle.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(.green).frame(height: 40).padding(.top, 20).transition(.scale(scale: 0.6).combined(with: .opacity))
        } else {
            button("Open System Settings") { model.asked = true; model.onAllow() }
            Text(model.asked ? "Is it on, but nothing happens? Click again for a new switch." : "Turn on Joindow in the list. This window notices by itself.").font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 10)
        }
    }

    @ViewBuilder private var practice: some View {
        if model.joined {
            title("That’s it. They’re one window now.")
            words("Drag a title bar and both move. Pull the gap to resize them.")
            button("Continue", model.onNext)
        } else if model.gone {
            title("The practice windows are closed")
            HStack(spacing: 10) { button("Show Them Again", model.onAgain); plain("Skip", model.onNext).padding(.top, 20) }
        } else {
            title("Now you try")
            HStack(alignment: .center, spacing: 16) {
                KeyCap(symbol: HoldKey.join.symbol, pressed: model.pressed)
                Text("Hold \(Text(HoldKey.join.name).fontWeight(.semibold)) and drag \(Text("Photo").fontWeight(.semibold)) towards \(Text("Notes").fontWeight(.semibold)). When the glass connects, let go.").font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 14)
            plain("Skip", model.onNext).padding(.top, 8)
        }
    }

    @ViewBuilder private var more: some View {
        let clips = Shortcuts.Command.clipboard.trigger, edit = Shortcuts.Command.edit.trigger, both = clips == edit && clips != .none
        title("There’s a little more")
        VStack(spacing: 0) {
            row("dock.rectangle", "See all windows of an app", "\(HoldKey.dock.symbol) and point at it in the Dock")
            Divider().padding(.leading, 42)
            row("doc.on.clipboard", "Find something you copied", clips.short)
            Divider().padding(.leading, 42)
            row("photo.on.rectangle", "Edit a photo, video or PDF", edit.short + (edit == .none ? "" : both ? " on it in Finder" : " on it"))
        }
        .padding(.horizontal, 14).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).padding(.top, 20)
        Toggle(isOn: Binding(get: { model.login }, set: { model.openAtLogin($0) })) { Text("Open Joindow when I log in") }.toggleStyle(.checkbox).padding(.top, 18)
        button("Done", model.onNext)
        Text("Joindow lives in the menu bar. Click its icon for all of this.").font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 10)
    }

    private func title(_ s: String) -> some View { Text(s).font(.system(size: 26, weight: .bold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
    private func words(_ s: String) -> some View { Text(s).font(.system(size: 15)).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 8) }
    private func button(_ s: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(s).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 26).frame(height: 40).background(Color.joindowBlue, in: Capsule()).contentShape(Capsule()) }
            .buttonStyle(.plain).keyboardShortcut(.defaultAction).padding(.top, 20)
    }
    private func plain(_ s: String, _ action: @escaping () -> Void) -> some View { Button(s, action: action).buttonStyle(.plain).foregroundStyle(.secondary).frame(height: 28).contentShape(Rectangle()) }
    private func row(_ symbol: String, _ what: String, _ how: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(Color.joindowBlue).frame(width: 30)
            Text(what)
            Spacer()
            Text(how).fontWeight(.semibold)
        }
        .frame(height: 44).accessibilityElement(children: .combine)
    }
    private var dots: some View {
        HStack(spacing: 7) { ForEach(WelcomeModel.Step.allCases, id: \.self) { s in Circle().fill(.primary.opacity(s == model.step ? 0.6 : 0.16)).frame(width: 6, height: 6) } }
            .accessibilityElement().accessibilityLabel("Step \(model.step.rawValue + 1) of \(WelcomeModel.Step.allCases.count)")
    }
}

/// A key that goes down when the real one does.
private struct KeyCap: View {
    let symbol: String, pressed: Bool
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        Text(symbol).font(.system(size: 24, weight: .medium)).foregroundStyle(pressed ? .white : .black)
            .frame(width: 52, height: 48)
            .background(pressed ? Color.joindowBlue : .white, in: shape)
            .overlay { shape.strokeBorder(.black.opacity(0.14), lineWidth: 1) }
            .background(shape.fill(Color(white: 0.62)).offset(y: pressed ? 0 : 4))
            .offset(y: pressed ? 4 : 0)
            .animation(.easeOut(duration: 0.08), value: pressed)
            .accessibilityHidden(true)
    }
}

/// Two windows joining over and over, with the same glass as the real ones.
private struct JoinScene: View {
    /// Shared, so the animation carries on when the words under it change.
    private static let began = Date()
    @Environment(\.accessibilityReduceMotion) private var calm

    /// What everything looks like at one moment, in seconds from the start of a round.
    private struct Moment {
        var still = CGRect(x: 72, y: 46, width: 206, height: 160), moving = CGRect(x: 388, y: 64, width: 170, height: 140)
        var hand = CGPoint.zero, key = false, joined = false, show = 1.0

        static let length = 7.0
        init(_ t: Double) {
            func part(_ a: Double, _ b: Double) -> CGFloat { let k = min(1, max(0, (t - a) / (b - a))); return k * k * (3 - 2 * k) }
            key = t > 0.9 && t < 3.0
            moving.origin.x -= 86 * part(1.3, 2.7)
            moving.origin.y -= 6 * part(1.3, 2.7)
            // Let go: it slides in place and takes the other one's height.
            let snap = part(3.0, 3.3)
            let end = CGRect(x: still.maxX + 8, y: still.minY, width: 180, height: still.height)
            moving = CGRect(x: moving.minX + (end.minX - moving.minX) * snap, y: moving.minY + (end.minY - moving.minY) * snap, width: moving.width + (end.width - moving.width) * snap, height: moving.height + (end.height - moving.height) * snap)
            joined = t >= 3.0
            let both = 58 * part(3.9, 4.7) - 34 * part(4.9, 5.6), up = 12 * part(3.9, 4.7)
            still = still.offsetBy(dx: both - 0, dy: -up); moving = moving.offsetBy(dx: both, dy: -up)
            hand = CGPoint(x: moving.midX + 16, y: moving.minY + 15)
            show = min(Double(part(0, 0.35)), 1 - Double(part(6.6, 7)))
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: calm)) { line in
            let m = Moment(calm ? 5.8 : line.date.timeIntervalSince(Self.began).truncatingRemainder(dividingBy: Moment.length))
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [Color(red: 0.24, green: 0.5, blue: 1), Color(red: 0.5, green: 0.38, blue: 0.95), Color(red: 1, green: 0.5, blue: 0.52)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { c, _ in Self.draw(m, &c) }.opacity(m.show)
                KeyCap(symbol: HoldKey.join.symbol, pressed: m.key).padding(.bottom, 20).opacity(calm ? 0 : m.show)
            }
        }
        .accessibilityElement().accessibilityLabel("Two windows joining into one")
    }

    private static func draw(_ m: Moment, _ c: inout GraphicsContext) {
        // Glass only shows while the key is held, or once they're joined.
        if let meeting = m.joined ? Liquid.Meeting(edge: .right, closeness: 1) : m.key ? Liquid.meeting(m.moving, m.still) : nil {
            let glass = Path(Liquid.path(still: m.still, moving: m.moving, meeting, rim: 8, radius: 22))
            c.drawLayer { $0.addFilter(.shadow(color: .black.opacity(0.28), radius: 14, y: 7)); $0.fill(glass, with: .color(.white.opacity(0.42))) }
            c.stroke(glass, with: .color(.white.opacity(0.85)), lineWidth: 1.5)
        }
        window(m.still, m.joined, &c) { c, r in
            for (i, w) in [0.5, 0.82, 0.7, 0.76, 0.42].enumerated() {
                let y = r.minY + 16 + CGFloat(i) * 20
                c.fill(Path(roundedRect: CGRect(x: r.minX + 16, y: y, width: (r.width - 32) * w, height: i == 0 ? 10 : 7), cornerRadius: 4), with: .color(.black.opacity(i == 0 ? 0.6 : 0.2)))
            }
        }
        window(m.moving, m.joined, &c) { c, r in picture(r, &c) }
        // The pointer
        if !m.joined || m.hand != .zero {
            var p = Path(); let h = m.hand
            p.addLines([CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 17), CGPoint(x: 4, y: 13.2), CGPoint(x: 7, y: 20), CGPoint(x: 9.8, y: 18.8), CGPoint(x: 6.8, y: 12.2), CGPoint(x: 12, y: 12)]); p.closeSubpath()
            p = p.offsetBy(dx: h.x, dy: h.y)
            c.fill(p, with: .color(.black)); c.stroke(p, with: .color(.white), lineWidth: 1.4)
        }
    }

    private static func window(_ r: CGRect, _ joined: Bool, _ c: inout GraphicsContext, _ inside: (inout GraphicsContext, CGRect) -> Void) {
        let shape = Path(roundedRect: r, cornerRadius: 14, style: .continuous)
        c.drawLayer { l in
            if !joined { l.addFilter(.shadow(color: .black.opacity(0.3), radius: 12, y: 6)) }
            l.fill(shape, with: .color(.white))
        }
        c.drawLayer { l in
            l.clip(to: shape)
            l.fill(Path(CGRect(x: r.minX, y: r.minY, width: r.width, height: 30)), with: .color(Color(white: 0.95)))
            for (i, color) in [Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.79, blue: 0.25)].enumerated() {
                l.fill(Path(ellipseIn: CGRect(x: r.minX + 13 + CGFloat(i) * 15, y: r.minY + 10.5, width: 9, height: 9)), with: .color(color))
            }
            inside(&l, CGRect(x: r.minX, y: r.minY + 30, width: r.width, height: r.height - 30))
        }
    }

    /// An evening over two hills.
    static func picture(_ r: CGRect, _ c: inout GraphicsContext) {
        c.fill(Path(r), with: .linearGradient(Gradient(colors: [Color(red: 0.36, green: 0.3, blue: 0.62), Color(red: 1, green: 0.6, blue: 0.45)]), startPoint: CGPoint(x: r.midX, y: r.minY), endPoint: CGPoint(x: r.midX, y: r.maxY)))
        let s = min(r.width, r.height) * 0.3
        c.fill(Path(ellipseIn: CGRect(x: r.minX + r.width * 0.58, y: r.minY + r.height * 0.24, width: s, height: s)), with: .color(Color(red: 1, green: 0.9, blue: 0.68)))
        for (from, to, high, color) in [(-0.2, 0.9, 0.42, Color(red: 0.3, green: 0.24, blue: 0.5)), (0.25, 1.3, 0.55, Color(red: 0.16, green: 0.13, blue: 0.32))] {
            var hill = Path()
            hill.move(to: CGPoint(x: r.minX + r.width * from, y: r.maxY))
            hill.addQuadCurve(to: CGPoint(x: r.minX + r.width * to, y: r.maxY), control: CGPoint(x: r.minX + r.width * (from + to) / 2, y: r.minY + r.height * high - r.height * 0.3))
            c.fill(hill, with: .color(color))
        }
    }
    struct Photo: View { var body: some View { Canvas { c, size in JoinScene.picture(CGRect(origin: .zero, size: size), &c) } } }

    // For the practice window.
    static var photo: some View { Photo() }
}

/// Two small windows to practise with. They belong to a second Joindow, because Joindow never joins windows of its own.
@MainActor
final class Practice {
    private var process: Process?
    var pid: pid_t? { process?.isRunning == true ? process?.processIdentifier : nil }

    func start(_ frames: [CGRect]) {
        let p = Process()
        p.executableURL = Bundle.main.executableURL
        p.arguments = ["--practice"] + frames.flatMap { [$0.minX, $0.minY, $0.width, $0.height] }.map { String(Int($0)) }
        if (try? p.run()) != nil { process = p }
    }
    func stop() { if process?.isRunning == true { process?.terminate() }; process = nil }

    /// The second Joindow: only these windows, and gone with them or with the first one.
    static func run(_ numbers: [Int]) -> Never {
        let app = NSApplication.shared, parent = getppid()
        app.setActivationPolicy(.accessory)
        let notes = VStack(alignment: .leading, spacing: 10) {
            Text("Weekend").font(.system(size: 22, weight: .bold))
            ForEach(["Pick a place for dinner", "Call Anna", "Print the tickets", "Charge the camera"], id: \.self) { Label($0, systemImage: "circle").font(.system(size: 14)) }
        }
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Color(nsColor: .textBackgroundColor))
        var windows: [NSWindow] = []
        for (i, (title, view)) in [("Notes", AnyView(notes)), ("Photo", AnyView(JoinScene.photo))].enumerated() {
            let n = numbers[(i * 4)..<(i * 4 + 4)].map { CGFloat($0) }
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            let host = NSHostingView(rootView: view)
            host.sizingOptions = []
            w.contentView = host
            w.title = title
            w.isReleasedWhenClosed = false
            w.contentMinSize = CGSize(width: 180, height: 140)
            w.appearance = Look.current.appearance
            w.setFrame(CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), display: true)
            w.orderFrontRegardless()
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in exit(0) }
            windows.append(w)
        }
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in if getppid() != parent { exit(0) } }
        withExtendedLifetime(windows) { app.run() }
        exit(0)
    }
}
