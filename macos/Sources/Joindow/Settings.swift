import AppKit
import JoindowCore
import ServiceManagement
import SwiftUI

/// Joindow's settings, laid out like System Settings: pages on the left, the chosen one on the right.
@MainActor
final class Settings: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private weak var clipboard: Clipboard?
    private var model: SettingsModel?
    var onAllow: () -> Void = {}, onFile: () -> Void = {}, onWelcome: () -> Void = {}

    func show(clipboard: Clipboard?, page: SettingsModel.Page) {
        self.clipboard = clipboard
        if window == nil {
            let model = SettingsModel()
            model.onAllow = { [weak self] in self?.onAllow() }
            model.onFile = { [weak self] in self?.onFile() }
            model.onWelcome = { [weak self] in self?.onWelcome() }
            self.model = model
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 700, height: 740), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
            let host = NSHostingController(rootView: SettingsView(model: model))
            host.sizingOptions = []
            w.contentViewController = host
            w.title = "Joindow Settings"
            w.setContentSize(NSSize(width: 700, height: min(740, (NSScreen.main ?? NSScreen.screens[0]).visibleFrame.height - 40)))
            w.contentMinSize = NSSize(width: 700, height: 420)
            w.contentMaxSize = NSSize(width: 700, height: 1000)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.titlebarAppearsTransparent = true
            NotificationCenter.default.addObserver(forName: Look.changed, object: nil, queue: .main) { [weak w] _ in MainActor.assumeIsolated { w?.appearance = Look.current.appearance } }
            window = w
            w.center()
        }
        window?.appearance = Look.current.appearance
        model?.page = page
        model?.clips.clipboard = clipboard
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(nil)   // no ring around anything until Tab is pressed
    }
    private func refresh() { model?.refresh(); model?.clips.refresh() }

    /// Coming back from System Settings, a permission may have changed.
    func windowDidBecomeKey(_ notification: Notification) { refresh() }
    /// Lower limits only take effect now, so trying one out doesn't lose anything.
    func windowWillClose(_ notification: Notification) { clipboard?.trim(); model?.shortcuts.stop() }
    /// Keys pressed elsewhere aren't meant for a shortcut here.
    func windowDidResignKey(_ notification: Notification) { model?.shortcuts.stop() }
    /// For tests.
    var shortcuts: ShortcutsModel? { model?.shortcuts }
}

@MainActor
final class SettingsModel: ObservableObject {
    enum Page: String, CaseIterable, Identifiable {
        case general = "General", windows = "Windows", clipboard = "Clipboard", shortcuts = "Shortcuts"
        var id: Self { self }
        var symbol: String { switch self { case .general: "gearshape.fill"; case .windows: "rectangle.split.2x1.fill"; case .clipboard: "doc.on.clipboard.fill"; case .shortcuts: "keyboard.fill" } }
        var color: Color { switch self { case .general: Color(white: 0.52); case .windows: .joindowBlue; case .clipboard: .orange; case .shortcuts: .indigo } }
        var about: String {
            switch self {
            case .general: "How Joindow looks, and what macOS lets it do."
            case .windows: "Join windows so they move, resize and minimise as one."
            case .clipboard:
                if case let t = Shortcuts.Command.clipboard.trigger, t != .none { "Find what you copied earlier. Press \(t.spoken) to see it." } else { "Find what you copied earlier. Choose keys for it under Shortcuts." }
            case .shortcuts: "The keys that start things. Click one to change it."
            }
        }
    }
    @Published var page: Page? = .general
    @Published var moves = false
    @Published var records = false
    @Published var login = false
    let clips = ClipSettingsModel(nil), shortcuts = ShortcutsModel()
    var onAllow: () -> Void = {}, onFile: () -> Void = {}, onWelcome: () -> Void = {}
    func refresh() { moves = Pointer.allowed; records = CGPreflightScreenCaptureAccess(); login = SMAppService.mainApp.status == .enabled; shortcuts.refresh() }
    func openAtLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { Toast.show("macOS didn’t allow it: \(error.localizedDescription)") }
        // macOS may want you to agree there first.
        if on, SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        login = SMAppService.mainApp.status == .enabled
    }
    func record() {
        CGRequestScreenCaptureAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
}

private struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(selection: $model.page) {
                HStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Joindow").font(.system(size: 14, weight: .semibold))
                        Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
                ForEach(SettingsModel.Page.allCases) { page in
                    HStack(spacing: 8) { Tile(page: page, size: 22); Text(page.rawValue) }.padding(.vertical, 2).tag(page)
                }
            }
            .toolbar(removing: .sidebarToggle)
            .frame(minWidth: 196)
            .navigationSplitViewColumnWidth(min: 196, ideal: 196, max: 220)
        } detail: {
            Form {
                let page = model.page ?? .general
                Section {
                    VStack(spacing: 6) {
                        Tile(page: page, size: 46)
                        Text(page.rawValue).font(.system(size: 20, weight: .bold)).padding(.top, 4)
                        Text(page.about).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
                switch page {
                case .general: GeneralSettings(model: model)
                case .windows: WindowSettings(login: model.login)
                case .clipboard: ClipSettingsView(model: model.clips)
                case .shortcuts: ShortcutSettings(model: model.shortcuts)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("")
        }
    }
}

/// A page's coloured icon.
private struct Tile: View {
    let page: SettingsModel.Page, size: CGFloat
    var body: some View {
        Image(systemName: page.symbol).font(.system(size: size * 0.5, weight: .medium)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(page.color.gradient, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
    }
}

private struct GeneralSettings: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var updates = Updates.shared
    @AppStorage("look") private var look = Look.glass.rawValue
    @AppStorage(Updates.setting) private var checks = true
    @AppStorage(Updates.alone) private var alone = false
    private var mine: String { updates.mine?.description ?? "unknown" }

    var body: some View {
        Section("Look") {
            HStack(spacing: 18) {
                ForEach(Look.allCases, id: \.rawValue) { l in
                    Button { look = l.rawValue; NotificationCenter.default.post(name: Look.changed, object: nil) } label: {
                        VStack(spacing: 7) {
                            LookPicture(look: l).padding(3)
                                .overlay { RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(look == l.rawValue ? Color.joindowBlue : .clear, lineWidth: 3) }
                            Text(l.rawValue).fontWeight(look == l.rawValue ? .semibold : .regular)
                        }
                        .contentShape(Rectangle())
                        .contentShape(.focusEffect, RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(look == l.rawValue ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        Section { Toggle("Open at login", isOn: Binding(get: { model.login }, set: { model.openAtLogin($0) })) }
        Section("Updates") {
            Toggle(isOn: $checks) { Text("Check for updates"); Text("Once a day, Joindow asks GitHub for the newest version. It sends nothing about you.") }
            Toggle(isOn: $alone) { Text("Install updates automatically"); Text("When you have no group open. Otherwise Joindow asks you first.") }.disabled(!checks)
            LabeledContent {
                switch updates.state {
                case .looking: ProgressView().controlSize(.small)
                case .found where updates.installing: ProgressView().controlSize(.small)
                case .found: HStack { Button("What’s New") { updates.open() }; Button("Update Now") { updates.install() }.buttonStyle(.borderedProminent) }
                default: Button("Check Now") { updates.check() }
                }
            } label: {
                switch updates.state {
                case .idle: Text("Version \(mine)")
                case .looking: Text("Checking…")
                case .newest: Text("Version \(mine)"); Text("You have the newest one")
                case .found(let v): Text(updates.installing ? "Updating to \(v.description)…" : "Joindow \(v.description) is out"); Text(updates.problem ?? "You have \(mine)")
                case .failed: Text("Couldn’t check"); Text("GitHub didn’t answer. Try again in a while.")
                }
            }
        }
        Section("Permissions") {
            Permission(title: "Accessibility", about: "Moves your windows and notices your shortcuts", allowed: model.moves, action: model.onAllow)
            Permission(title: "Screen Recording", about: "Shows pictures of your windows. You can do without it.", allowed: model.records, action: model.record)
        }
        Section {
            LabeledContent { Button("Choose File…") { model.onFile() } } label: { Text("Edit a file"); Text(Shortcuts.Command.edit.trigger == .none ? "A photo, video or PDF" : "Or press \(Shortcuts.Command.edit.trigger.spoken) on a photo, video or PDF in Finder") }
            LabeledContent { Button("Show…") { model.onWelcome() } } label: { Text("How Joindow works"); Text("The welcome window, with two windows to practise on") }
            LabeledContent { Button("Quit") { NSApp.terminate(nil) } } label: { Text("Quit Joindow"); Text("Your windows stay open") }
        }
    }
}

private struct Permission: View {
    let title: String, about: String, allowed: Bool, action: () -> Void
    var body: some View {
        LabeledContent {
            if allowed { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } else { Button("Allow…", action: action) }
        } label: { Text(title); Text(about) }
    }
}

/// Two joined windows on a small desktop, drawn in one of the looks.
private struct LookPicture: View {
    let look: Look
    var body: some View {
        let glass: Color = switch look { case .glass: .white.opacity(0.34); case .graphite: Color(white: 0.13).opacity(0.82); case .light: Color(white: 0.97).opacity(0.9) }
        ZStack {
            LinearGradient(colors: [Color(red: 0.28, green: 0.55, blue: 1), Color(red: 0.55, green: 0.42, blue: 0.95), Color(red: 1, green: 0.55, blue: 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: 3) { pane(0.62); pane(0.8) }
                .padding(4)
                .background(glass, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(look == .graphite ? 0.28 : 0.85), lineWidth: 0.8) }
                .frame(width: 78, height: 46)
        }
        .frame(width: 112, height: 70)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
    private func pane(_ width: CGFloat) -> some View {
        let dark = look == .graphite
        return RoundedRectangle(cornerRadius: 4, style: .continuous).fill(dark ? Color(white: 0.2) : .white)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 3) { ForEach(0..<3, id: \.self) { i in Capsule().fill(dark ? .white.opacity(0.3) : .black.opacity(0.16)).frame(width: 22 * width * (i == 2 ? 0.6 : 1), height: 2.5) } }.padding(6)
            }
    }
}

private struct WindowSettings: View {
    @AppStorage("fitWindows") private var join = true
    @AppStorage("dockWindows") private var dock = true
    @AppStorage(OpenGroups.setting) private var returns = true
    let login: Bool

    var body: some View {
        let key = HoldKey.join.name
        Section {
            Toggle(isOn: $join) { Text("Join windows"); Text("Hold \(key) and drag one window beside another") }
            Toggle(isOn: $returns) { Text("Bring groups back"); Text(login ? "After Joindow or your Mac restarts" : "After Joindow restarts. For your Mac too, turn on Open at login under General.") }
        }
        Section {
            Toggle(isOn: $dock) { Text("Show an app’s windows from the Dock"); Text("Hold \(HoldKey.dock.name) and point at the app") }
        }
        Section("With a group") {
            Hint(what: "Minimise, fill, layout, save, separate", how: "Point at its top")
            Hint(what: "Resize the windows inside", how: "Drag the gap")
            Hint(what: "Swap two windows", how: "\(key) and drag onto the other")
            Hint(what: "Take one out", how: "\(key) and drag it outside")
        }
    }
}
private struct Hint: View {
    let what: String, how: String
    var body: some View { LabeledContent(what, value: how) }
}

@MainActor
final class ClipSettingsModel: ObservableObject {
    struct App: Identifiable { let id: String, name: String, icon: NSImage? }
    @Published var ignored: [App] = []
    @Published var saved = ""
    weak var clipboard: Clipboard?
    init(_ clipboard: Clipboard?) { self.clipboard = clipboard; refresh() }

    func refresh() {
        ignored = ClipSettings.ignoredApps.map(Self.app)
        guard let clipboard else { return }
        let n = clipboard.model.history.items.count
        saved = n == 0 ? "Nothing" : "\(n) \(n == 1 ? "item" : "items"), \(ByteCountFormatter.string(fromByteCount: Int64(clipboard.size), countStyle: .file))"
    }
    private static func app(_ id: String) -> App {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        return App(id: id, name: url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id, icon: AppIcon.of(id))
    }
    /// Open apps that aren't on the list yet.
    var running: [App] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier).filter { !ClipSettings.ignoredApps.contains($0) }.map(Self.app).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    func add(_ id: String) { if !ClipSettings.ignoredApps.contains(id) { ClipSettings.ignoredApps.append(id) }; refresh() }
    func remove(_ id: String) { ClipSettings.ignoredApps.removeAll { $0 == id }; refresh() }
    func choose() {
        let open = NSOpenPanel()
        open.allowedContentTypes = [.application]
        open.directoryURL = URL(fileURLWithPath: "/Applications")
        open.prompt = "Add"
        if open.runModal() == .OK, let id = open.url.flatMap(Bundle.init(url:))?.bundleIdentifier { add(id) }
    }
    func clear() { clipboard?.model.clear(); refresh() }
}

struct ClipSettingsView: View {
    @ObservedObject var model: ClipSettingsModel
    @AppStorage(ClipSettings.on) private var on = true
    @AppStorage(ClipSettings.pictures) private var pictures = true
    @AppStorage(ClipSettings.files) private var files = true
    @AppStorage(ClipSettings.limit) private var limit = ClipHistory.limit
    @AppStorage(ClipSettings.days) private var days = 0
    @AppStorage(ClipSettings.pastes) private var pastes = true
    @AppStorage(ClipSettings.plain) private var plain = false

    var body: some View {
        Group {
            Section {
                Toggle(isOn: $on) { Text("Remember what I copy"); Text("It stays on this Mac. Passwords from password managers are never kept.") }
                if Clipboard.blocked { Text("macOS is keeping what you copy from Joindow. Allow it in System Settings, under Privacy & Security, Paste from Other Apps.").foregroundStyle(.orange) }
            }
            Group {
                Section {
                    Toggle("Pictures", isOn: $pictures)
                    Toggle("Files", isOn: $files)
                    Picker("Keep up to", selection: $limit) { ForEach([50, 100, 200, 500], id: \.self) { Text("\($0) items").tag($0) } }
                    Picker("Forget after", selection: $days) { Text("A day").tag(1); Text("A week").tag(7); Text("A month").tag(30); Text("Never").tag(0) }
                } footer: { Text("Pinned items always stay.").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
                Section {
                    Picker("When I choose an item", selection: $pastes) { Text("Paste it").tag(true); Text("Only copy it").tag(false) }
                    Toggle(isOn: $plain) { Text("Remove formatting"); Text("Pastes text without its fonts, colours and links") }
                }
                Section("Never remember from") {
                    ForEach(model.ignored) { app in
                        HStack {
                            if let icon = app.icon { Image(nsImage: icon).resizable().frame(width: 20, height: 20) }
                            Text(app.name)
                            Spacer()
                            Button { model.remove(app.id) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).help("Remove").accessibilityLabel("Remove \(app.name)")
                        }
                    }
                    Menu("Add an App") {
                        ForEach(model.running) { app in Button(app.name) { model.add(app.id) } }
                        Divider()
                        Button("Other…") { model.choose() }
                    }
                    .fixedSize()
                }
            }
            .disabled(!on)
            Section {
                LabeledContent("Saved now", value: model.saved)
                Button("Clear History") { model.clear() }.disabled(model.saved == "Nothing")
            }
        }
    }
}
