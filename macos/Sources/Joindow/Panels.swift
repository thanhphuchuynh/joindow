import AppKit
import JoindowCore
import SwiftUI

/// A clear floating window that doesn't bring Joindow to the front.
class FloatingPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false   // each card draws its own
        level = .floating
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        animationBehavior = .none
    }
    /// Only cards take the keyboard. Anything else that could would get it when a card closes, instead of the app you're in.
    override var canBecomeKey: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

/// Content whose buttons work on the first click, without taking the keyboard.
final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A card that grows out of something and closes on an outside click or Escape.
/// Its window is larger than the card so there's room to animate. Clicks pass through the clear part.
class CardPanel: FloatingPanel {
    enum Side { case beside, dock, below }
    private enum Place { case above, right, left, under }
    override var canBecomeKey: Bool { true }
    var onDismiss: () -> Void = {}
    /// Return false to keep the card open, for example while saving.
    var mayClose: () -> Bool = { true }
    /// Return true if the key was used.
    var onKey: (NSEvent) -> Bool = { _ in false }
    private(set) var isOpen = false
    private var unfold: Unfold?, outside: Any?, showing = 0, pointing: Timer?

    /// The card itself on screen, without the clear space around it.
    var cardFrame: CGRect {
        guard let unfold else { return .zero }
        let c = unfold.card
        return CGRect(x: frame.minX + c.minX, y: frame.maxY - c.maxY, width: c.width, height: c.height)
    }

    /// `target` is what the card grows out of, in screen coordinates.
    func show(_ view: some View, near target: CGRect, side: Side, key: Bool) {
        if isOpen { finish() }
        Toast.hush()
        showing += 1
        let look = Look.current
        appearance = look.appearance
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: target.midX, y: target.midY)) } ?? NSScreen.main ?? NSScreen.screens[0]
        let size = NSHostingView(rootView: view).fittingSize, area = screen.visibleFrame, gap: CGFloat = side == .below ? 8 : 14, room: CGFloat = 40

        // The window covers the target, the card and some room for the glass to stretch.
        var box: CGRect
        var place = Place.right
        if side == .dock {
            level = .popUpMenu   // above the Dock and its labels
            let low = target.midY - screen.frame.minY, near = min(target.midX - screen.frame.minX, screen.frame.maxX - target.midX)
            place = low <= near ? .above : target.midX < screen.frame.midX ? .right : .left
        } else if side == .below {
            level = .popUpMenu
            place = .under
        } else {
            level = .floating
            place = target.maxX + gap + size.width + 8 < area.maxX ? .right : .left
        }
        switch place {
        case .above: box = CGRect(x: target.midX - size.width / 2, y: target.maxY + gap, width: size.width, height: size.height)
        case .under: box = CGRect(x: target.midX - size.width / 2, y: target.minY - gap - size.height, width: size.width, height: size.height)
        case .right: box = CGRect(x: target.maxX + gap, y: target.midY - 320, width: size.width, height: 640)
        case .left: box = CGRect(x: target.minX - gap - size.width, y: target.midY - 320, width: size.width, height: 640)
        }
        let limits = CGRect(x: area.minX + 8, y: side == .dock && place == .above ? target.maxY : area.minY + 8, width: area.width - 16, height: 0)
        let ceiling = area.maxY - 8
        // Slide sideways to stay on screen before working out the window.
        box.origin.x = max(limits.minX, min(box.minX, limits.maxX - box.width))
        if place == .under { box.origin.y = max(area.minY + 8, box.minY) }
        let window = box.union(target).insetBy(dx: -room, dy: -room).integral
        setFrame(window, display: false)

        func local(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - window.minX, y: window.maxY - p.y) }
        let source = CGRect(origin: local(CGPoint(x: target.minX, y: target.maxY)), size: target.size)
        let topLeft = local(CGPoint(x: max(limits.minX, window.minX), y: min(ceiling, window.maxY)))
        let bottomRight = local(CGPoint(x: min(limits.maxX, window.maxX), y: max(limits.minY, window.minY)))
        let bounds = CGRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
        let pin: Unfold.Pin = switch place {
        case .above: .bottom(local(CGPoint(x: target.midX, y: target.maxY + gap)))
        case .under: .hang(local(CGPoint(x: box.midX, y: box.maxY)))
        case .right: side == .dock ? .leading(local(CGPoint(x: target.maxX + gap, y: target.midY))) : .top(local(CGPoint(x: target.maxX + gap, y: target.maxY + 12)))
        case .left: side == .dock ? .trailing(local(CGPoint(x: target.minX - gap, y: target.midY))) : .top(local(CGPoint(x: target.minX - gap - size.width, y: target.maxY + 12)))
        }
        let unfold = Unfold(source: source, pin: pin, bounds: bounds)
        unfold.size = size
        self.unfold = unfold
        contentView = FirstClickView(rootView: UnfoldCard(unfold: unfold) { view })
        isOpen = true
        letClicksThrough()
        pointing = .scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.letClicksThrough() } }
        if key { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
        // Let the drop appear first, then let it grow.
        DispatchQueue.main.async { unfold.open = true }
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.mayClose() { self.dismiss() } }
        }
    }

    /// The window is larger than the card. Only the card itself takes clicks, so what's beside it still works.
    private func letClicksThrough() {
        let over = isOpen && cardFrame.contains(NSEvent.mouseLocation)
        if ignoresMouseEvents == over, NSEvent.pressedMouseButtons == 0 || !isOpen { ignoresMouseEvents = !over }
    }
    private func stop() {
        if let outside { NSEvent.removeMonitor(outside) }
        outside = nil
        pointing?.invalidate()
        pointing = nil
    }

    /// Pours the card back into where it came from.
    func dismiss() {
        guard isOpen else { return }
        isOpen = false
        stop()
        unfold?.open = false
        ignoresMouseEvents = true
        let mine = showing
        onDismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + (unfold?.calm == true ? 0.12 : 0.26)) { [weak self] in
            if let self, self.showing == mine, !self.isOpen { self.clear() }
        }
    }

    /// Closes at once, to make way for the next card or give the keyboard back.
    func finish() {
        guard isOpen else { return }
        isOpen = false
        stop()
        onDismiss()
        clear()
    }

    private func clear() { orderOut(nil); contentView = nil; unfold = nil }

    override func cancelOperation(_ sender: Any?) { if mayClose() { dismiss() } }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey(event) { return }
        super.sendEvent(event)
    }
}

final class EditPanel: CardPanel {
    private var model: EditModel?
    var working: Bool { model?.busy == true }

    @discardableResult
    func show(_ url: URL, kind: FileKind, near target: CGRect) -> EditModel? {
        if working { Toast.show("Still saving the last edit"); return nil }
        let model = EditModel(url, kind: kind)
        model.onClose = { [weak self] in self?.dismiss() }
        mayClose = { [weak model] in model?.busy != true && model?.picking != true }
        show(EditView(model: model), near: target, side: .beside, key: true)
        self.model = model
        return model
    }

    func dismissIfIdle() { if mayClose() { dismiss() } }

    override func cancelOperation(_ sender: Any?) {
        if model?.action != nil { model?.back() } else { super.cancelOperation(sender) }
    }
}

/// A short message above the Dock, with Undo when there's something to undo.
@MainActor
enum Toast {
    fileprivate final class State: ObservableObject { @Published var open = false }
    private(set) static var panel = FloatingPanel()
    private static var hide: Task<Void, Never>?
    /// Where Undo is in the panel, for tests.
    fileprivate(set) static var undoX: CGFloat?

    /// Closes the current message, so it never covers something new.
    static func hush() { hide?.cancel(); panel.orderOut(nil) }

    /// `above` is a card the message belongs to, counted from the bottom left.
    static func show(_ message: String, icon: NSImage? = nil, above card: CGRect? = nil, button: String = "Undo", undo: (() -> Void)? = nil) {
        hide?.cancel()
        let state = State(), look = Look.current
        let view = ToastView(state: state, message: message, button: button, icon: icon, look: look) { undo?(); if undo != nil { state.open = false } }
        panel.appearance = look.appearance
        panel.ignoresMouseEvents = undo == nil
        panel.contentView = FirstClickView(rootView: view.environment(\.canUndo, undo != nil))
        let screen = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        panel.level = card == nil ? .floating : .popUpMenu
        var spot = CGPoint(x: screen.midX - 300, y: screen.minY)
        if let card { spot = CGPoint(x: max(screen.minX - 140, min(card.midX - 300, screen.maxX - 460)), y: card.maxY + 52 < screen.maxY ? card.maxY - 4 : card.minY - 66) }
        panel.setFrame(CGRect(origin: spot, size: CGSize(width: 600, height: 110)), display: true)
        panel.orderFrontRegardless()
        DispatchQueue.main.async { state.open = true }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        hide = Task {
            try? await Task.sleep(for: .seconds(undo == nil ? 2.6 : 8))
            if Task.isCancelled { return }
            state.open = false
            try? await Task.sleep(for: .seconds(0.35))
            if !Task.isCancelled { panel.orderOut(nil) }
        }
    }

    fileprivate struct ToastView: View {
        @ObservedObject var state: State
        let message: String, button: String, icon: NSImage?, look: Look, action: () -> Void
        @Environment(\.canUndo) private var canUndo
        var body: some View {
            HStack(spacing: 10) {
                if let icon { Image(nsImage: icon).resizable().scaledToFit().frame(width: 26, height: 26).clipShape(RoundedRectangle(cornerRadius: 6)) }
                Text(message).fontWeight(.medium).lineLimit(1).truncationMode(.middle).frame(maxWidth: 400).fixedSize()
                if canUndo {
                    Button(action: action) { Text(button).fontWeight(.semibold).padding(.horizontal, 12).padding(.vertical, 5).background(.primary.opacity(0.12), in: Capsule()).contentShape(Capsule()) }.buttonStyle(.plain)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midX } action: { Toast.undoX = $0 }
                }
            }
            .padding(.leading, icon == nil ? 18 : 9).padding(.trailing, canUndo ? 8 : 18).frame(height: 42)
            .surface(look, Capsule())
            .rim(look, Capsule())
            .scaleEffect(state.open ? 1 : 0.7, anchor: .bottom)
            .opacity(state.open ? 1 : 0)
            .offset(y: state.open ? -14 : 30)
            .animation(.spring(duration: 0.4, bounce: 0.28), value: state.open)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}

private struct CanUndo: EnvironmentKey { static let defaultValue = false }
private extension EnvironmentValues { var canUndo: Bool { get { self[CanUndo.self] } set { self[CanUndo.self] = newValue } } }
