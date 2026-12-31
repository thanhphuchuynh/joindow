import Foundation

/// A key you hold, or tap twice on its own.
public enum HoldKey: String, CaseIterable, Sendable {
    // In the order macOS writes them.
    case control, option, shift, command
    public var symbol: String { switch self { case .control: "⌃"; case .option: "⌥"; case .shift: "⇧"; case .command: "⌘" } }
    public var name: String { rawValue.capitalized }
}

/// What starts something: one key tapped twice, or a few pressed together.
public enum Trigger: Equatable, Sendable {
    case none, twice(HoldKey), keys(code: UInt32, holding: Set<HoldKey>, label: String)

    /// How it's kept in the settings, for example `twice shift` or `keys 9 option,command V`.
    public var saved: String {
        switch self {
        case .none: "none"
        case .twice(let k): "twice \(k.rawValue)"
        case .keys(let code, let holding, let label): "keys \(code) \(Self.sorted(holding).map(\.rawValue).joined(separator: ",")) \(label)"
        }
    }
    public init?(_ saved: String) {
        let p = saved.split(separator: " ", maxSplits: 3).map(String.init)
        switch p.first {
        case "none": self = .none
        case "twice":
            guard p.count == 2, let k = HoldKey(rawValue: p[1]) else { return nil }
            self = .twice(k)
        case "keys":
            // Without any held keys there are two spaces in a row, which count as one.
            guard p.count >= 3, let code = UInt32(p[1]) else { return nil }
            let names = p.count == 4 ? p[2].split(separator: ",").map(String.init) : [], keys = names.compactMap(HoldKey.init)
            guard keys.count == names.count else { return nil }
            self = .keys(code: code, holding: Set(keys), label: p[p.count - 1])
        default: return nil
        }
    }
    private static func sorted(_ keys: Set<HoldKey>) -> [HoldKey] { HoldKey.allCases.filter(keys.contains) }

    /// One entry for each key, to draw as key caps.
    public var caps: [String] {
        switch self {
        case .none: []
        case .twice(let k): [k.symbol, k.symbol]
        case .keys(_, let holding, let label): Self.sorted(holding).map(\.symbol) + [label]
        }
    }
    /// For a short list, such as `⇧ twice` or `⌥⌘V`.
    public var short: String {
        switch self {
        case .none: "Not set"
        case .twice(let k): "\(k.symbol) twice"
        case .keys: caps.joined()
        }
    }
    /// Inside a sentence, after “press”.
    public var spoken: String { if case .twice(let k) = self { "\(k.name) twice" } else { short } }

    /// Why these keys would get in the way of typing or of other apps, or nil if they're fine.
    public var problem: String? {
        guard case .keys(_, let holding, let label) = self else { return nil }
        if label.count > 1, label.first == "F" { return nil }   // F1 to F19 are fine on their own
        if holding.isEmpty || holding == [.shift] { return "Add ⌃, ⌥ or ⌘, so you can still type" }
        if holding == [.command] { return "Apps use ⌘\(label) themselves. Add ⌃, ⌥ or ⇧" }
        return nil
    }
}
