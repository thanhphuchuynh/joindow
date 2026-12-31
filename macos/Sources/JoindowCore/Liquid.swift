import CoreGraphics

/// The glass that stretches between two windows as one is dragged towards the other.
/// Positions count from the top left.
public enum Liquid {
    /// How far apart two windows start to notice each other.
    public static let reach: CGFloat = 96
    /// The closeness at which the two sides touch. Letting go after this joins the windows.
    public static let touching: CGFloat = 0.45

    public struct Meeting: Equatable {
        /// The side of the still window that the moving one is on.
        public let edge: Edge
        /// 0 at the limit of reach, 1 when side by side.
        public let closeness: CGFloat
        public var connected: Bool { closeness >= Liquid.touching }
        public init(edge: Edge, closeness: CGFloat) { self.edge = edge; self.closeness = closeness }
    }

    /// Whether a moving window is beside a still one, close enough, and level enough to join.
    public static func meeting(_ moving: CGRect, _ still: CGRect) -> Meeting? {
        let across = min(moving.maxY, still.maxY) - max(moving.minY, still.minY)
        let along = min(moving.maxX, still.maxX) - max(moving.minX, still.minX)
        let level = across > max(80, min(moving.height, still.height) * 0.35)
        let above = along > max(80, min(moving.width, still.width) * 0.35)
        var gaps: [(Edge, CGFloat)] = []
        if level { gaps += [(.right, moving.minX - still.maxX), (.left, still.minX - moving.maxX)] }
        if above { gaps += [(.bottom, moving.minY - still.maxY), (.top, still.minY - moving.maxY)] }
        // A little overlap still counts as side by side.
        guard let best = gaps.filter({ $0.1 > -36 && $0.1 < reach }).min(by: { abs($0.1) < abs($1.1) }) else { return nil }
        return Meeting(edge: best.0, closeness: min(1, max(0, 1 - max(0, best.1 - TileGroup.gap) / (reach - TileGroup.gap))))
    }

    /// One outline: a rim around each window, and between them two bulges that become a neck.
    public static func path(still: CGRect, moving: CGRect, _ meeting: Meeting, rim: CGFloat, radius: CGFloat) -> CGPath {
        func rounded(_ r: CGRect) -> CGPath {
            let r = r.insetBy(dx: -rim, dy: -rim), c = min(radius, r.width / 2, r.height / 2)
            return CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil)
        }
        let sideways = meeting.edge == .left || meeting.edge == .right
        // Work as if the windows were side by side, then turn the result if they're stacked.
        func turn(_ r: CGRect) -> CGRect { sideways ? r : CGRect(x: r.minY, y: r.minX, width: r.height, height: r.width) }
        let a = turn(still).insetBy(dx: -rim, dy: -rim), b = turn(moving).insetBy(dx: -rim, dy: -rim)
        let first = a.midX < b.midX ? a : b, second = a.midX < b.midX ? b : a
        let x0 = first.maxX, x1 = second.minX, gap = x1 - x0
        let top = max(a.minY, b.minY), bottom = min(a.maxY, b.maxY), m = (top + bottom) / 2, room = max(0, (bottom - top) / 2 - radius)
        let whole = rounded(still).union(rounded(moving))
        guard gap > 0.5, room > 8 else { return whole }

        let t = meeting.closeness, base = min(room, 46 + 150 * t), between = CGMutablePath()
        if t < touching {
            // Two bulges reaching for each other. They meet exactly when t gets to `touching`.
            let out = gap / 2 * pow(t / touching, 1.6)
            for (x, d) in [(x0, out), (x1, -out)] {
                between.move(to: CGPoint(x: x, y: m - base))
                between.addCurve(to: CGPoint(x: x + d, y: m), control1: CGPoint(x: x, y: m - base * 0.45), control2: CGPoint(x: x + d, y: m - base * 0.4))
                between.addCurve(to: CGPoint(x: x, y: m + base), control1: CGPoint(x: x + d, y: m + base * 0.4), control2: CGPoint(x: x, y: m + base * 0.45))
                between.closeSubpath()
            }
        } else {
            let k = (t - touching) / (1 - touching), waist = min(base * 0.94, 7 + (base - 7) * k), mid = (x0 + x1) / 2
            between.move(to: CGPoint(x: x0, y: m - base))
            between.addCurve(to: CGPoint(x: mid, y: m - waist), control1: CGPoint(x: x0, y: m - waist), control2: CGPoint(x: x0 + gap * 0.2, y: m - waist))
            between.addCurve(to: CGPoint(x: x1, y: m - base), control1: CGPoint(x: x1 - gap * 0.2, y: m - waist), control2: CGPoint(x: x1, y: m - waist))
            between.addLine(to: CGPoint(x: x1, y: m + base))
            between.addCurve(to: CGPoint(x: mid, y: m + waist), control1: CGPoint(x: x1, y: m + waist), control2: CGPoint(x: x1 - gap * 0.2, y: m + waist))
            between.addCurve(to: CGPoint(x: x0, y: m + base), control1: CGPoint(x: x0 + gap * 0.2, y: m + waist), control2: CGPoint(x: x0, y: m + waist))
            between.closeSubpath()
        }
        // Swapping x and y turns it back.
        var swap = CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        return whole.union(sideways ? between : between.copy(using: &swap) ?? between)
    }
}
