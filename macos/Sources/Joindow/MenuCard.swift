import AppKit
import JoindowCore
import SwiftUI

/// What the menu bar icon opens: saved groups and a reminder of the shortcuts.
@MainActor
final class MenuModel: ObservableObject {
    @Published var groups = SavedGroups.all
    @Published var hover: String?
    let allowed = Pointer.allowed, inDock: [(title: String, open: () -> Void)]
    var onOpen: (SavedGroup) -> Void = { _ in }, onDelete: (SavedGroup) -> Void = { _ in }, onAllow: () -> Void = {}, onMore: () -> Void = {}, onUpdate: () -> Void = {}, onQuit: () -> Void = {}, onDock: (Int) -> Void = { _ in }
    init(inDock: [(title: String, open: () -> Void)]) { self.inDock = inDock }
    func delete(_ g: SavedGroup) { groups.removeAll { $0.name == g.name }; onDelete(g) }
}

struct MenuCard: View {
    @ObservedObject var model: MenuModel
    @ObservedObject private var updates = Updates.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34).padding(-2)
                Text("Joindow").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button { model.onMore() } label: { Image(systemName: "gearshape").font(.system(size: 14, weight: .medium)).frame(width: 30, height: 30).background(.primary.opacity(model.hover == "more" ? 0.16 : 0.08), in: Circle()).contentShape(Circle()) }
                    .buttonStyle(.plain).onHover { model.hover = $0 ? "more" : nil }.help("Settings").accessibilityLabel("Settings")
            }
            .padding(.leading, 6).padding(.trailing, 2).padding(.bottom, 8)

            if let new = updates.found {
                line("update", updates.installing ? "Updating Joindow…" : "Joindow \(new) is out", updates.installing ? "" : "Update", model.onUpdate).padding(.bottom, 8)
            }
            if !model.allowed {
                Text("Joindow needs “\(Pointer.permissionName)” to move windows and see which file you point at.").fixedSize(horizontal: false, vertical: true).foregroundStyle(.primary.opacity(0.8)).padding(.horizontal, 8)
                Button { model.onAllow() } label: { Text("Allow in System Settings").fontWeight(.semibold).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 36).background(Color.joindowBlue, in: Capsule()).contentShape(Capsule()) }
                    .buttonStyle(.plain).padding(8)
            }
            if !model.inDock.isEmpty {
                heading("In the Dock")
                ForEach(model.inDock.indices, id: \.self) { i in
                    line("dock\(i)", model.inDock[i].title, "Open") { model.onDock(i) }
                }
                .padding(.bottom, 4)
            }
            heading("Saved groups")
            if model.groups.isEmpty {
                Text("Point at the top of a group and click Save to keep it here.").fixedSize(horizontal: false, vertical: true).foregroundStyle(.primary.opacity(0.72)).padding(.horizontal, 8).padding(.bottom, 12)
            }
            if model.groups.count > 6 { ScrollView(showsIndicators: false) { list }.frame(height: 396) } else { list }

            Rectangle().fill(.primary.opacity(0.15)).frame(height: 1).padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 10)
            VStack(spacing: 7) {
                let clips = Shortcuts.Command.clipboard.trigger, edit = Shortcuts.Command.edit.trigger, both = clips == edit && clips != .none
                key("Join or swap windows", "\(HoldKey.join.symbol) drag")
                key("See an app’s windows", "\(HoldKey.dock.symbol) point at Dock")
                key("Edit a file", edit.short + (edit == .none ? "" : " on it"))
                key("Clipboard", clips.short + (both ? " elsewhere" : ""))
            }
            .font(.system(size: 12)).padding(.horizontal, 8)

            Rectangle().fill(.primary.opacity(0.15)).frame(height: 1).padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 4)
            line("quit", "Quit Joindow", "", model.onQuit).help("Your windows stay open")
        }
        .font(.system(size: 13))
        .padding(10)
        .frame(width: 304)
    }

    private func heading(_ s: String) -> some View { Text(s).font(.system(size: 12, weight: .semibold)).foregroundStyle(.primary.opacity(0.72)).padding(.horizontal, 8).padding(.bottom, 6) }
    private func key(_ what: String, _ how: String) -> some View { HStack { Text(what).foregroundStyle(.primary.opacity(0.72)); Spacer(); Text(how).fontWeight(.semibold) } }

    private func line(_ id: String, _ title: String, _ word: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack { Text(title).fontWeight(.medium).lineLimit(1); Spacer(); Text(word).foregroundStyle(.primary.opacity(0.72)) }.padding(.horizontal, 8).frame(height: 36).contentShape(Rectangle())
                .modifier(SoftHighlight(on: model.hover == id, radius: 12))
        }
        .buttonStyle(.plain).onHover { if $0 { model.hover = id } else if model.hover == id { model.hover = nil } }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(model.groups) { g in
                let on = model.hover == g.name
                Button { model.onOpen(g) } label: {
                    HStack(spacing: 13) {
                        LayoutPicture(tree: g.tree, icons: g.icons, size: CGSize(width: 78, height: 50))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(g.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            Text(g.apps).font(.system(size: 12)).foregroundStyle(.primary.opacity(0.72)).lineLimit(1)
                        }
                        Spacer(minLength: 26)
                    }
                    .padding(8).contentShape(Rectangle()).modifier(SoftHighlight(on: on, radius: 14))
                }
                .buttonStyle(.plain)
                .overlay(alignment: .trailing) {
                    if on {
                        Button { model.delete(g) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 26, height: 26).background(.primary.opacity(0.12), in: Circle()).contentShape(Circle()) }
                            .buttonStyle(.plain).padding(.trailing, 8).help("Delete").accessibilityLabel("Delete \(g.name)")
                    }
                }
                .onHover { if $0 { model.hover = g.name } else if model.hover == g.name { model.hover = nil } }
            }
        }
    }
}

/// The icon's shape in one colour, for the menu bar: two windows with glass between them. A dot means it waits for you.
@MainActor
func menuBarIcon(waiting: Bool = false) -> NSImage {
    let image = NSImage(size: NSSize(width: 21, height: 16), flipped: true) { _ in
        let p = NSBezierPath()
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * 0.86 + 0.2, y: y * 0.86 + 0.3) }
        func corner(_ x: CGFloat, _ y: CGFloat, _ cx: CGFloat, _ cy: CGFloat) { let a = p.currentPoint, c = at(cx, cy), b = at(x, y), k = 0.55; p.curve(to: b, controlPoint1: CGPoint(x: a.x + (c.x - a.x) * k, y: a.y + (c.y - a.y) * k), controlPoint2: CGPoint(x: b.x + (c.x - b.x) * k, y: b.y + (c.y - b.y) * k)) }
        p.move(to: at(4, 1.5)); p.line(to: at(9, 1.5)); corner(11.5, 4, 11.5, 1.5)
        p.line(to: at(11.5, 5.2)); p.curve(to: at(12.8, 7), controlPoint1: at(11.5, 6.4), controlPoint2: at(12, 7)); p.curve(to: at(14, 5.8), controlPoint1: at(13.6, 7), controlPoint2: at(14, 6.6))
        corner(16.3, 3.5, 14, 3.5); p.line(to: at(20.3, 3.5)); corner(22.6, 5.8, 22.6, 3.5); p.line(to: at(22.6, 12.2)); corner(20.3, 14.5, 22.6, 14.5); p.line(to: at(16.3, 14.5)); corner(14, 12.2, 14, 14.5)
        p.curve(to: at(12.8, 11), controlPoint1: at(14, 11.4), controlPoint2: at(13.6, 11)); p.curve(to: at(11.5, 12.8), controlPoint1: at(12, 11), controlPoint2: at(11.5, 11.6))
        p.line(to: at(11.5, 14)); corner(9, 16.5, 11.5, 16.5); p.line(to: at(4, 16.5)); corner(1.5, 14, 1.5, 16.5); p.line(to: at(1.5, 4)); corner(4, 1.5, 1.5, 1.5)
        p.close()
        p.lineWidth = 1.5
        p.lineJoinStyle = .round
        NSColor.black.setStroke()
        p.stroke()
        if waiting {
            let dot = CGRect(x: 14, y: 0, width: 7, height: 7)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.6, dy: -1.6)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: dot).fill()
        }
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = waiting ? "Joindow needs permission" : "Joindow"
    return image
}
