import AppKit
import ApplicationServices
import JoindowCore

/// Finds the Finder file under the pointer through the Accessibility API.
@MainActor
enum Pointer {
    static var allowed: Bool { AXIsProcessTrusted() }

    /// What System Settings calls this permission. Apple has renamed it twice.
    static var permissionName: String {
        if #available(macOS 27.3, *) { "System & App Protection Override" }
        else if #available(macOS 27, *) { "Device Control and Data Access" }
        else { "Accessibility" }
    }

    /// macOS ties a permission to an app's signature. After a version signed in another way, the old switch in System Settings
    /// still looks on but counts for nothing, and turning it off and on doesn't help. So take it out once, and macOS makes a new one.
    static func forgetOldPermission(always: Bool = false) {
        guard !allowed, let id = Bundle.main.bundleIdentifier else { return }
        let key = "askedAs", mine = signature
        guard always || UserDefaults.standard.string(forKey: key) != mine else { return }
        UserDefaults.standard.set(mine, forKey: key)
        for service in ["Accessibility"] + (CGPreflightScreenCaptureAccess() ? [] : ["ScreenCapture"]) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            p.arguments = ["reset", service, id]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            if (try? p.run()) != nil { p.waitUntilExit() }
        }
    }
    /// The same question, asked by a fresh copy of Joindow.
    nonisolated static func allowedForNew() async -> Bool {
        await withCheckedContinuation { c in
            let p = Process()
            p.executableURL = Bundle.main.executableURL
            p.arguments = ["--allowed"]
            p.terminationHandler = { c.resume(returning: $0.terminationStatus == 0) }
            do { try p.run() } catch { p.terminationHandler = nil; c.resume(returning: false) }
        }
    }
    /// What macOS recognises this app by.
    private static var signature: String {
        var me: SecCode?, still: SecStaticCode?, rule: SecRequirement?, text: CFString?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &still) == errSecSuccess, let still,
              SecCodeCopyDesignatedRequirement(still, [], &rule) == errSecSuccess, let rule, SecRequirementCopyString(rule, [], &text) == errSecSuccess else { return "unknown" }
        return text as String? ?? "unknown"
    }

    static func askForPermission() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    /// What the last lookup saw: roles and results only, never file names.
    /// Saved to Joindow-lookup.txt in the temporary folder to help fix Finder layouts Joindow doesn't know.
    private static var trace: [String] = []

    static func file(at spot: CGPoint? = nil) -> Result<(url: URL, frame: CGRect), EditError> {
        trace = ["macOS " + ProcessInfo.processInfo.operatingSystemVersionString]
        // Top-left origin, as Accessibility expects.
        let result = find(spot ?? CGEvent(source: nil)?.location ?? .zero)
        if case .failure(let e) = result { trace.append("result: " + (e.errorDescription ?? "")) } else { trace.append("result: found") }
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("Joindow-lookup.txt")
        try? trace.joined(separator: "\n").write(to: log, atomically: true, encoding: .utf8)
        return result
    }

    /// For development: `open -n Joindow.app --args --lookup "x,y x,y"` writes what's at each point to Joindow-lookup-test.txt.
    static func test(_ points: String) {
        var out = ["allowed: \(allowed)"]
        for spot in points.split(separator: " ") {
            let xy = spot.split(separator: ",").compactMap { Double($0) }
            guard allowed, xy.count == 2 else { continue }
            switch file(at: CGPoint(x: xy[0], y: xy[1])) {
            case .success(let hit): out.append("\(spot) FOUND \(hit.url.lastPathComponent)")
            case .failure: out += ["\(spot) MISSED"] + trace.map { "    " + $0 }
            }
        }
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("Joindow-lookup-test.txt")
        try? out.joined(separator: "\n").write(to: log, atomically: true, encoding: .utf8)
    }

    private static func find(_ point: CGPoint) -> Result<(url: URL, frame: CGRect), EditError> {
        let miss = EditError("Point at a file in Finder")
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { return .failure(miss) }

        var start = hit(AXUIElementCreateSystemWide(), point, "system")
        if let e = start {
            var pid: pid_t = 0
            AXUIElementGetPid(e, &pid)
            let owner = NSRunningApplication(processIdentifier: pid)
            trace.append("owner: \(owner?.bundleIdentifier ?? "unknown"), policy \(owner?.activationPolicy.rawValue ?? -1)")
            if pid != finder.processIdentifier {
                // A normal app's window is in the way. Background helpers can sit invisibly over the desktop, so look past those.
                if owner?.activationPolicy == .regular { return .failure(miss) }
                start = nil
            }
        }
        let app = AXUIElementCreateApplication(finder.processIdentifier)
        guard let start = start ?? hit(app, point, "finder") else { return .failure(miss) }

        // The pointer may be on the icon, its name or its row, so look at each one going up,
        // until the list or window, whose URL is the folder rather than the file.
        var names: [String] = [], container = start, folder: URL?
        var element: AXUIElement? = start
        var searching = true
        for _ in 0..<16 {
            guard let e = element else { break }
            let role = role(e)
            trace.append("up: " + describe(e))
            if role == "AXWindow" {
                folder = url(e) ?? (value(e, kAXDocumentAttribute) as? String).flatMap(URL.init(string:))
                break
            }
            if role == "AXApplication" { break }
            if searching {
                if containers.contains(role) { searching = false }
                else if let url = url(e) ?? (["AXRow", "AXCell"].contains(role) ? inside(e, depth: 3) : nil) { return .success((url, frame(e) ?? around(point))) }
                else { names += labels(e) }
                container = e
            }
            element = value(e, kAXParentAttribute).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
        }
        // Finder sometimes reports only the area around the file, so look down from there too.
        var budget = 1500
        if let found = down(container, point, 0, &names, &budget) { return .success((found.0, frame(found.1) ?? around(point))) }

        // Last resort: match the name on screen with a file in that folder.
        let place = folder ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        trace.append("names: \(names.count), window folder: \(folder != nil)")
        if let place, let url = match(names, in: place) { return .success((url, around(point))) }
        return .failure(miss)
    }

    private static let containers: Set<String> = ["AXScrollArea", "AXOutline", "AXTable", "AXBrowser", "AXList", "AXGrid", "AXSplitGroup"]

    private static func hit(_ root: AXUIElement, _ p: CGPoint, _ label: String) -> AXUIElement? {
        AXUIElementSetMessagingTimeout(root, 1.5)
        var found: AXUIElement?
        let error = AXUIElementCopyElementAtPosition(root, Float(p.x), Float(p.y), &found)
        trace.append("hit \(label): error \(error.rawValue)")
        return error == .success ? found : nil
    }

    private static func down(_ e: AXUIElement, _ p: CGPoint, _ depth: Int, _ names: inout [String], _ budget: inout Int) -> (URL, AXUIElement)? {
        guard depth < 8, let children = value(e, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        for child in children {
            budget -= 1
            if budget < 0 { return nil }
            guard let box = box(child), box.contains(p) else { continue }
            trace.append("down \(depth): " + describe(child))
            if let hit = down(child, p, depth + 1, &names, &budget) { return hit }
            if !containers.contains(role(child)) {
                if let url = url(child) ?? inside(child, depth: 3) { return (url, child) }
                names += labels(child)
            }
        }
        return nil
    }

    private static func match(_ names: [String], in folder: URL) -> URL? {
        let fm = FileManager.default
        for name in names where !name.contains("/") {
            let url = folder.appendingPathComponent(name)
            if fm.fileExists(atPath: url.path) { return url }
        }
        // Finder may hide the extension, so compare names as they're displayed. Two matches would be a guess.
        let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for name in names {
            let same = files.filter { fm.displayName(atPath: $0.path) == name || $0.deletingPathExtension().lastPathComponent == name }
            if same.count == 1 { return same[0] }
        }
        return nil
    }

    private static func role(_ e: AXUIElement) -> String { value(e, kAXRoleAttribute) as? String ?? "?" }

    private static func labels(_ e: AXUIElement) -> [String] {
        ["AXFilename", kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute].compactMap { value(e, $0) as? String }.filter { !$0.isEmpty }
    }

    private static func describe(_ e: AXUIElement) -> String {
        var list: CFArray?
        AXUIElementCopyAttributeNames(e, &list)
        let useful = ["AXURL", "AXFilename", "AXDocument", "AXTitle", "AXValue", "AXDescription", "AXChildren"]
        let has = (list as? [String] ?? []).filter(useful.contains).map { $0 + (value(e, $0) == nil ? "(empty)" : "") }
        return "\(role(e)) \(value(e, kAXSubroleAttribute) as? String ?? "") \(has.joined(separator: " "))"
    }

    private static func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? { AX.value(e, name) }

    private static func url(_ e: AXUIElement) -> URL? {
        guard let raw = value(e, kAXURLAttribute) else { return nil }
        let url = (raw as? URL) ?? (raw as? String).flatMap(URL.init(string:))
        guard let url, url.isFileURL else { return nil }
        return (url as NSURL).filePathURL ?? url
    }

    private static func inside(_ e: AXUIElement, depth: Int) -> URL? {
        guard depth > 0, let children = value(e, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        for child in children { if let hit = url(child) ?? inside(child, depth: depth - 1) { return hit } }
        return nil
    }

    private static func around(_ p: CGPoint) -> CGRect { CGRect(origin: flip(p), size: .zero).insetBy(dx: -8, dy: -8) }

    private static func box(_ e: AXUIElement) -> CGRect? { AX.frame(e) }

    /// The same for AppKit, counted from the bottom left.
    private static func frame(_ e: AXUIElement) -> CGRect? {
        // A row can be as wide as the window, so then the panel opens beside the pointer instead.
        guard let box = box(e), box.width <= 240 else { return nil }
        return CGRect(origin: flip(CGPoint(x: box.minX, y: box.maxY)), size: box.size)
    }

    /// Accessibility counts from the top of the main screen, AppKit from the bottom.
    private static func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y) }
}
