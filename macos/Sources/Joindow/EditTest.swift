import AppKit
import JoindowCore

/// For development: `open -n Joindow.app --args --edit-test <folder>` uses every edit the way its card does, on Photo.heic,
/// Clip.mov and Pages.pdf in that folder. Copying text is left out, because it would replace what you copied last.
@MainActor
func editTest(_ folder: URL) async {
    var out: [String] = []
    let fm = FileManager.default
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func files() -> Set<String> { Set((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []) }
    for (name, kind) in [("Photo.heic", FileKind.photo), ("Clip.mov", .video), ("Pages.pdf", .pdf)] {
        let url = folder.appendingPathComponent(name)
        for action in Action.all(for: kind) where action != .text && action != .combine {
            let first = EditModel(url, kind: kind)
            await wait(1)
            for choice in action.immediate ? [""] : action == .convert || action == .format ? { first.pick(action); return first.choices }() : action.choices.isEmpty ? [""] : action.choices {
                let model = EditModel(url, kind: kind), before = files()
                var closed = false
                model.onClose = { closed = true }
                await wait(0.8)
                model.pick(action)
                switch action {
                case .crop: model.crop.choose(.square)
                case .trim: model.start = model.length * 0.5
                case .picture: model.moment = model.length * 0.7
                case .pick: model.pages = "2-3"
                case .lock: model.password = "pear"
                default: break
                }
                if !action.immediate { if choice.isEmpty { model.save() } else { model.choose(choice) } }
                for _ in 0..<150 where !closed && model.error == nil { await wait(0.2) }
                let made = files().subtracting(before).sorted().map { "\($0) \(Output.size(of: folder.appendingPathComponent($0)) / 1000) KB" }
                out.append("\(name) \(action) \(choice): \(made.joined(separator: ", ")) \(model.error ?? "")")
            }
        }
    }
    // Dragging the crop box, with made-up mouse events that only this card gets.
    let panel = EditPanel(), url = folder.appendingPathComponent("Photo.heic")
    let model = panel.show(url, kind: .photo, near: CGRect(x: testScreen.frame.midX, y: testScreen.frame.midY, width: 64, height: 64))
    await wait(1.2)
    model?.pick(.crop); model?.crop.choose(.square)
    await wait(1)
    func mouse(_ type: NSEvent.EventType, _ p: CGPoint) { panel.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: p.x - panel.frame.minX, y: p.y - panel.frame.minY), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!) }
    let middle = CGPoint(x: panel.cardFrame.midX, y: panel.cardFrame.maxY - 14 - 125), was = model?.crop.part ?? .zero
    mouse(.leftMouseDown, middle)
    for i in 1...10 { mouse(.leftMouseDragged, CGPoint(x: middle.x + CGFloat(i) * 3, y: middle.y)); await wait(0.02) }
    mouse(.leftMouseUp, CGPoint(x: middle.x + 30, y: middle.y)); await wait(0.2)
    let now = model?.crop.part ?? .zero
    out.append("dragging the crop box: \(was) to \(now)")
    panel.dismiss()
    try? out.joined(separator: "\n").write(to: folder.appendingPathComponent("edits.txt"), atomically: true, encoding: .utf8)
}
