import CoreGraphics

/// The part of a photo to keep, counted from its top left, from 0 to 1.
public struct Crop: Equatable, Sendable {
    public enum Shape: String, CaseIterable, Sendable {
        case free = "Free", square = "Square", portrait = "4:5", wide = "16:9", tall = "9:16"
        var ratio: CGFloat? { switch self { case .free: nil; case .square: 1; case .portrait: 0.8; case .wide: 16.0 / 9; case .tall: 9.0 / 16 } }
    }
    public enum Grip: Sendable { case inside, topLeft, topRight, bottomLeft, bottomRight }

    public private(set) var part = CGRect(x: 0, y: 0, width: 1, height: 1), shape = Shape.free
    /// The photo's width divided by its height.
    private let photo: CGFloat
    static let least: CGFloat = 0.08

    public init(photo size: CGSize) { photo = size.width / max(size.height, 1) }

    private var ratio: CGFloat? { shape.ratio.map { $0 / photo } }

    /// As much of the photo as this shape allows, in the middle.
    public mutating func choose(_ shape: Shape) {
        self.shape = shape
        guard let r = ratio else { return part = CGRect(x: 0, y: 0, width: 1, height: 1) }
        let w = min(1, r), h = w / r
        part = CGRect(x: (1 - w) / 2, y: (1 - h) / 2, width: w, height: h)
    }

    /// What's at this point. Corners reach a little outside the part too.
    public func grip(at p: CGPoint, reach: CGSize) -> Grip? {
        let x = (abs(p.x - part.minX) < reach.width, abs(p.x - part.maxX) < reach.width), y = (abs(p.y - part.minY) < reach.height, abs(p.y - part.maxY) < reach.height)
        if y.0, x.0 { return .topLeft }
        if y.0, x.1 { return .topRight }
        if y.1, x.0 { return .bottomLeft }
        if y.1, x.1 { return .bottomRight }
        return part.contains(p) ? .inside : nil
    }

    /// Follows a drag that began with the part at `from`.
    public mutating func drag(_ grip: Grip, from: CGRect, by d: CGSize) {
        if grip == .inside {
            part = CGRect(x: max(0, min(1 - from.width, from.minX + d.width)), y: max(0, min(1 - from.height, from.minY + d.height)), width: from.width, height: from.height)
            return
        }
        let left = grip == .topLeft || grip == .bottomLeft, top = grip == .topLeft || grip == .topRight
        // The corner across stays where it is.
        let still = CGPoint(x: left ? from.maxX : from.minX, y: top ? from.maxY : from.minY), room = CGSize(width: left ? still.x : 1 - still.x, height: top ? still.y : 1 - still.y)
        var w = min(room.width, max(Self.least, from.width + (left ? -d.width : d.width))), h = min(room.height, max(Self.least, from.height + (top ? -d.height : d.height)))
        if let r = ratio {
            w = min(max(w, h * r, Self.least, Self.least * r), room.width, room.height * r)
            h = w / r
        }
        part = CGRect(x: left ? still.x - w : still.x, y: top ? still.y - h : still.y, width: w, height: h)
    }
}
