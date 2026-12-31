import AppKit
import JoindowCore
import ScreenCaptureKit
import SwiftUI

/// For development: `open -n Joindow.app --args --card-test <pid> <folder>` opens each card over one app's windows and
/// saves pictures of only that app and Joindow. The folder needs a Photo.heic.
@MainActor
func cardTest(_ pid: pid_t, _ folder: URL) async {
    var log = ["screen recording: \(CGPreflightScreenCaptureAccess())"]
    do { log.append("capture works: \(try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true).windows.count) windows") }
    catch { log.append("capture refused: \((error as NSError).domain) \((error as NSError).code) \(error.localizedDescription)") }
    log.append("after asking: \(CGPreflightScreenCaptureAccess())")
    let panel = CardPanel(), backdrop = TestBackdrop()
    backdrop.orderFrontRegardless()
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func shoot(_ name: String) async {
        if !CGPreflightScreenCaptureAccess() {
            // Without permission, cards can still draw themselves, but glass comes out clear. Add `-look Graphite` to see them.
            for (i, w) in NSApp.windows.filter({ $0.isVisible && $0.frame.width > 100 }).enumerated() {
                guard let view = w.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name)-\(i).png"))
            }
            return
        }
        await testPicture(name, pid, folder, around: panel.isOpen ? panel.cardFrame.insetBy(dx: -60, dy: -60) : nil)
    }
    let wins = Windows.all(of: pid)
    guard let app = NSRunningApplication(processIdentifier: pid), let first = wins.first else { return }
    let screen = testScreen.frame
    for (i, w) in wins.enumerated() { AX.setFrame(w.element, there(CGFloat(300 + 60 * i), CGFloat(298 + 50 * i), 500, 382)) }
    func note(_ name: String) { log.append("\(name): open \(panel.isOpen), card \(panel.cardFrame), on screen \(screen.contains(panel.cardFrame))") }

    let model = DockModel(app: app, wins: wins)
    await model.takePictures()
    model.hover = 1
    panel.show(DockView(model: model), near: CGRect(x: screen.midX - 30, y: 10, width: 60, height: 60), side: .dock, key: false)
    await wait(0.12); await shoot("dock-opening")
    await wait(0.9); note("dock"); await shoot("dock")
    panel.dismiss(); await wait(0.5)
    log.append("closed: \(!panel.isVisible)")

    // Everything else has a card too.
    let tree = JoindowCore.Layout.all(for: [0, 1, 2], in: CGSize(width: 900, height: 600)), icon = app.icon ?? NSImage(), icons = [0: icon, 1: icon, 2: icon]
    let controls = ControlsPanel()
    controls.show(over: Screen.flip(CGRect(x: screen.midX - 300, y: screen.midY - 200, width: 600, height: 400)), in: Screen.area(at: CGPoint(x: screen.midX, y: screen.midY)), filled: false)
    let layouts = LayoutModel(tree, now: tree[0].tree, icons: icons)
    layouts.hover = "Columns"
    await wait(0.3)
    panel.show(LayoutCard(model: layouts), near: controls.box(of: .layout), side: .below, key: false)
    controls.mark(.layout)
    await wait(0.9); note("layout"); await shoot("layout")
    panel.show(SaveCard(model: SaveModel("Notes and Music")), near: controls.box(of: .save), side: .below, key: true)
    panel.focusField()
    await wait(0.9); note("save"); await shoot("save")
    log.append("typing goes to the name: \(panel.firstResponder is NSTextView)")
    controls.hide()

    func member(_ b: String, _ n: String) -> SavedGroup.Member { .init(bundle: b, app: n, title: "", document: nil) }
    let menu = MenuModel(inDock: [("Notes and Music", {})])
    menu.groups = [SavedGroup(name: "Work", tree: tree[0].tree, members: [0: member("com.apple.mail", "Mail"), 1: member("com.apple.Safari", "Safari"), 2: member("com.apple.Notes", "Notes")], width: 900, height: 600), SavedGroup(name: "Relax", tree: .split(id: 1, axis: .row, ratio: 0.36, .window(0), .window(1)), members: [0: member("com.apple.Music", "Music"), 1: member("com.apple.Safari", "Safari")], width: 900, height: 600)]
    menu.hover = "Work"
    panel.show(MenuCard(model: menu), near: CGRect(x: screen.midX, y: screen.maxY - 30, width: 30, height: 28), side: .below, key: false)
    await wait(0.9); note("menu"); await shoot("menu")

    var history = ClipHistory()
    for (text, kind, bundle, name, age) in [(folder.appendingPathComponent("Photo.heic").path, Clip.Kind.files, "com.apple.finder", "Finder", 700.0), ("#E5447C", .text, "com.apple.Safari", "Safari", 400), ("https://oldtown.example/night-market", .text, "com.apple.Safari", "Safari", 200), ("See you at 9:30 by the station", .text, "com.apple.mail", "Mail", 130), ("12 River Street, Old Town", .text, "com.apple.Notes", "Notes", 90000)] {
        history.add(Clip(kind: kind, text: text, app: bundle, appName: name, date: Date().addingTimeInterval(-age)))
    }
    history.togglePin(history.items[0].id)
    let clips = ClipModel(history)
    clips.open(pastes: true); clips.at = 1
    panel.show(ClipView(model: clips), near: CGRect(x: screen.midX, y: screen.midY + 100, width: 0, height: 0), side: .below, key: true)
    panel.focusField()
    await wait(0.9); note("clipboard"); await shoot("clipboard")
    log.append("typing goes to the search: \(panel.firstResponder is NSTextView)")
    clips.delete(clips.shown[1])
    Toast.show("Deleted", above: panel.cardFrame) {}
    await wait(0.8); await shoot("clipboard-undo")
    clips.query = "zzz"; await wait(0.5); await shoot("clipboard-empty"); note("clipboard empty")

    let photo = folder.appendingPathComponent("Photo.heic")
    let edit = EditModel(photo, kind: .photo)
    await wait(0.8)
    edit.hover = .cutout
    panel.show(EditView(model: edit), near: CGRect(x: screen.midX, y: screen.midY, width: 64, height: 64), side: .beside, key: false)
    await wait(0.9); note("edit"); await shoot("edit")
    edit.pick(.convert); edit.hoverChoice = "JPEG"
    await wait(0.7); note("options"); await shoot("options")
    func show(_ m: EditModel, _ name: String) async { panel.show(EditView(model: m), near: CGRect(x: screen.midX, y: screen.midY, width: 64, height: 64), side: .beside, key: false); await wait(0.9); note(name); await shoot(name) }
    let crop = EditModel(photo, kind: .photo); await wait(0.8)
    crop.pick(.crop); crop.crop.choose(.square); crop.crop.drag(.topLeft, from: crop.crop.part, by: CGSize(width: 0.12, height: 0.12)); await show(crop, "edit-crop")
    let page = folder.appendingPathComponent("Pages.pdf"), clip = folder.appendingPathComponent("Clip.mov")
    if FileManager.default.fileExists(atPath: page.path) {
        let pdf = EditModel(page, kind: .pdf); await wait(0.8); pdf.hover = .pick; await show(pdf, "edit-pdf")
        pdf.pick(.pick); pdf.pages = "1-2"; await show(pdf, "edit-pages"); log.append("pages: \(pdf.pageCount), can save \(pdf.canSave)"); pdf.pages = "9"; log.append("a page it doesn't have: can save \(pdf.canSave)")
    }
    if FileManager.default.fileExists(atPath: clip.path) {
        let video = EditModel(clip, kind: .video); await wait(1.2); video.hover = .speed; await show(video, "edit-video")
        video.pick(.trim); video.start = video.length * 0.6; await wait(0.8); await show(video, "edit-trim"); log.append("trim shows the moment: \(video.still != nil)"); video.back()
        video.pick(.format); await show(video, "edit-format"); log.append("offers: \(video.choices)")
    }
    // Near the bottom corner, where there's little room.
    panel.show(EditView(model: EditModel(photo, kind: .photo)), near: CGRect(x: screen.maxX - 80, y: 90, width: 64, height: 64), side: .beside, key: false)
    await wait(0.9); note("corner")
    Toast.show("Saved Photo.jpg, 1.2 MB", icon: edit.thumbnail) {}
    await wait(0.8); await shoot("toast")
    try? log.joined(separator: "\n").write(to: folder.appendingPathComponent("cards.txt"), atomically: true, encoding: .utf8)
}

/// Tests stay on the second screen when there is one.
@MainActor let testScreen = NSScreen.screens.count > 1 ? NSScreen.screens[1] : NSScreen.screens[0]
/// A place on it, counted from its top left.
@MainActor func there(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 0, _ h: CGFloat = 0) -> CGRect { let o = Screen.flip(testScreen.frame).origin; return CGRect(x: o.x + x, y: o.y + y, width: w, height: h) }

/// Something colourful behind the test windows, so pictures show what the glass does without showing the real desktop.
final class TestBackdrop: FloatingPanel {
    override init() {
        super.init()
        level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
        ignoresMouseEvents = true
        contentView = NSHostingView(rootView: ZStack {
            LinearGradient(colors: [.orange, .pink, .indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 34) { ForEach(0..<30, id: \.self) { _ in Rectangle().fill(.white.opacity(0.35)).frame(height: 5) } }
        })
        setFrame(testScreen.frame, display: true)
    }
}

/// Saves a sharp picture of only one app and Joindow. `area` counts from the bottom left; nil means the whole screen.
@MainActor
func testPicture(_ name: String, _ pid: pid_t, _ folder: URL, around area: CGRect? = nil, on display: NSScreen? = nil) async {
    let testScreen = display ?? testScreen
    guard CGPreflightScreenCaptureAccess(), let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true), let display = content.displays.first(where: { CGFloat($0.frame.minX) == testScreen.frame.minX }) ?? content.displays.first else { return }
    let windows = content.windows.filter { $0.owningApplication?.processID == pid || $0.owningApplication?.processID == getpid() }
    let screen = testScreen.frame, scale = testScreen.backingScaleFactor, rect = Screen.flip((area ?? screen).intersection(screen)), config = SCStreamConfiguration()
    config.sourceRect = rect.offsetBy(dx: -Screen.flip(screen).minX, dy: -Screen.flip(screen).minY)   // counted from this screen's corner
    config.width = Int(rect.width * scale); config.height = Int(rect.height * scale); config.showsCursor = false
    guard let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, including: windows), configuration: config) else { return }
    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
}
