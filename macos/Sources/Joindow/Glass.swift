import AppKit
import JoindowCore
import SwiftUI

/// One sheet of glass behind a group of windows. It shows as a thin rim and in the gaps between them.
/// Drag a gap to resize the windows beside it, or the rim to resize the whole group.
///
/// Every window has an invisible edge for resizing just outside its frame, and two of those cover a whole gap. So a second,
/// clear sheet lies over the windows. Only its rim and gaps take clicks.
final class PlatePanel: FloatingPanel {
    struct Edges: OptionSet { let rawValue: Int; static let left = Edges(rawValue: 1), right = Edges(rawValue: 2), top = Edges(rawValue: 4), bottom = Edges(rawValue: 8) }
    enum Part: Equatable { case bar(Int), edges(Edges), move }
    static let rim: CGFloat = 8   // the same as the gaps

    var onStart: (Part) -> Void = { _ in }, onDrag: (Part, CGSize) -> Void = { _, _ in }, onEnd: () -> Void = {}, onDouble: (Part) -> Void = { _ in }
    private let glass = NSHostingView(rootView: AnyView(EmptyView())), top = GripPanel()

    override init() {
        super.init()
        level = .normal
        collectionBehavior = [.transient, .ignoresCycle]   // Mission Control shows only real windows
        // The system's shadow, because one drawn inside the window would catch clicks meant for whatever is under it.
        hasShadow = true
        ignoresMouseEvents = true
        restyle()
        contentView = glass
        top.plate = self
    }

    func restyle() {
        appearance = Look.current.appearance
        glass.rootView = AnyView(Color.clear.modifier(Frosted(shape: RoundedRectangle(cornerRadius: 24, style: .continuous), shadow: false)))
    }

    /// The glass around these windows, counted from the top left of the screen.
    static func around(_ frame: CGRect) -> CGRect { frame.insetBy(dx: -rim, dy: -rim) }

    /// `frame` and the bars count from the top left of the screen.
    func place(_ frame: CGRect, _ bars: [Bar]) {
        let whole = Self.around(frame), resized = whole.size != self.frame.size
        top.view.bars = bars.map { ($0.id, $0.axis, $0.rect.offsetBy(dx: -whole.minX, dy: -whole.minY)) }
        setFrame(Screen.flip(whole), display: true)
        top.setFrame(Screen.flip(whole), display: true)
        if resized { invalidateShadow() }
    }

    /// Puts the glass just behind the backmost window and the clear sheet just over the frontmost one.
    func wrap(back: Int, front: Int) {
        order(.below, relativeTo: back)
        top.order(.above, relativeTo: front)
    }
    var topNumber: Int { top.windowNumber }

    /// Out of sight for a moment, while the liquid glass draws it instead.
    var dimmed = false { didSet { alphaValue = dimmed ? 0 : 1; top.alphaValue = alphaValue } }

    override func orderOut(_ sender: Any?) { super.orderOut(sender); top.orderOut(sender) }
}

private final class GripPanel: FloatingPanel {
    weak var plate: PlatePanel?
    let view = PlateView()
    override init() {
        super.init()
        level = .normal
        collectionBehavior = [.transient, .ignoresCycle]
        contentView = view
    }
}

private final class PlateView: NSView {
    var bars: [(id: Int, axis: JoindowCore.Axis, rect: CGRect)] = [] { didSet { needsDisplay = true } }
    private var over: PlatePanel.Part? { didSet { if over != oldValue { needsDisplay = true } } }
    private var held: PlatePanel.Part?, start = CGPoint.zero
    private var panel: PlatePanel? { (window as? GripPanel)?.plate }
    override var isFlipped: Bool { true }

    private func part(at p: CGPoint) -> PlatePanel.Part? {
        if let bar = bars.first(where: { $0.rect.insetBy(dx: -1, dy: -1).contains(p) }) { return .bar(bar.id) }
        guard bounds.contains(p) else { return nil }
        let c: CGFloat = 28
        var e: PlatePanel.Edges = []
        if p.x < PlatePanel.rim { e.insert(.left) } else if p.x > bounds.maxX - PlatePanel.rim { e.insert(.right) }
        if p.y < PlatePanel.rim { e.insert(.top) } else if p.y > bounds.maxY - PlatePanel.rim { e.insert(.bottom) }
        guard !e.isEmpty else { return nil }
        // Near a corner, take both of its edges.
        if p.x < c { e.insert(.left) } else if p.x > bounds.maxX - c { e.insert(.right) }
        if p.y < c { e.insert(.top) } else if p.y > bounds.maxY - c { e.insert(.bottom) }
        return .edges(e)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { part(at: convert(point, from: superview)) == nil ? nil : self }

    override func draw(_ dirty: NSRect) {
        // Clicks go to whatever is drawn, however faint, and pass through where nothing is.
        NSColor(white: 1, alpha: 0.02).setFill()
        let edge = NSBezierPath(roundedRect: bounds, xRadius: 24, yRadius: 24)
        edge.append(NSBezierPath(roundedRect: bounds.insetBy(dx: PlatePanel.rim, dy: PlatePanel.rim), xRadius: 14, yRadius: 14))
        edge.windingRule = .evenOdd
        edge.fill()
        for bar in bars { bar.rect.fill() }
        for bar in bars {
            let on = (held ?? over) == .bar(bar.id), long: CGFloat = on ? 44 : 30, thick: CGFloat = 4
            let size = bar.axis == .row ? CGSize(width: thick, height: long) : CGSize(width: long, height: thick)
            let pill = CGRect(x: bar.rect.midX - size.width / 2, y: bar.rect.midY - size.height / 2, width: size.width, height: size.height)
            NSColor(white: 1, alpha: on ? 1 : 0.7).setFill()
            NSBezierPath(roundedRect: pill, xRadius: thick / 2, yRadius: thick / 2).fill()
        }
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }
    override func mouseMoved(with event: NSEvent) { over = part(at: convert(event.locationInWindow, from: nil)); point(over) }
    override func mouseExited(with event: NSEvent) { over = nil; if held == nil { NSCursor.arrow.set() } }
    override func cursorUpdate(with event: NSEvent) { point(over) }
    private func point(_ part: PlatePanel.Part?) {
        switch part {
        case .bar(let id): (bars.first { $0.id == id }?.axis == .column ? NSCursor.resizeUpDown : .resizeLeftRight).set()
        case .edges(let e): Self.cursor(e).set()
        case .move: NSCursor.arrow.set()
        case nil: break
        }
    }

    private static func cursor(_ e: PlatePanel.Edges) -> NSCursor {
        let sideways = e.contains(.left) || e.contains(.right), upright = e.contains(.top) || e.contains(.bottom)
        if #available(macOS 15, *) {
            let at: NSCursor.FrameResizePosition = switch (e.contains(.left), e.contains(.right), e.contains(.top), e.contains(.bottom)) {
            case (true, _, true, _): .topLeft
            case (true, _, _, true): .bottomLeft
            case (_, true, true, _): .topRight
            case (_, true, _, true): .bottomRight
            case (true, _, _, _): .left
            case (_, true, _, _): .right
            case (_, _, true, _): .top
            default: .bottom
            }
            return .frameResize(position: at, directions: .all)
        }
        return sideways && !upright ? .resizeLeftRight : upright && !sideways ? .resizeUpDown : .crosshair
    }

    // A click would normally bring the glass in front of the windows it belongs behind.
    override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        NSApp.preventWindowOrdering()
        guard let part = part(at: convert(event.locationInWindow, from: nil)) else { return }
        if event.clickCount == 2 { panel?.onDouble(part); return }
        held = part
        needsDisplay = true
        start = event.place
        panel?.onStart(part)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let held else { return }
        let p = NSEvent.mouseLocation
        panel?.onDrag(held, CGSize(width: p.x - start.x, height: start.y - p.y))
    }
    override func mouseUp(with event: NSEvent) {
        guard held != nil else { return }
        if NSEvent.mouseLocation != start { mouseDragged(with: event) }   // the last bit can come without a drag of its own
        held = nil
        needsDisplay = true
        panel?.onEnd()
    }
}

/// The glass between a dragged window and the one it's near. It sits behind both.
final class LiquidPanel: FloatingPanel {
    private final class State: ObservableObject { @Published var path = CGMutablePath() as CGPath; @Published var shown = false }
    private let state = State()
    private static let margin: CGFloat = 44

    override init() {
        super.init()
        level = .normal
        ignoresMouseEvents = true
        collectionBehavior = [.ignoresCycle]
        contentView = NSHostingView(rootView: LiquidView(state: state))
    }

    func show(still: CGRect, moving: CGRect, _ meeting: Liquid.Meeting, behind number: Int) {
        let whole = still.union(moving).insetBy(dx: -Self.margin, dy: -Self.margin)
        appearance = Look.current.appearance
        setFrame(Screen.flip(whole), display: false)
        state.path = Liquid.path(still: still.offsetBy(dx: -whole.minX, dy: -whole.minY), moving: moving.offsetBy(dx: -whole.minX, dy: -whole.minY), meeting, rim: PlatePanel.rim, radius: 24)
        if !isVisible { state.shown = false }
        order(.below, relativeTo: number)
        if !state.shown { state.shown = true }
    }

    func clear() { state.shown = false; orderOut(nil) }

    func fade() {
        guard isVisible, state.shown else { return }
        state.shown = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in if let self, !self.state.shown { self.orderOut(nil) } }
    }

    private struct Outline: Shape {
        let outline: Path
        init(path: CGPath) { outline = Path(path) }
        func path(in rect: CGRect) -> Path { outline }
    }

    private struct LiquidView: View {
        @ObservedObject var state: State
        var body: some View {
            Color.clear.modifier(Frosted(shape: Outline(path: state.path)))
                .opacity(state.shown ? 1 : 0)
                .animation(.easeOut(duration: 0.16), value: state.shown)
        }
    }
}

/// Blurred glass with a bright edge and a soft shadow, for the sheets behind windows.
struct Frosted<S: Shape>: ViewModifier {
    let shape: S
    var shadow = true
    func body(content: Content) -> some View {
        let look = Look.current
        Group {
            if look != .glass { content.surface(look, shape) }
            else if #available(macOS 26, *) { content.background(.ultraThinMaterial, in: shape).glassEffect(.regular, in: shape).overlay { shape.fill(.white.opacity(0.2)) } }
            else { content.background(.ultraThinMaterial, in: shape) }
        }
        .background { shape.fill(.white.opacity(0.10)).shadow(color: .black.opacity(shadow ? 0.32 : 0), radius: 16, y: 7) }
        .overlay { shape.stroke(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.4)], startPoint: .top, endPoint: .bottom), lineWidth: 2) }
    }
}

/// Shows the place a lifted window came from, or the window it will swap with.
final class SlotPanel: FloatingPanel {
    private final class State: ObservableObject { @Published var swap = false; @Published var shown = false }
    private let state = State()

    override init() {
        super.init()
        level = .normal
        ignoresMouseEvents = true
        collectionBehavior = [.ignoresCycle]
        contentView = NSHostingView(rootView: SlotView(state: state))
    }

    /// `frame` counts from the top left. It goes just behind the window being dragged.
    func show(_ frame: CGRect, swap: Bool, behind number: Int) {
        if state.swap != swap { state.swap = swap }
        setFrame(Screen.flip(frame), display: true)
        if !isVisible { state.shown = false; DispatchQueue.main.async { self.state.shown = true } }
        order(.below, relativeTo: number)
    }

    private struct SlotView: View {
        @ObservedObject var state: State
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            shape.fill(state.swap ? AnyShapeStyle(Color.joindowBlue.opacity(0.42)) : AnyShapeStyle(.white.opacity(0.12)))
                .overlay { shape.strokeBorder(state.swap ? AnyShapeStyle(Color(red: 0.31, green: 0.64, blue: 1)) : AnyShapeStyle(.white.opacity(0.6)), lineWidth: state.swap ? 3 : 2) }
                .opacity(state.shown ? 1 : 0)
                .animation(.easeOut(duration: 0.14), value: state.shown)
        }
    }
}

/// A few words beside the pointer while Shift is held during a drag.
@MainActor
enum Tip {
    private final class State: ObservableObject { @Published var text = ""; @Published var go = false; @Published var shown = false }
    private static let state = State()
    private static let panel: FloatingPanel = {
        let p = FloatingPanel()
        p.level = .popUpMenu
        p.ignoresMouseEvents = true
        p.contentView = NSHostingView(rootView: TipView(state: state))
        return p
    }()
    static var text: String? { state.shown ? state.text : nil }
    /// Room for the shadow, or the window cuts it off in a square.
    private static let shade: CGFloat = 36

    /// `go` means letting go now does something.
    static func show(_ text: String?, go: Bool = false) {
        guard let text else {
            guard state.shown else { return }
            state.shown = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if !state.shown { panel.orderOut(nil) } }
            return
        }
        if state.text != text { state.text = text }
        if state.go != go { state.go = go }
        panel.appearance = Look.current.appearance
        let p = NSEvent.mouseLocation, size = CGSize(width: 340, height: 60)
        let screen = NSScreen.screens.first { $0.frame.contains(p) }?.frame ?? .infinite
        let words = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]).width + 50
        panel.setFrame(CGRect(x: min(p.x + 8, screen.maxX - words), y: max(p.y - 70, screen.minY), width: size.width, height: size.height).insetBy(dx: -shade, dy: -shade), display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
        if !state.shown { state.shown = true }
    }

    private struct TipView: View {
        @ObservedObject var state: State
        var body: some View {
            Text(state.text).font(.system(size: 13, weight: .semibold)).fixedSize()
                .foregroundStyle(state.go ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, 13).frame(height: 32)
                .background { if state.go { Capsule().fill(Color.joindowBlue) } }
                .surface(Look.current, Capsule())
                .rim(Look.current, Capsule())
                .scaleEffect(state.shown ? 1 : 0.7, anchor: .topLeading).opacity(state.shown ? 1 : 0)
                .animation(.spring(duration: 0.25, bounce: 0.25), value: state.shown)
                .padding(10 + Tip.shade).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
