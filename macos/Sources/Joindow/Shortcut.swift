import AppKit
import Carbon.HIToolbox
import JoindowCore

extension HoldKey {
    var flag: NSEvent.ModifierFlags { switch self { case .control: .control; case .option: .option; case .shift: .shift; case .command: .command } }
    /// The same key for `RegisterEventHotKey`.
    var carbon: Int { switch self { case .control: controlKey; case .option: optionKey; case .shift: shiftKey; case .command: cmdKey } }
    static func held(_ flags: NSEvent.ModifierFlags) -> Set<HoldKey> { Set(allCases.filter { flags.contains($0.flag) }) }

    /// Held while dragging a window, to join, swap or take it out.
    static var join: HoldKey { saved(joinKey) }
    /// Held while pointing at the Dock.
    static var dock: HoldKey { saved(dockKey) }
    static let joinKey = "holdJoin", dockKey = "holdDock"
    private static func saved(_ key: String) -> HoldKey { UserDefaults.standard.string(forKey: key).flatMap(HoldKey.init) ?? .shift }
}

/// Listens for the shortcuts in any app.
/// For a key tapped twice it hears only ⇧, ⌃, ⌥ and ⌘, never what you type: macOS counts key presses, clicks and
/// scrolls, so it's enough to see whether that number went up in between. Other shortcuts come from macOS itself.
@MainActor
final class Shortcuts {
    enum Command: String, CaseIterable, Identifiable {
        case clipboard, edit, minimise, fill, layout, separate
        var id: Self { self }
        var title: String {
            switch self {
            case .clipboard: "Open the clipboard"
            case .edit: "Edit the file under the pointer"
            case .minimise: "Minimise"
            case .fill: "Fill the screen, or go back"
            case .layout: "Next layout"
            case .separate: "Separate"
            }
        }
        var original: Trigger { self == .clipboard || self == .edit ? .twice(.shift) : .none }
        var key: String { "shortcut-" + rawValue }
        var trigger: Trigger { UserDefaults.standard.string(forKey: key).flatMap(Trigger.init) ?? original }
        func set(_ t: Trigger) {
            UserDefaults.standard.set(t == original ? nil : t.saved, forKey: key)
            NotificationCenter.default.post(name: Shortcuts.changed, object: nil)
        }
    }

    static let changed = Notification.Name("JoindowShortcutsChanged")
    /// Nothing starts while new keys are being chosen.
    static var paused = false { didSet { if paused != oldValue { NotificationCenter.default.post(name: changed, object: nil) } } }
    /// The ones macOS wouldn't give us, because another app has them.
    private(set) static var refused: Set<Command> = []

    private var monitors: [Any] = [], used: [UInt32] = [], taps: [HoldKey: DoubleTap] = [:]
    private var hot: [(ref: EventHotKeyRef, trigger: Trigger)] = [], handler: EventHandlerRef?
    private let action: @MainActor (Set<Command>) -> Void

    init(_ action: @escaping @MainActor (Set<Command>) -> Void) {
        self.action = action
        let changed: (NSEvent) -> Void = { [weak self] e in MainActor.assumeIsolated { self?.tapped(e) } }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: changed) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { changed($0); return $0 }) { monitors.append(m) }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            guard let me, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr else { return OSStatus(eventNotHandledErr) }
            let this = Unmanaged<Shortcuts>.fromOpaque(me).takeUnretainedValue(), n = Int(id.id)
            MainActor.assumeIsolated { if this.hot.indices.contains(n) { this.start(this.hot[n].trigger) } }
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
        NotificationCenter.default.addObserver(forName: Self.changed, object: nil, queue: nil) { [weak self] _ in MainActor.assumeIsolated { self?.reload() } }
        reload()
    }

    private func reload() {
        hot.forEach { UnregisterEventHotKey($0.ref) }
        hot = []
        taps = [:]
        Self.refused = []
        guard !Self.paused else { return }
        for c in Command.allCases {
            switch c.trigger {
            case .none: break
            case .twice(let k): taps[k] = DoubleTap()
            case .keys(let code, let holding, _):
                guard !hot.contains(where: { $0.trigger == c.trigger }) else { continue }
                let flags = holding.reduce(0) { $0 | $1.carbon }
                var ref: EventHotKeyRef?
                let id = EventHotKeyID(signature: 0x4A6F696E /* Join */, id: UInt32(hot.count))
                if RegisterEventHotKey(code, UInt32(flags), id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref { hot.append((ref, c.trigger)) } else { Self.refused.insert(c) }
            }
        }
    }

    private func start(_ t: Trigger) { action(Set(Command.allCases.filter { $0.trigger == t })) }

    private func tapped(_ event: NSEvent) {
        guard !taps.isEmpty else { return }
        let used = [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel].map { CGEventSource.counterForEventType(.combinedSessionState, eventType: $0) }
        if used != self.used { for k in taps.keys { taps[k]?.reset() } }
        self.used = used
        let flags = event.modifierFlags.intersection([.option, .command, .control, .shift, .function])
        for k in Array(taps.keys) where taps[k]?.modifiersChanged(alone: flags == k.flag, none: flags.isEmpty, at: event.timestamp) == true { return start(.twice(k)) }
    }
}
