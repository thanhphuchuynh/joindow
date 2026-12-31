import AppKit
import JoindowCore
import SwiftUI

/// Records new keys for the shortcuts in Settings.
@MainActor
final class ShortcutsModel: ObservableObject {
    typealias Command = Shortcuts.Command
    @Published var triggers: [Command: Trigger] = [:]
    @Published var recording: Command?
    /// The keys held so far while recording.
    @Published var held: [String] = []
    /// Why the keys just pressed weren't taken.
    @Published var note = ""
    private var monitor: Any?, taps: [HoldKey: DoubleTap] = [:]

    init() { refresh() }
    func refresh() { triggers = Dictionary(uniqueKeysWithValues: Command.allCases.map { ($0, $0.trigger) }) }
    var changed: Bool { Command.allCases.contains { $0.trigger != $0.original } || HoldKey.join != .shift || HoldKey.dock != .shift }

    func toggle(_ c: Command) { recording == c ? stop() : start(c) }
    private func start(_ c: Command) {
        stop()
        recording = c
        taps = Dictionary(uniqueKeysWithValues: HoldKey.allCases.map { ($0, DoubleTap()) })
        Shortcuts.paused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] e in MainActor.assumeIsolated { self?.take(e) == true ? nil : e } }
    }
    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
        held = []
        note = ""
        Shortcuts.paused = false
    }

    /// True if the key was used, so nothing else hears it.
    func take(_ e: NSEvent) -> Bool {
        guard let c = recording else { return false }
        let holding = HoldKey.held(e.modifierFlags)
        if e.type == .flagsChanged {
            held = HoldKey.allCases.filter(holding.contains).map(\.symbol)
            for k in HoldKey.allCases where taps[k]?.modifiersChanged(alone: holding == [k], none: holding.isEmpty, at: e.timestamp) == true { set(.twice(k), for: c); break }
            return false
        }
        for k in HoldKey.allCases { taps[k]?.reset() }
        if e.isARepeat { return true }
        if holding.isEmpty, e.keyCode == 53 { stop(); return true }                          // Esc leaves it as it was
        if holding.isEmpty, e.keyCode == 51 || e.keyCode == 117 { set(.none, for: c); return true }   // Delete removes it
        set(.keys(code: UInt32(e.keyCode), holding: holding, label: Self.label(e)), for: c)
        return true
    }

    func set(_ t: Trigger, for c: Command) {
        if let problem = t.problem { note = problem; return }
        // The clipboard and editing can share: which one you get depends on where the pointer is.
        let pair: Set<Command> = [.clipboard, .edit]
        if t != .none, let other = Command.allCases.first(where: { $0 != c && $0.trigger == t && !(pair.contains(c) && pair.contains($0)) }) {
            note = "Already used for “\(other.title)”"
            return
        }
        stop()
        c.set(t)
        refresh()
        if Shortcuts.refused.contains(c) { note = "Another app is using \(t.short)"; c.set(.none); refresh() }
    }
    func reset() {
        stop()
        for k in [HoldKey.joinKey, HoldKey.dockKey] { UserDefaults.standard.removeObject(forKey: k) }
        for c in Command.allCases { c.set(c.original) }
        refresh()
    }

    private static func label(_ e: NSEvent) -> String {
        let special: [UInt16: String] = [49: "Space", 36: "↩", 76: "⌤", 48: "⇥", 51: "⌫", 117: "⌦", 53: "⎋", 123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
                                         122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19"]
        if let s = special[e.keyCode] { return s }
        let typed = (e.characters(byApplyingModifiers: []) ?? "").uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? "Key \(e.keyCode)" : typed
    }
}

struct ShortcutSettings: View {
    @ObservedObject var model: ShortcutsModel
    @AppStorage(HoldKey.joinKey) private var join = HoldKey.shift.rawValue
    @AppStorage(HoldKey.dockKey) private var dock = HoldKey.shift.rawValue

    var body: some View {
        Group {
            Section {
                row(.clipboard)
                row(.edit)
            } header: { Text("Anywhere") } footer: {
                if let t = model.triggers[.clipboard], t != .none, t == model.triggers[.edit] { small("With the same keys for both, Joindow edits when you point at a file, and opens the clipboard anywhere else.") }
            }
            Section("The group you’re in") { ForEach([Shortcuts.Command.minimise, .fill, .layout, .separate]) { row($0) } }
            Section {
                hold("Drag a window to join, swap or take it out", $join, [.option, .shift, .command])   // with Control, macOS makes it a right click
                hold("Point at an app in the Dock", $dock, HoldKey.allCases)
            } header: { Text("Hold while using the mouse") } footer: {
                if join == HoldKey.option.rawValue { small("macOS also uses Option to tile windows while you drag. You can turn that off in System Settings, under Desktop & Dock.") }
            }
            Section { Button("Use the Original Shortcuts") { model.reset() }.disabled(!model.changed) }
        }
        .onDisappear { model.stop() }
    }
    private func small(_ s: String) -> some View { Text(s).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
    private func hold(_ title: String, _ key: Binding<String>, _ all: [HoldKey]) -> some View {
        Picker(title, selection: key) { ForEach(all, id: \.rawValue) { Text("\($0.symbol)  \($0.name)").tag($0.rawValue) } }
    }

    private func row(_ c: Shortcuts.Command) -> some View {
        let on = model.recording == c, t = model.triggers[c] ?? .none
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(c.title)
                if on { Text(model.note.isEmpty ? "Or tap ⇧, ⌃, ⌥ or ⌘ twice. ⌫ removes it, Esc cancels." : model.note).font(.subheadline).foregroundStyle(model.note.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange)) }
            }
            Spacer(minLength: 12)
            if !on, t != .none {
                Button { model.set(.none, for: c) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }.buttonStyle(.plain).help("Remove").accessibilityLabel("Remove the shortcut for \(c.title)")
            }
            Button { model.toggle(c) } label: {
                HStack(spacing: 4) {
                    if on, model.held.isEmpty { Text("Press keys").foregroundStyle(.secondary) }
                    else if !on, t == .none { Text("Add…").foregroundStyle(.secondary) }
                    else { ForEach(Array((on ? model.held : t.caps).enumerated()), id: \.offset) { Cap(text: $1) } }
                }
                .frame(minWidth: 84, minHeight: 24).padding(.horizontal, 5).padding(.vertical, 2)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay { if on { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.joindowBlue, lineWidth: 2) } }
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(on ? "Press the new keys for \(c.title)" : "\(c.title): \(t.short). Change")
        }
    }
}

/// One key, drawn like on a keyboard.
private struct Cap: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 12, weight: .semibold, design: .rounded)).padding(.horizontal, 6).frame(minWidth: 24, minHeight: 22)
            .background(.background.opacity(0.9), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.primary.opacity(0.18), lineWidth: 1) }
    }
}
