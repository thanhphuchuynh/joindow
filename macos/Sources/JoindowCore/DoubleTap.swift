import Foundation

/// Recognises a modifier key tapped twice on its own.
/// Holding it, or using it with a key, click or other modifier, doesn't count.
public struct DoubleTap {
    public var window: TimeInterval = 0.4
    private var pressedAt: TimeInterval?, lastTap: TimeInterval?

    public init() {}

    /// Call when the modifiers change. `alone` means only our key is down; `none` means nothing is.
    /// Returns true when the second tap ends, so a key held for a capital letter or a drag never counts.
    public mutating func modifiersChanged(alone: Bool, none: Bool, at time: TimeInterval) -> Bool {
        if alone {
            if pressedAt == nil { pressedAt = time }
        } else if none, let start = pressedAt {
            pressedAt = nil
            guard time - start <= window else { lastTap = nil; return false }
            if let last = lastTap, start - last <= window { lastTap = nil; return true }
            lastTap = time
        } else if !none { reset() }
        return false
    }

    /// Call on any other key press or click.
    public mutating func reset() { pressedAt = nil; lastTap = nil }
}
