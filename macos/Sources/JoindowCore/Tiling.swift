import CoreGraphics

public enum Axis: String, Sendable, Codable { case row, column }
public enum Edge: Sendable { case left, right, top, bottom }

/// Windows fitted together: a tree whose leaves are windows and whose splits are the bars between them.
/// All positions count from the top left of the main screen.
public indirect enum Tile: Codable, Equatable, Sendable {
    case window(Int)
    case split(id: Int, axis: Axis, ratio: CGFloat, Tile, Tile)

    public var windows: [Int] {
        switch self {
        case .window(let id): [id]
        case .split(_, _, _, let a, let b): a.windows + b.windows
        }
    }

    /// The same arrangement with other window numbers.
    public func renamed(_ name: (Int) -> Int) -> Tile {
        switch self {
        case .window(let id): .window(name(id))
        case .split(let id, let axis, let ratio, let a, let b): .split(id: id, axis: axis, ratio: ratio, a.renamed(name), b.renamed(name))
        }
    }

    /// Without one window. The others fill its space.
    public func without(_ window: Int) -> Tile? {
        switch self {
        case .window(let id): return id == window ? nil : self
        case .split(let id, let axis, let ratio, let a, let b):
            guard let a = a.without(window) else { return b.without(window) }
            guard let b = b.without(window) else { return a }
            return .split(id: id, axis: axis, ratio: ratio, a, b)
        }
    }

    /// Whether two arrangements look alike.
    public func resembles(_ other: Tile) -> Bool {
        switch (self, other) {
        case (.window(let a), .window(let b)): a == b
        case (.split(_, let a, let r, let x, let y), .split(_, let b, let q, let u, let v)): a == b && abs(r - q) < 0.06 && x.resembles(u) && y.resembles(v)
        default: false
        }
    }

    /// Where each window goes, for drawing small pictures. Minimum sizes don't matter there.
    public func cells(in box: CGRect, gap: CGFloat) -> [(id: Int, rect: CGRect)] {
        guard case .split(_, let axis, let ratio, let a, let b) = self else { return windows.map { ($0, box) } }
        if axis == .row {
            let first = (box.width - gap) * ratio
            return a.cells(in: CGRect(x: box.minX, y: box.minY, width: first, height: box.height), gap: gap) + b.cells(in: CGRect(x: box.minX + first + gap, y: box.minY, width: box.width - first - gap, height: box.height), gap: gap)
        }
        let first = (box.height - gap) * ratio
        return a.cells(in: CGRect(x: box.minX, y: box.minY, width: box.width, height: first), gap: gap) + b.cells(in: CGRect(x: box.minX, y: box.minY + first + gap, width: box.width, height: box.height - first - gap), gap: gap)
    }

    fileprivate var lastSplit: Int {
        guard case .split(let id, _, _, let a, let b) = self else { return 0 }
        return max(id, a.lastSplit, b.lastSplit)
    }
}

/// Ready-made arrangements for two or more windows.
public struct Layout: Sendable {
    public let name: String, tree: Tile

    public static func all(for ids: [Int], in size: CGSize) -> [Layout] {
        var next = 0
        func id() -> Int { next += 1; return next }
        // Equal shares have to allow for the gaps, so work from the real length.
        func line(_ ids: [Int], _ axis: Axis, _ length: CGFloat) -> Tile {
            guard ids.count > 1 else { return .window(ids[0]) }
            let n = CGFloat(ids.count), share = (length - TileGroup.gap * (n - 1)) / n
            return .split(id: id(), axis: axis, ratio: share / (length - TileGroup.gap), .window(ids[0]), line(Array(ids.dropFirst()), axis, length - share - TileGroup.gap))
        }
        func two(_ axis: Axis, _ ratio: CGFloat, _ a: Tile, _ b: Tile) -> Tile { .split(id: id(), axis: axis, ratio: ratio, a, b) }
        guard ids.count > 1 else { return [] }
        let w = size.width, h = size.height, first = Tile.window(ids[0]), rest = Array(ids.dropFirst()), half = (ids.count + 1) / 2
        switch ids.count {
        case 2:
            let last = Tile.window(ids[1])
            return [Layout(name: "Halves", tree: line(ids, .row, w)), Layout(name: "Wide left", tree: two(.row, 0.64, first, last)), Layout(name: "Wide right", tree: two(.row, 0.36, first, last)), Layout(name: "Top and bottom", tree: line(ids, .column, h))]
        case 3:
            return [Layout(name: "One large", tree: two(.row, 0.6, first, line(rest, .column, h))), Layout(name: "Columns", tree: line(ids, .row, w)), Layout(name: "Rows", tree: line(ids, .column, h)), Layout(name: "Wide top", tree: two(.column, 0.55, first, line(rest, .row, w)))]
        default:
            return [Layout(name: "Grid", tree: two(.column, 0.5, line(Array(ids.prefix(half)), .row, w), line(Array(ids.dropFirst(half)), .row, w))), Layout(name: "One large", tree: two(.row, 0.58, first, line(rest, .column, h))), Layout(name: "Columns", tree: line(ids, .row, w))]
        }
    }
}

public struct Bar {
    public let id: Int, axis: Axis, rect: CGRect
    /// Where the split's area starts along its axis, and how much room its two sides share.
    public let origin: CGFloat, first: CGFloat, total: CGFloat
}

public struct TileGroup {
    public static let gap: CGFloat = 8
    static let smallest = CGSize(width: 220, height: 140)

    public var frame: CGRect
    public private(set) var tree: Tile
    /// Sizes that windows have refused to go below.
    public var minimum: [Int: CGSize] = [:]
    private var nextSplit = 1

    public init(frame: CGRect, window: Int) { self.frame = frame; tree = .window(window) }

    public init(frame: CGRect, tree: Tile) { self.frame = frame; self.tree = tree; nextSplit = tree.lastSplit + 1 }

    /// Rearranges the same windows.
    public mutating func arrange(_ tree: Tile) { self.tree = tree; nextSplit = tree.lastSplit + 1 }

    public mutating func swap(_ a: Int, _ b: Int) { tree = tree.renamed { $0 == a ? b : $0 == b ? a : $0 } }

    // MARK: Layout

    public func needs(_ axis: Axis) -> CGFloat { needs(tree, axis) }

    private func needs(_ tile: Tile, _ axis: Axis) -> CGFloat {
        switch tile {
        case .window(let id):
            let own = minimum[id] ?? .zero
            return axis == .row ? max(own.width, Self.smallest.width) : max(own.height, Self.smallest.height)
        case .split(_, let a, _, let l, let r):
            return a == axis ? needs(l, axis) + needs(r, axis) + Self.gap : max(needs(l, axis), needs(r, axis))
        }
    }

    public func layout() -> (windows: [Int: CGRect], bars: [Bar]) {
        var windows: [Int: CGRect] = [:], bars: [Bar] = []
        func place(_ tile: Tile, _ box: CGRect) {
            switch tile {
            case .window(let id): windows[id] = box.integral
            case .split(let id, let axis, let ratio, let a, let b):
                let row = axis == .row, total = (row ? box.width : box.height) - Self.gap
                let first = max(needs(a, axis), min(total - needs(b, axis), total * ratio)).rounded()
                let origin = row ? box.minX : box.minY
                if row {
                    place(a, CGRect(x: box.minX, y: box.minY, width: first, height: box.height))
                    bars.append(Bar(id: id, axis: axis, rect: CGRect(x: box.minX + first, y: box.minY, width: Self.gap, height: box.height), origin: origin, first: first, total: total))
                    place(b, CGRect(x: box.minX + first + Self.gap, y: box.minY, width: total - first, height: box.height))
                } else {
                    place(a, CGRect(x: box.minX, y: box.minY, width: box.width, height: first))
                    bars.append(Bar(id: id, axis: axis, rect: CGRect(x: box.minX, y: box.minY + first, width: box.width, height: Self.gap), origin: origin, first: first, total: total))
                    place(b, CGRect(x: box.minX, y: box.minY + first + Self.gap, width: box.width, height: total - first))
                }
            }
        }
        place(tree, frame)
        return (windows, bars)
    }

    /// Grows to fit the windows' minimum sizes and stays inside the screen. False if it can't.
    @discardableResult
    public mutating func fit(in area: CGRect) -> Bool {
        let w = needs(.row), h = needs(.column)
        frame.size.width = min(max(frame.width, w), area.width)
        frame.size.height = min(max(frame.height, h), area.height)
        frame.origin.x = max(area.minX, min(frame.minX, area.maxX - frame.width))
        frame.origin.y = max(area.minY, min(frame.minY, area.maxY - frame.height))
        return w <= area.width && h <= area.height
    }

    // MARK: Changes

    /// Moves a bar so the side before it has this length.
    public mutating func setSplit(_ id: Int, first: CGFloat) {
        guard let bar = layout().bars.first(where: { $0.id == id }), bar.total > 0 else { return }
        func change(_ tile: Tile) -> Tile {
            guard case .split(let i, let axis, let ratio, let a, let b) = tile else { return tile }
            if i != id { return .split(id: i, axis: axis, ratio: ratio, change(a), change(b)) }
            let clamped = max(needs(a, axis), min(bar.total - needs(b, axis), first))
            return .split(id: i, axis: axis, ratio: clamped / bar.total, a, b)
        }
        tree = change(tree)
    }

    /// Takes a window out; the others fill its space. False if it was the only one.
    @discardableResult
    public mutating func remove(_ window: Int) -> Bool {
        minimum[window] = nil
        guard let rest = tree.without(window) else { return false }
        tree = rest
        return true
    }

    /// Adds a window along one side of the whole group. The others keep their sizes and the group grows.
    public mutating func add(_ window: Int, at edge: Edge, length: CGFloat) {
        let axis: Axis = edge == .left || edge == .right ? .row : .column, before = edge == .left || edge == .top
        let own = axis == .row ? frame.width : frame.height
        if axis == .row {
            if before { frame.origin.x -= length + Self.gap }
            frame.size.width += length + Self.gap
        } else {
            if before { frame.origin.y -= length + Self.gap }
            frame.size.height += length + Self.gap
        }
        tree = .split(id: nextSplit, axis: axis, ratio: (before ? length : own) / (own + length), before ? .window(window) : tree, before ? tree : .window(window))
        nextSplit += 1
    }

    /// The user resized one window by its own edge, from `old` to `new`. Move the bar on that edge,
    /// or the outside of the group if there isn't one.
    public mutating func resized(_ window: Int, from old: CGRect, to new: CGRect) {
        let slack: CGFloat = 3
        func bar(_ axis: Axis, windowFirst: Bool) -> Int? {
            var found: Int?
            func look(_ tile: Tile) {
                guard case .split(let id, let a, _, let l, let r) = tile else { return }
                let first = l.windows.contains(window)
                if a == axis, first == windowFirst { found = id }   // the deepest one wins
                look(first ? l : r)
            }
            look(tree)
            return found
        }
        func origin(_ id: Int) -> CGFloat { layout().bars.first { $0.id == id }?.origin ?? 0 }
        if abs(new.maxX - old.maxX) > slack {
            if let id = bar(.row, windowFirst: true) { setSplit(id, first: new.maxX - origin(id)) } else { frame.size.width += new.maxX - old.maxX }
        }
        if abs(new.minX - old.minX) > slack {
            if let id = bar(.row, windowFirst: false) { setSplit(id, first: new.minX - Self.gap - origin(id)) } else { frame.size.width -= new.minX - old.minX; frame.origin.x += new.minX - old.minX }
        }
        if abs(new.maxY - old.maxY) > slack {
            if let id = bar(.column, windowFirst: true) { setSplit(id, first: new.maxY - origin(id)) } else { frame.size.height += new.maxY - old.maxY }
        }
        if abs(new.minY - old.minY) > slack {
            if let id = bar(.column, windowFirst: false) { setSplit(id, first: new.minY - Self.gap - origin(id)) } else { frame.size.height -= new.minY - old.minY; frame.origin.y += new.minY - old.minY }
        }
    }
}
