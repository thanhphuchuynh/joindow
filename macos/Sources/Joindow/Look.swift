import AppKit
import SwiftUI

enum Look: String, CaseIterable {
    case glass = "Glass", graphite = "Graphite", light = "Light"

    static let changed = Notification.Name("JoindowLookChanged")
    static var current: Look { Look(rawValue: UserDefaults.standard.string(forKey: "look") ?? "") ?? .glass }

    /// Glass follows the system's light or dark appearance.
    var appearance: NSAppearance? {
        switch self {
        case .glass: nil
        case .graphite: NSAppearance(named: .darkAqua)
        case .light: NSAppearance(named: .aqua)
        }
    }
}

extension Color {
    /// Fixed, because the system accent turns grey in windows that aren't active, and Joindow's never are.
    static let joindowBlue = Color(red: 0.0, green: 0.44, blue: 0.95)
}

extension Color {
    /// Parts drawn on glass. Not `.primary`, because glass fades that until it's hard to see.
    static func onGlass(_ dark: Double, _ light: Double) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 1, alpha: dark) : NSColor(white: 0, alpha: light) })
    }
    static let pane = onGlass(0.26, 0.13), well = onGlass(0.13, 0.07)
}

extension View {
    /// The bright edge light makes along glass.
    @ViewBuilder func rim(_ look: Look, _ shape: some InsettableShape, on: Bool = true) -> some View {
        if look == .glass {
            overlay { shape.inset(by: 0.5).strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.8), location: 0), .init(color: .white.opacity(0.3), location: 0.38), .init(color: .white.opacity(0.3), location: 0.62), .init(color: .white.opacity(0.65), location: 1)], startPoint: UnitPoint(x: 0.36, y: 0), endPoint: UnitPoint(x: 0.64, y: 1)), lineWidth: 1.25).opacity(on ? 1 : 0).allowsHitTesting(false) }
        } else { self }
    }

    /// A text field that's ready for typing.
    func well() -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return background(Color.well, in: shape).overlay { shape.strokeBorder(Color(red: 0.31, green: 0.64, blue: 1), lineWidth: 2) }
    }

    /// The surface behind every Joindow card.
    @ViewBuilder func surface(_ look: Look, _ shape: some Shape) -> some View {
        switch look {
        case .graphite: background(Color(white: 0.15), in: shape).shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        case .light: background(Color(white: 0.97), in: shape).shadow(color: .black.opacity(0.25), radius: 18, y: 8)
        case .glass:
            if #available(macOS 26, *) { glassEffect(.regular, in: shape) }
            else { background(.regularMaterial, in: shape).overlay(shape.stroke(.white.opacity(0.18))).shadow(color: .black.opacity(0.3), radius: 18, y: 8) }
        }
    }
}

/// Lets nearby pieces of glass flow into each other, on systems that can.
struct GlassGroup<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        if #available(macOS 26, *) { GlassEffectContainer(spacing: 28) { content } } else { content }
    }
}

/// How a card is opened: `source` is what it grows out of, and `pin` is the edge that stays still.
/// Everything is in the window's own space, from the top left.
@MainActor
final class Unfold: ObservableObject {
    enum Pin { case top(CGPoint), hang(CGPoint), bottom(CGPoint), leading(CGPoint), trailing(CGPoint) }

    @Published var open = false {
        didSet {
            if !open { landed = false; return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [weak self] in if let self, self.open { self.landed = true } }
        }
    }
    /// The drop at the source has been used up. It's removed then, because glass still shows as a dot at zero opacity.
    @Published var landed = false
    @Published var size = CGSize(width: 10, height: 10)
    let source: CGRect, pin: Pin, bounds: CGRect, look = Look.current
    let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    init(source: CGRect, pin: Pin, bounds: CGRect) { self.source = source; self.pin = pin; self.bounds = bounds }

    /// Where the open card goes, kept inside the usable part of the screen.
    var card: CGRect {
        var o: CGPoint
        switch pin {
        case .top(let p): o = p
        case .hang(let p): o = CGPoint(x: p.x - size.width / 2, y: p.y)
        case .bottom(let p): o = CGPoint(x: p.x - size.width / 2, y: p.y - size.height)
        case .leading(let p): o = CGPoint(x: p.x, y: p.y - size.height / 2)
        case .trailing(let p): o = CGPoint(x: p.x - size.width, y: p.y - size.height / 2)
        }
        o.x = max(bounds.minX, min(o.x, bounds.maxX - size.width))
        o.y = max(bounds.minY, min(o.y, bounds.maxY - size.height))
        return CGRect(origin: o, size: size)
    }
    var seed: CGRect {
        let side = max(28, min(56, min(source.width, source.height)))
        return CGRect(x: source.midX - side / 2, y: source.midY - side / 2, width: side, height: side)
    }
    var spring: Animation { calm ? .easeOut(duration: 0.12) : .spring(duration: 0.42, bounce: 0.24) }
}

/// A card that pours out of its source: a drop of glass at the source stretches into the card, then lets go.
struct UnfoldCard<Content: View>: View {
    @ObservedObject var unfold: Unfold
    @ViewBuilder let content: Content

    var body: some View {
        let open = unfold.open, card = unfold.card, seed = unfold.calm ? card : unfold.seed, at = open ? card : seed
        GlassGroup {
            ZStack(alignment: .topLeading) {
                Color.clear
                if !unfold.calm, !unfold.landed {
                    Color.clear
                        .frame(width: seed.width, height: seed.height)
                        .surface(unfold.look, Circle())
                        .scaleEffect(open ? 0.05 : 1)
                        .opacity(open ? 0 : 1)
                        .position(x: seed.midX, y: seed.midY)
                        .animation(.easeIn(duration: 0.34), value: open)
                        .transition(.asymmetric(insertion: .scale(scale: 0.05), removal: .identity))
                }
                content
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { unfold.size = $0 }
                    .opacity(open ? 1 : 0)
                    .blur(radius: open ? 0 : 10)
                    .scaleEffect(open || unfold.calm ? 1 : 0.6)
                    .frame(width: at.width, height: at.height)
                    .clipShape(RoundedRectangle(cornerRadius: open ? 26 : seed.width / 2, style: .continuous))
                    .surface(unfold.look, RoundedRectangle(cornerRadius: open ? 26 : seed.width / 2, style: .continuous))
                    .opacity(unfold.calm && !open ? 0 : 1)
                    .position(x: at.midX, y: at.midY)
            }
        }
        .overlay {
            // Outside the group, because glass covers anything drawn on its own edge.
            Color.clear.rim(unfold.look, RoundedRectangle(cornerRadius: open ? 26 : seed.width / 2, style: .continuous), on: open)
                .frame(width: at.width, height: at.height).position(x: at.midX, y: at.midY).allowsHitTesting(false)
        }
        .animation(unfold.spring, value: open)
        .animation(unfold.calm ? nil : .spring(duration: 0.32, bounce: 0.12), value: unfold.size)
        .ignoresSafeArea()
    }
}

/// A tappable area with a soft highlight, for use on top of glass.
struct SoftHighlight: ViewModifier {
    let on: Bool, radius: CGFloat
    func body(content: Content) -> some View {
        content
            .background(.primary.opacity(on ? 0.12 : 0), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .animation(.easeOut(duration: 0.14), value: on)
    }
}
