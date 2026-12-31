import AppKit
import ApplicationServices
import ScreenCaptureKit

/// Small wrappers around the Accessibility API. Safe to call from any thread.
enum AX {
    static func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &out) == .success ? out : nil
    }

    /// Position on screen, counted from the top left.
    static func frame(_ e: AXUIElement) -> CGRect? {
        guard let p = value(e, kAXPositionAttribute), let s = value(e, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var box = CGRect.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &box.origin)
        AXValueGetValue(s as! AXValue, .cgSize, &box.size)
        return box
    }

    static func setFrame(_ e: AXUIElement, _ r: CGRect) {
        var origin = r.origin, size = r.size
        guard let p = AXValueCreate(.cgPoint, &origin), let s = AXValueCreate(.cgSize, &size) else { return }
        // Size first so the window fits where it's going, then again in case the old spot limited it.
        AXUIElementSetAttributeValue(e, kAXSizeAttribute as CFString, s)
        AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, p)
        AXUIElementSetAttributeValue(e, kAXSizeAttribute as CFString, s)
    }

    static func setOrigin(_ e: AXUIElement, _ p: CGPoint) {
        var p = p
        if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, v) }
    }

    static func canSet(_ e: AXUIElement, _ name: String) -> Bool {
        var yes = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(e, name as CFString, &yes) == .success && yes.boolValue
    }

    static func gone(_ e: AXUIElement) -> Bool {
        var out: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(e, kAXRoleAttribute as CFString, &out)
        return error == .invalidUIElement
    }
}

/// Another app's window.
struct Win {
    let element: AXUIElement, pid: pid_t
    var frame: CGRect, title: String, minimized: Bool

    var app: NSRunningApplication? { NSRunningApplication(processIdentifier: pid) }
    var name: String { title.isEmpty ? app?.localizedName ?? "Window" : title }
    func same(_ other: Win) -> Bool { CFEqual(element, other.element) }

    func bringForward() {
        if minimized { AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        app?.activate()
    }
}

enum Windows {
    struct Visible: Equatable { let number: Int, pid: pid_t, frame: CGRect }
    /// What's on screen at one moment, front to back. Asking for it is most of the work Joindow does, so ask once and share it.
    struct Snapshot: Equatable {
        /// Ordinary windows, without Joindow's own.
        var windows: [Visible] = []
        /// Every ordinary window's number, including Joindow's.
        var order: [Int] = []
        /// Mission Control, all windows of an app or the desktop is showing. Until it's gone, windows only look moved, smaller or missing.
        var overview = false
    }

    /// Needs no extra permission.
    static func snapshot() -> Snapshot {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let me = getpid()
        var out = Snapshot()
        for w in list {
            let layer = w[kCGWindowLayer as String] as? Int
            // macOS lays a sheet of its own over the screen for these. The Dock did it until macOS had a window manager.
            if layer == 18 || layer == 19, let owner = w[kCGWindowOwnerName as String] as? String, owner == "WindowManager" || owner == "Dock" { out.overview = true }
            guard layer == 0 else { continue }
            guard let number = w[kCGWindowNumber as String] as? Int else { continue }
            out.order.append(number)
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = w[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width > 60, frame.height > 60 else { continue }
            out.windows.append(Visible(number: number, pid: pid, frame: frame))
        }
        return out
    }
    static func visible() -> [Visible] { snapshot().windows }
    static func order() -> [Int] { snapshot().order }

    static func all(of pid: pid_t) -> [Win] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.6)
        return (AX.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []).compactMap { e in
            AXUIElementSetMessagingTimeout(e, 0.4)
            guard AX.value(e, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole, let frame = AX.frame(e) else { return nil }
            return Win(element: e, pid: pid, frame: frame, title: AX.value(e, kAXTitleAttribute) as? String ?? "", minimized: AX.value(e, kAXMinimizedAttribute) as? Bool ?? false)
        }
    }

    static func match(_ v: Visible) -> Win? {
        all(of: v.pid).first { $0.pid == v.pid && !$0.minimized && close($0.frame, v.frame) }
    }

    /// Like `match`, for a window that's being dragged: it may have moved on since, so go by size and take the nearest.
    static func matchMoving(_ v: Visible) -> Win? {
        func far(_ w: Win) -> CGFloat { hypot(w.frame.minX - v.frame.minX, w.frame.minY - v.frame.minY) }
        return all(of: v.pid).filter { !$0.minimized && abs($0.frame.width - v.frame.width) <= 4 && abs($0.frame.height - v.frame.height) <= 4 }.min { far($0) < far($1) }
    }

    static func canFit(_ w: Win) -> Bool {
        AX.canSet(w.element, kAXSizeAttribute) && AX.canSet(w.element, kAXPositionAttribute) && (AX.value(w.element, "AXFullScreen") as? Bool) != true
    }

    static func close(_ a: CGRect, _ b: CGRect, _ slack: CGFloat = 4) -> Bool {
        abs(a.minX - b.minX) <= slack && abs(a.minY - b.minY) <= slack && abs(a.width - b.width) <= slack && abs(a.height - b.height) <= slack
    }

    /// Still pictures of windows. Only used if Screen Recording is already allowed.
    static func pictures(of wins: [Win], width: CGFloat = 300) async -> [Int: NSImage] {
        guard CGPreflightScreenCaptureAccess(), let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return [:] }
        var out: [Int: NSImage] = [:]
        for (i, w) in wins.enumerated() where !w.minimized {
            let mine = content.windows.filter { $0.owningApplication?.processID == w.pid && close($0.frame, w.frame) }
            guard let window = mine.first(where: { $0.title == w.title }) ?? mine.first else { continue }
            let config = SCStreamConfiguration(), scale = min(1, width / max(w.frame.width, 1))
            config.width = Int(w.frame.width * scale * 2)
            config.height = Int(w.frame.height * scale * 2)
            config.showsCursor = false
            if let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config) {
                out[i] = NSImage(cgImage: image, size: .zero)
            }
        }
        return out
    }
}

/// Converts between Accessibility (from the top left) and AppKit (from the bottom left).
@MainActor
enum Screen {
    private static var height: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }
    static func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: height - r.maxY, width: r.width, height: r.height) }
    static var pointer: CGPoint { let p = NSEvent.mouseLocation; return CGPoint(x: p.x, y: height - p.y) }

    /// The usable part of the screen holding this point, from the top left.
    static func area(at p: CGPoint) -> CGRect {
        let screen = NSScreen.screens.first { flip($0.frame).contains(p) } ?? NSScreen.main ?? NSScreen.screens[0]
        return flip(screen.visibleFrame)
    }
}

extension NSEvent {
    /// Where the pointer was when this happened, from the bottom left. By the time we hear of a click, a fast pointer has already moved on.
    @MainActor var place: CGPoint { cgEvent.map { Screen.flip(CGRect(origin: $0.location, size: .zero)).origin } ?? NSEvent.mouseLocation }
}
