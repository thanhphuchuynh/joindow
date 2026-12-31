import AppKit
import ImageIO
import JoindowCore
import SwiftUI
import UniformTypeIdentifiers

/// What you can change about the clipboard history.
enum ClipSettings {
    static let on = "clipboard", limit = "clipLimit", days = "clipDays", pictures = "clipPictures", files = "clipFiles", pastes = "clipPastes", plain = "clipPlain", ignored = "clipIgnored"
    static let defaults: [String: Any] = [on: true, limit: ClipHistory.limit, days: 0, pictures: true, files: true, pastes: true, plain: false, ignored: [String]()]
    private static var d: UserDefaults { .standard }
    static func yes(_ key: String) -> Bool { d.object(forKey: key) as? Bool ?? defaults[key] as? Bool ?? false }
    static func number(_ key: String) -> Int { d.object(forKey: key) as? Int ?? defaults[key] as? Int ?? 0 }
    /// Apps to never remember anything from.
    static var ignoredApps: [String] { get { d.stringArray(forKey: ignored) ?? [] } set { d.set(newValue, forKey: ignored) } }
    static var oldest: Date { let n = number(days); return n > 0 ? Date().addingTimeInterval(-Double(n) * 86400) : .distantPast }
}

/// Remembers what you copy, and shows it at the pointer. Everything stays on this Mac.
@MainActor
final class Clipboard {
    static var enabled: Bool { ClipSettings.yes(ClipSettings.on) }
    /// macOS can ask before an app reads what others copied. Without that, there's nothing to remember.
    static var blocked: Bool {
        if #available(macOS 15.4, *) { return NSPasteboard.general.accessBehavior == .alwaysDeny }
        return false
    }

    private static let file = "clipboard.json", pictures = Store.folder.appendingPathComponent("Pictures")
    let model: ClipModel, panel = CardPanel()
    private let board: NSPasteboard
    private var count: Int, timer: Timer?, saving: Task<Void, Never>?

    init(_ board: NSPasteboard = .general) {
        self.board = board
        count = board.changeCount
        model = ClipModel(Store.read(ClipHistory.self, Self.file) ?? ClipHistory())
        try? FileManager.default.createDirectory(at: Self.pictures, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        model.onPick = { [weak self] in self?.use($0) }
        model.onChange = { [weak self] message, old in
            guard let self else { return }
            self.save()
            guard let message else { return }
            Toast.show(message, above: self.panel.isOpen ? self.panel.cardFrame : nil) { [weak self] in self?.model.history = old; self?.save() }
        }
        panel.onKey = { [weak self] in
            // While a word is still being composed, as in Japanese, the keys belong to that.
            if (self?.panel.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
            return self?.model.key($0) ?? false
        }
        // There's no notice when something is copied, but asking for the count is almost free.
        timer = .scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        timer?.tolerance = 0.1
        trim()
        tidy()
    }

    /// Follows the limits in Settings.
    func trim() {
        let old = model.history
        model.history.trim(limit: ClipSettings.number(ClipSettings.limit), before: ClipSettings.oldest)
        if model.history != old { save() }
    }
    /// How much room it takes on disk.
    var size: Int {
        let files = [Store.folder.appendingPathComponent(Self.file)] + ((try? FileManager.default.contentsOfDirectory(at: Self.pictures, includingPropertiesForKeys: nil)) ?? [])
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
    }

    // MARK: Remembering

    func look() {
        guard board.changeCount != count else { return }
        count = board.changeCount
        guard Self.enabled, let types = board.types?.map(\.rawValue), !ClipHistory.isPrivate(types) else { return }
        let app = NSWorkspace.shared.frontmostApplication
        if let id = app?.bundleIdentifier, ClipSettings.ignoredApps.contains(id) { return }
        if let clip = read(app) { return remember(clip) }
        if ClipSettings.yes(ClipSettings.pictures) { readPicture(app) }
    }
    private func remember(_ clip: Clip) {
        model.history.add(clip, limit: ClipSettings.number(ClipSettings.limit))
        trim()
        save()
    }

    private func read(_ app: NSRunningApplication?) -> Clip? {
        let bundle = app?.bundleIdentifier, name = app?.localizedName ?? "Unknown app"
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
            guard ClipSettings.yes(ClipSettings.files) else { return nil }
            return Clip(kind: .files, text: files.map(\.path).joined(separator: "\n"), app: bundle, appName: name, date: Date())
        }
        if let text = board.string(forType: .string), !text.isEmpty {
            guard text.utf8.count < 2_000_000 else { return nil }
            var extra: [String: Data] = [:]
            for type in [NSPasteboard.PasteboardType.rtf, .html] { if let data = board.data(forType: type), data.count < 100_000 { extra[type.rawValue] = data } }
            return Clip(kind: .text, text: text, extra: extra, app: bundle, appName: name, date: Date())
        }
        return nil
    }

    /// Large pictures take a while to pack, so that happens in the background.
    private func readPicture(_ app: NSRunningApplication?) {
        guard board.availableType(from: [.fileURL, .string]) == nil else { return }
        let png = board.data(forType: .png)
        guard let raw = png ?? board.data(forType: .tiff) else { return }
        let bundle = app?.bundleIdentifier, name = app?.localizedName ?? "Unknown app", date = Date(), url = Self.pictures.appendingPathComponent(UUID().uuidString + ".png")
        Task {
            let size = await Task.detached(priority: .utility) { () -> String? in
                guard let data = png ?? NSBitmapImageRep(data: raw)?.representation(using: .png, properties: [:]), data.count < 40_000_000,
                      let source = CGImageSourceCreateWithData(data as CFData, nil), let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                      (try? data.write(to: url, options: .atomic)) != nil else { return nil }
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
                return "\(info[kCGImagePropertyPixelWidth] as? Int ?? 0) × \(info[kCGImagePropertyPixelHeight] as? Int ?? 0)"
            }.value
            if let size { remember(Clip(kind: .image, text: "Picture, \(size)", image: url.lastPathComponent, app: bundle, appName: name, date: date)) }
        }
    }

    private func save() {
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .seconds(0.6))
            if Task.isCancelled { return }
            let history = model.history
            Self.disk.async { Store.write(history, Self.file) }
        }
    }
    private static let disk = DispatchQueue(label: "joindow.clipboard", qos: .utility)
    func saveNow() { saving?.cancel(); let history = model.history; Self.disk.sync { Store.write(history, Self.file) } }

    /// Deletes pictures that nothing refers to any more. Only at the start, so Undo always works.
    private func tidy() {
        let used = Set(model.history.items.compactMap(\.image))
        for name in (try? FileManager.default.contentsOfDirectory(atPath: Self.pictures.path)) ?? [] where !used.contains(name) { try? FileManager.default.removeItem(at: Self.pictures.appendingPathComponent(name)) }
    }

    static func url(_ clip: Clip) -> URL? {
        if let name = clip.image { return pictures.appendingPathComponent(name) }
        if clip.kind == .files { return clip.text.split(separator: "\n").first.map { URL(fileURLWithPath: String($0)) } }
        return nil
    }

    // MARK: Using

    func toggle() {
        if panel.isOpen { return panel.dismiss() }
        look()
        trim()
        model.open(pastes: ClipSettings.yes(ClipSettings.pastes) && Self.canPaste)
        let p = NSEvent.mouseLocation
        panel.show(ClipView(model: model), near: CGRect(x: p.x + 134, y: p.y, width: 0, height: 0).insetBy(dx: -14, dy: 0), side: .below, key: true)
        panel.focusField()
    }

    /// Finder can't take text unless you're typing a name. Everything else is worth a try.
    private static var canPaste: Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        guard app.bundleIdentifier == "com.apple.finder" else { return true }
        guard let e = AX.value(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute), CFGetTypeID(e) == AXUIElementGetTypeID() else { return false }
        return [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(AX.value(e as! AXUIElement, kAXRoleAttribute) as? String ?? "")
    }

    /// Puts it on the clipboard again without remembering it twice.
    @discardableResult
    func put(_ clip: Clip) -> Bool {
        board.clearContents()
        let ok: Bool
        switch clip.kind {
        case .text:
            ok = board.setString(clip.text, forType: .string)
            if !ClipSettings.yes(ClipSettings.plain) { for (type, data) in clip.extra { board.setData(data, forType: .init(type)) } }
        case .image: ok = Self.url(clip).flatMap { try? Data(contentsOf: $0) }.map { board.setData($0, forType: .png) } ?? false
        case .files: ok = board.writeObjects(clip.text.split(separator: "\n").map { NSURL(fileURLWithPath: String($0)) })
        }
        count = board.changeCount
        return ok
    }

    private func use(_ clip: Clip) {
        // At once, because while it fades it would still have the keyboard, and ⌘V would go to its own search field.
        panel.finish()
        guard put(clip) else { return Toast.show("That isn’t there any more") }
        guard model.pastes else { return Toast.show(ClipSettings.yes(ClipSettings.pastes) ? "Copied. Press ⌘V to paste" : "Copied") }
        // The app you were in never stopped being the active one. It only needs a moment to get the keyboard back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            let source = CGEventSource(stateID: .combinedSessionState)
            for down in [true, false] {
                let key = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: down)
                key?.flags = .maskCommand
                key?.post(tap: .cghidEventTap)
            }
        }
    }
}

@MainActor
final class ClipModel: ObservableObject {
    @Published var history: ClipHistory
    @Published var query = "" { didSet { if query != oldValue { at = 0 } } }
    @Published var at = 0
    /// Goes up when the list should scroll to the chosen item.
    @Published var jump = 0
    private(set) var pastes = true
    var onPick: (Clip) -> Void = { _ in }, onSettings: () -> Void = {}
    /// A message, and the history to go back to. No message means there's nothing to say.
    var onChange: (String?, ClipHistory) -> Void = { _, _ in }
    private var lastPointer = CGPoint.zero

    init(_ history: ClipHistory) { self.history = history }
    var shown: [Clip] { history.find(query) }

    func open(pastes: Bool) { query = ""; at = 0; self.pastes = pastes; lastPointer = NSEvent.mouseLocation }

    /// Only when the pointer really moves, not when the list scrolls under it.
    func point(_ i: Int) {
        let p = NSEvent.mouseLocation
        if p != lastPointer { lastPointer = p; if at != i { at = i } }
    }

    func pin(_ clip: Clip) {
        let old = history
        history.togglePin(clip.id)
        at = shown.firstIndex { $0.id == clip.id } ?? 0
        onChange(nil, old)
    }
    func delete(_ clip: Clip) {
        let old = history
        history.remove(clip.id)
        at = max(0, min(at, shown.count - 1))
        onChange("Deleted", old)
    }
    func clear() {
        let old = history
        guard old.items.contains(where: { !$0.pinned }) else { return }
        history.clear()
        at = 0
        onChange(history.items.isEmpty ? "Cleared" : "Cleared. Pinned items stay", old)
    }

    func key(_ e: NSEvent) -> Bool {
        let list = shown
        switch e.keyCode {
        case 125, 126:
            if !list.isEmpty { at = (at + (e.keyCode == 125 ? 1 : list.count - 1)) % list.count; jump += 1 }
            return true
        case 36, 76:
            if list.indices.contains(at) { onPick(list[at]) }
            return true
        case 51 where e.modifierFlags.contains(.command):
            if list.indices.contains(at) { delete(list[at]) }
            return true
        default: return false
        }
    }
}

struct ClipView: View {
    @ObservedObject var model: ClipModel

    var body: some View {
        let list = model.shown
        VStack(spacing: 0) {
            TextField("Search what you copied", text: $model.query).textFieldStyle(.plain).font(.system(size: 14)).padding(.horizontal, 13).frame(height: 38)
                .well()
                .padding(.bottom, 8)
            if list.isEmpty {
                Text(Clipboard.blocked ? "macOS is keeping what you copy from Joindow. Allow it in System Settings, under Privacy & Security, Paste from Other Apps." : model.history.items.isEmpty ? "Things you copy appear here" : "Nothing found")
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).foregroundStyle(.primary.opacity(0.72)).padding(.horizontal, 16).frame(maxWidth: .infinity).frame(height: 96)
            } else {
                ScrollViewReader { scroll in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 0) { ForEach(Array(list.enumerated()), id: \.element.id) { i, clip in row(clip, i) } }.padding(.bottom, 12)
                    }
                    .frame(height: min(322, list.reduce(12) { $0 + ($1.kind == .text ? 48 : ClipPicture.has($1) ? 130 : 48) }))
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.955), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                    .onChange(of: model.jump) { if list.indices.contains(model.at) { scroll.scrollTo(list[model.at].id) } }
                }
            }
            HStack(spacing: 14) {
                Text("↑↓ Choose"); Text(model.pastes ? "↩ Paste" : "↩ Copy")
                Spacer()
                Button { model.onSettings() } label: { Image(systemName: "gearshape").font(.system(size: 13, weight: .medium)).foregroundStyle(.primary).frame(width: 26, height: 26).background(Color.well, in: Circle()).contentShape(Circle()) }
                    .buttonStyle(.plain).focusable(false).help("Clipboard settings").accessibilityLabel("Clipboard settings").padding(.trailing, -6)
                Button { model.clear() } label: { Text("Clear").font(.system(size: 12, weight: .medium)).foregroundStyle(.primary).padding(.horizontal, 12).frame(height: 26).background(Color.well, in: Capsule()).contentShape(Capsule()) }
                    .buttonStyle(.plain).focusable(false)
            }
            .font(.system(size: 12)).foregroundStyle(.primary.opacity(0.72)).padding(.leading, 9).padding(.trailing, 2).padding(.top, 9)
        }
        .padding(10)
        .frame(width: 348)
    }

    private func row(_ clip: Clip, _ i: Int) -> some View {
        let on = model.at == i, quiet = on ? AnyShapeStyle(.white.opacity(0.88)) : AnyShapeStyle(.primary.opacity(0.72))
        return HStack(spacing: 11) {
            Group {
                if let c = clip.colour { Circle().fill(Color(red: c.0, green: c.1, blue: c.2)).overlay { Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1.5) }.frame(width: 26, height: 26) }
                else if let icon = clip.app.flatMap(AppIcon.of) { Image(nsImage: icon).resizable().frame(width: 28, height: 28) }
                else { Image(systemName: "doc.on.clipboard").font(.system(size: 16)) }
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                if let picture = ClipPicture.of(clip) {
                    Color.clear.frame(height: 74).overlay { Image(nsImage: picture).resizable().scaledToFill() }.clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous)).padding(.vertical, 3)
                }
                Text(clip.title).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.tail)
                Text("\(clip.appName), \(Self.ago(clip.date))").font(.system(size: 12)).foregroundStyle(quiet).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) {
                small(clip.pinned ? "pin.fill" : "pin", clip.pinned ? "Unpin" : "Pin to the top") { model.pin(clip) }.opacity(on || clip.pinned ? 1 : 0)
                small("xmark", "Delete") { model.delete(clip) }.opacity(on ? 1 : 0)
            }
        }
        .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .padding(.horizontal, 8).padding(.vertical, 6).frame(minHeight: 48)
        .background { if on { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.joindowBlue) } }
        .contentShape(Rectangle())
        .onContinuousHover { if case .active = $0 { model.point(i) } }
        .onTapGesture { model.onPick(clip) }
        .accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .id(clip.id)
    }

    private func small(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).frame(width: 28, height: 28).contentShape(Rectangle()) }.buttonStyle(.plain).focusable(false).help(name).accessibilityLabel(name)
    }

    static func ago(_ date: Date) -> String {
        let s = Date().timeIntervalSince(date)
        if s < 60 { return "just now" }
        if s < 3600 { return "\(Int(s / 60)) min ago" }
        if Calendar.current.isDateInToday(date) { let h = Int(s / 3600); return h == 1 ? "1 hour ago" : "\(h) hours ago" }
        if Calendar.current.isDateInYesterday(date) { return "yesterday" }
        return date.formatted(.dateTime.day().month())
    }
}

/// Small pictures of copied images and image files, made once.
@MainActor
enum ClipPicture {
    private static let made = { let c = NSCache<NSString, NSImage>(); c.countLimit = 60; return c }()
    static func has(_ clip: Clip) -> Bool {
        if clip.kind == .image { return true }
        guard clip.kind == .files, !clip.text.contains("\n") else { return false }
        return UTType(filenameExtension: (clip.text as NSString).pathExtension)?.conforms(to: .image) == true
    }
    static func of(_ clip: Clip) -> NSImage? {
        guard has(clip), let url = Clipboard.url(clip) else { return nil }
        if let known = made.object(forKey: url.path as NSString) { return known }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 560, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        let image = NSImage(cgImage: small, size: .zero)
        made.setObject(image, forKey: url.path as NSString)
        return image
    }
}
