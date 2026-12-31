import AppKit
import JoindowCore

/// A group kept for later: which apps and windows, and how they were arranged.
struct SavedGroup: Codable, Identifiable {
    struct Member: Codable {
        let bundle: String, app: String, title: String
        /// The file or page the window showed, when its app says.
        let document: String?
    }
    var id: String { name }
    let name: String, tree: Tile, members: [Int: Member], width: Double, height: Double

    var apps: String {
        var seen: [String] = []
        for id in tree.windows { if let a = members[id]?.app, !seen.contains(a) { seen.append(a) } }
        return seen.joined(separator: ", ")
    }
    @MainActor var icons: [Int: NSImage] { members.compactMapValues { AppIcon.of($0.bundle) } }
}

@MainActor
enum AppIcon {
    private static var known: [String: NSImage] = [:]
    static func of(_ bundle: String) -> NSImage? {
        if let icon = known[bundle] { return icon }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        known[bundle] = icon
        return icon
    }
}

@MainActor
enum SavedGroups {
    private static let name = "groups.json"
    static var all: [SavedGroup] = Store.read([SavedGroup].self, name) ?? [] { didSet { Store.write(all, name) } }

    /// Saving under a name that's taken replaces the old one.
    static func save(_ group: SavedGroup) { if let i = all.firstIndex(where: { $0.name == group.name }) { all[i] = group } else { all.append(group) } }

    /// Finds each window again, opening apps that aren't running. Nil where that wasn't possible.
    static func find(_ group: SavedGroup, free: (Win) -> Bool) async -> [Int: Win] {
        var found: [Int: Win] = [:]
        func take(_ better: (Win, SavedGroup.Member) -> Bool) {
            for id in group.tree.windows where found[id] == nil {
                guard let m = group.members[id] else { continue }
                found[id] = windows(of: m.bundle).first { w in better(w, m) && free(w) && !found.values.contains { $0.same(w) } && Windows.canFit(w) }
            }
        }
        // The same window first, then one showing the same thing, then any window of that app.
        take { $0.title == $1.title && !$1.title.isEmpty }
        take { w, m in m.document != nil && document(w) == m.document }
        take { _, _ in true }
        let missing = group.tree.windows.filter { found[$0] == nil }
        for id in missing { if let m = group.members[id] { await open(m) } }
        let limit = Date().addingTimeInterval(12)
        while Date() < limit, group.tree.windows.contains(where: { found[$0] == nil && group.members[$0].map(installed) == true }) {
            try? await Task.sleep(for: .milliseconds(350))
            take { _, _ in true }
        }
        return found
    }

    private static func installed(_ m: SavedGroup.Member) -> Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: m.bundle) != nil }
    private static func windows(of bundle: String) -> [Win] { NSRunningApplication.runningApplications(withBundleIdentifier: bundle).flatMap { Windows.all(of: $0.processIdentifier) } }
    nonisolated static func document(_ w: Win) -> String? { AX.value(w.element, kAXDocumentAttribute) as? String }

    private static func open(_ m: SavedGroup.Member) async {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: m.bundle) else { return }
        let how = NSWorkspace.OpenConfiguration()
        // Only files and web pages; anything else could make an app do something unexpected.
        if let url = m.document.flatMap(URL.init(string:)), url.isFileURL ? FileManager.default.fileExists(atPath: url.path) : ["http", "https"].contains(url.scheme ?? ""),
           (try? await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: how)) != nil { return }
        _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: how)
    }
}
