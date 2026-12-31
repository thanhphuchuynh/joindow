import AppKit
import JoindowCore
import SwiftUI

/// The bar above a group. It shows only while the pointer is at the top of the group, and floats over everything.
/// Drag its handle to move the group.
final class ControlsPanel: FloatingPanel {
    enum Action: CaseIterable { case minimise, fill, layout, save, separate }
    static let height: CGFloat = 40, gap: CGFloat = 6

    var onAction: (Action) -> Void = { _ in }
    var onStart: () -> Void = {}, onDrag: (CGSize) -> Void = { _ in }, onEnd: () -> Void = {}, onDouble: () -> Void = {}
    private var buttons: [Action: PillButton] = [:], shown = false
    private let glass = NSHostingView(rootView: AnyView(EmptyView())), row = NSStackView()

    override init() {
        super.init()
        hasShadow = true
        ignoresMouseEvents = false
        let grip = GripView()
        for a in Action.allCases {
            let b = PillButton(a) { [weak self] in self?.onAction(a) }
            buttons[a] = b
            row.addArrangedSubview(b)
            if a == .fill { row.addArrangedSubview(grip) }
        }
        row.spacing = 6
        row.edgeInsets = NSEdgeInsets(top: 0, left: 7, bottom: 0, right: 7)
        let all = NSView()
        for v in [glass, row] { v.autoresizingMask = [.width, .height]; all.addSubview(v) }
        contentView = all
        restyle()
        setFrame(CGRect(origin: .zero, size: size), display: false)
        glass.frame = all.bounds; row.frame = all.bounds
        setAccessibilityLabel("Group controls")
    }
    var size: CGSize { CGSize(width: row.fittingSize.width, height: Self.height) }

    func restyle() {
        appearance = Look.current.appearance
        glass.rootView = AnyView(Color.clear.modifier(Frosted(shape: Capsule(), shadow: false)))
    }

    /// Where the bar goes for a group's glass. Everything counts from the top left.
    static func spot(_ size: CGSize, over plate: CGRect, in area: CGRect) -> CGRect {
        CGRect(x: max(area.minX + 6, min(plate.midX - size.width / 2, area.maxX - size.width - 6)).rounded(), y: max(area.minY + 2, plate.minY - height - gap), width: size.width, height: height)
    }

    func show(over plate: CGRect, in area: CGRect, filled: Bool) {
        buttons[.fill]?.filled = filled
        setFrame(Screen.flip(Self.spot(size, over: plate, in: area)), display: true)
        guard !shown else { return }
        shown = true
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.14; animator().alphaValue = 1 }
    }

    func hide() {
        guard shown else { return }
        shown = false
        NSAnimationContext.runAnimationGroup { $0.duration = 0.14; animator().alphaValue = 0 } completionHandler: { [weak self] in
            MainActor.assumeIsolated { if let self, !self.shown { self.orderOut(nil) } }
        }
    }

    /// The part of the screen a button covers, for cards that grow out of it.
    func box(of action: Action) -> CGRect { buttons[action].map { convertToScreen($0.convert($0.bounds, to: nil)) } ?? frame }
    /// Marks the button whose card is open.
    func mark(_ action: Action?) { for (a, b) in buttons { b.on = a == action } }
}

private final class PillButton: NSButton {
    private static let font = NSFont.systemFont(ofSize: 12, weight: .medium)
    private let kind: ControlsPanel.Action, press: () -> Void
    private var over = false { didSet { needsDisplay = true } }
    var on = false { didSet { needsDisplay = true } }
    var filled = false { didSet { if filled != oldValue { name() } } }

    init(_ kind: ControlsPanel.Action, _ press: @escaping () -> Void) {
        self.kind = kind
        self.press = press
        super.init(frame: .zero)
        isBordered = false
        title = ""
        target = self
        action = #selector(pressed)
        name()
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { press() }

    private var word: String? { switch kind { case .minimise, .fill: nil; case .layout: "Layout"; case .save: "Save"; case .separate: "Separate" } }
    private var symbol: String { kind == .minimise ? "minus" : filled ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right" }
    private func name() {
        let name = switch kind {
        case .minimise: "Minimise the group"
        case .fill: filled ? "Back to its size" : "Fill the screen"
        case .layout: "Change the layout"
        case .save: "Save this group"
        case .separate: "Separate the windows"
        }
        toolTip = name
        setAccessibilityLabel(name)
        needsDisplay = true
    }

    override var intrinsicContentSize: NSSize { NSSize(width: word.map { ceil(($0 as NSString).size(withAttributes: [.font: Self.font]).width) + 24 } ?? 26, height: 26) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { over = true }
    override func mouseExited(with event: NSEvent) { over = false }

    override func draw(_ dirty: NSRect) {
        let r = CGRect(x: 0, y: (bounds.height - 26) / 2, width: bounds.width, height: 26)
        NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.34 : over || on ? 0.24 : 0.12).setFill()
        NSBezierPath(roundedRect: r, xRadius: 13, yRadius: 13).fill()
        if let word {
            let text = word as NSString, look: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: NSColor.labelColor], size = text.size(withAttributes: look)
            text.draw(at: CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2), withAttributes: look)
        } else if let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 10.5, weight: .bold).applying(.init(paletteColors: [.labelColor]))) {
            icon.draw(in: CGRect(x: r.midX - icon.size.width / 2, y: r.midY - icon.size.height / 2, width: icon.size.width, height: icon.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }
}

/// The handle in the middle of the bar.
private final class GripView: NSView {
    private var over = false { didSet { needsDisplay = true } }
    private var start = CGPoint.zero, held = false
    private var panel: ControlsPanel? { window as? ControlsPanel }
    override var intrinsicContentSize: NSSize { NSSize(width: 58, height: ControlsPanel.height) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { over = true }
    override func mouseExited(with event: NSEvent) { over = false }
    override func draw(_ dirty: NSRect) {
        let on = over || held, w: CGFloat = on ? 50 : 40
        NSColor.labelColor.withAlphaComponent(on ? 0.85 : 0.5).setFill()
        NSBezierPath(roundedRect: CGRect(x: bounds.midX - w / 2, y: bounds.midY - 2.5, width: w, height: 5), xRadius: 2.5, yRadius: 2.5).fill()
    }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { panel?.onDouble(); return }
        held = true
        start = event.place
        needsDisplay = true
        panel?.onStart()
    }
    override func mouseDragged(with event: NSEvent) {
        guard held else { return }
        let p = NSEvent.mouseLocation
        panel?.onDrag(CGSize(width: p.x - start.x, height: start.y - p.y))
    }
    override func mouseUp(with event: NSEvent) {
        guard held else { return }
        if NSEvent.mouseLocation != start { mouseDragged(with: event) }   // the last bit can come without a drag of its own
        held = false
        needsDisplay = true
        panel?.onEnd()
    }
    override func isAccessibilityElement() -> Bool { false }
}

// MARK: - Cards

/// A small drawing of a layout with the real apps in it.
struct LayoutPicture: View {
    let tree: Tile, icons: [Int: NSImage], size: CGSize
    var on = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(tree.cells(in: CGRect(origin: .zero, size: size), gap: 3), id: \.id) { cell in
                let side = min(18, cell.rect.width - 4, cell.rect.height - 2)
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous).fill(on ? AnyShapeStyle(Color.joindowBlue) : AnyShapeStyle(Color.pane))
                    if let icon = icons[cell.id], side > 6 { Image(nsImage: icon).resizable().frame(width: side, height: side) }
                }
                .frame(width: max(1, cell.rect.width), height: max(1, cell.rect.height))
                .offset(x: cell.rect.minX, y: cell.rect.minY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

@MainActor
final class LayoutModel: ObservableObject {
    let layouts: [JoindowCore.Layout], icons: [Int: NSImage]
    @Published var tree: Tile
    @Published var hover: String?
    var onPick: (Tile) -> Void = { _ in }
    init(_ layouts: [JoindowCore.Layout], now: Tile, icons: [Int: NSImage]) { self.layouts = layouts; tree = now; self.icons = icons }
}

struct LayoutCard: View {
    @ObservedObject var model: LayoutModel
    var body: some View {
        HStack(spacing: 4) {
            ForEach(model.layouts, id: \.name) { layout in
                let on = model.tree.resembles(layout.tree)
                Button { model.tree = layout.tree; model.onPick(layout.tree) } label: {
                    VStack(spacing: 7) {
                        LayoutPicture(tree: layout.tree, icons: model.icons, size: CGSize(width: 88, height: 56), on: on)
                        Text(layout.name).font(.system(size: 12, weight: .medium)).fixedSize()
                    }
                    .frame(width: 104).padding(.top, 9).padding(.bottom, 8).contentShape(Rectangle())
                    .modifier(SoftHighlight(on: model.hover == layout.name, radius: 14))
                }
                .buttonStyle(.plain)
                .onHover { if $0 { model.hover = layout.name } else if model.hover == layout.name { model.hover = nil } }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(10)
    }
}

@MainActor
final class SaveModel: ObservableObject {
    @Published var name: String
    var onSave: (String) -> Void = { _ in }
    init(_ name: String) { self.name = name }
    func save() { let n = name.trimmingCharacters(in: .whitespacesAndNewlines); onSave(n.isEmpty ? "My group" : String(n.prefix(60))) }
}

struct SaveCard: View {
    @ObservedObject var model: SaveModel
    var body: some View {
        HStack(spacing: 8) {
            TextField("Group name", text: $model.name).textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 13).frame(width: 226, height: 36)
                .well()
                .onSubmit { model.save() }
            Button { model.save() } label: {
                Text("Save").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 16).frame(height: 36)
                    .background(Color.joindowBlue, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(10)
    }
}

extension NSWindow {
    /// Puts the cursor in the card's text field and selects what's there. A new card needs a moment before it has one.
    func focusField(tries: Int = 12) {
        func find(_ v: NSView) -> NSTextField? { if let f = v as? NSTextField, f.isEditable { return f }; for s in v.subviews { if let f = find(s) { return f } }; return nil }
        if let field = contentView.flatMap(find) { makeFirstResponder(field) }
        else if tries > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in self?.focusField(tries: tries - 1) } }
    }
}
