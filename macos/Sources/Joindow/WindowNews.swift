import AppKit
import ApplicationServices

/// Hears from apps when one of their windows moves, changes size or comes forward, so Joindow doesn't have to keep looking.
@MainActor
final class WindowNews {
    private var observers: [pid_t: AXObserver] = [:]
    /// Adding one waits for the app to answer.
    private let queue = DispatchQueue(label: "joindow.news", qos: .utility, attributes: .concurrent)
    /// True when another window came forward, which is worth looking at right away.
    var onNews: (Bool) -> Void = { _ in }

    /// Only the apps of these windows, and no others.
    func follow(_ wins: [Win]) {
        let pids = Set(wins.map(\.pid))
        for (pid, observer) in observers where !pids.contains(pid) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            observers[pid] = nil
        }
        let me = Unmanaged.passUnretained(self).toOpaque()
        for pid in pids where observers[pid] == nil {
            var made: AXObserver?
            let hear: AXObserverCallback = { _, _, name, me in
                guard let me else { return }
                let forward = name as String == kAXFocusedWindowChangedNotification
                MainActor.assumeIsolated { Unmanaged<WindowNews>.fromOpaque(me).takeUnretainedValue().onNews(forward) }
            }
            guard AXObserverCreate(pid, hear, &made) == .success, let observer = made else { continue }
            observers[pid] = observer
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            queue.async {
                let app = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(app, 1)
                for name in [kAXWindowMovedNotification, kAXWindowResizedNotification, kAXFocusedWindowChangedNotification, kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification, kAXWindowCreatedNotification] {
                    AXObserverAddNotification(observer, app, name as CFString, me)
                }
            }
        }
    }
}
