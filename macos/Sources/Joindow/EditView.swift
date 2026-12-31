import JoindowCore
import SwiftUI

struct EditView: View {
    @ObservedObject var model: EditModel

    var body: some View {
        VStack(spacing: 14) {
            preview
            if let action = model.action { options(action) } else { actions }
            if let error = model.error {
                Label(error, systemImage: "exclamationmark.circle.fill").font(.callout).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
            }
        }
        .padding(14)
        .frame(width: 308)
    }

    private var preview: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.primary.opacity(0.07))
            if model.action == .crop, let image = model.thumbnail {
                CropBox(model: model, image: image).padding(14).opacity(model.busy ? 0.5 : 1)
            } else if let image = model.shown {
                Image(nsImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
                    .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .scaleEffect(model.busy ? 0.94 : 1).opacity(model.busy ? 0.5 : 1)
                    .animation(.easeInOut(duration: 0.2), value: model.busy)
            }
            if model.busy { ProgressView().controlSize(.regular).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .frame(height: model.action == .crop ? 250 : 170)
        .accessibilityHidden(true)
    }

    private var actions: some View {
        VStack(spacing: 14) {
            VStack(spacing: 1) {
                Text(model.url.lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
                Text(model.sizeText).font(.caption).foregroundStyle(.primary.opacity(0.72))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: 4), spacing: 12) {
                ForEach(Action.all(for: model.kind), id: \.self) { action in
                    let on = model.hover == action
                    Button { model.pick(action) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: action.info.symbol).font(.system(size: 17, weight: .medium))
                                .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                                .frame(width: 46, height: 46)
                                .background(on ? AnyShapeStyle(Color.joindowBlue) : AnyShapeStyle(.primary.opacity(0.09)), in: Circle())
                                .scaleEffect(on ? 1.08 : 1)
                            Text(action.info.title).font(.caption).multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .top).contentShape(Rectangle())
                        .animation(.spring(duration: 0.25, bounce: 0.35), value: on)
                    }
                    .buttonStyle(.plain)
                    .onHover { model.hover = $0 ? action : nil }
                    .help(action.info.detail)
                }
            }
        }
        .disabled(model.busy)
    }

    @ViewBuilder private func options(_ action: Action) -> some View {
        VStack(spacing: 12) {
            ZStack {
                VStack(spacing: 1) {
                    Text(action.info.title).font(.headline)
                    Text(action.note).font(.caption).foregroundStyle(.primary.opacity(0.72))
                }
                HStack {
                    Button { model.back() } label: { Image(systemName: "chevron.left").fontWeight(.semibold).frame(width: 30, height: 30).background(.primary.opacity(0.09), in: Circle()).contentShape(Circle()) }
                        .buttonStyle(.plain).accessibilityLabel("Back")
                    Spacer()
                }
            }
            if action == .trim || action == .gif {
                slider("Start", $model.start)
                slider("End", $model.end)
                if action == .gif, model.end - model.start > VideoEdits.maxGIFSeconds {
                    Text("Only the first \(Int(VideoEdits.maxGIFSeconds)) seconds will be used").font(.caption).foregroundStyle(.primary.opacity(0.72))
                }
            }
            if action == .picture { slider("At", $model.moment) }
            if action == .crop {
                HStack(spacing: 5) {
                    ForEach(Crop.Shape.allCases, id: \.self) { shape in
                        let on = model.crop.shape == shape
                        Button { model.crop.choose(shape) } label: {
                            Text(shape.rawValue).font(.callout).fontWeight(on ? .semibold : .regular).lineLimit(1).foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                                .frame(maxWidth: .infinity).frame(height: 30)
                                .background(on ? AnyShapeStyle(Color.joindowBlue) : AnyShapeStyle(.primary.opacity(0.09)), in: Capsule()).contentShape(Capsule())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            if !model.choices.isEmpty {
                // Choosing is saving: one click, no extra step.
                HStack(spacing: 8) {
                    ForEach(model.choices, id: \.self) { choice in
                        let on = model.hoverChoice == choice
                        Button { model.choose(choice) } label: {
                            Text(choice).fontWeight(.semibold).foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                                .frame(maxWidth: .infinity).frame(height: 40)
                                .background(on ? AnyShapeStyle(Color.joindowBlue) : AnyShapeStyle(.primary.opacity(0.09)), in: Capsule())
                                .contentShape(Capsule())
                                .animation(.easeOut(duration: 0.14), value: on)
                        }
                        .buttonStyle(.plain)
                        .onHover { model.hoverChoice = $0 ? choice : nil }
                    }
                }
            } else {
                if action == .pick {
                    TextField("1-3, 5", text: $model.pages).textFieldStyle(.plain).padding(.horizontal, 14).frame(height: 40)
                        .background(.primary.opacity(0.09), in: Capsule()).onSubmit { model.save() }.accessibilityLabel("Pages")
                    Text(model.pageCount == 1 ? "This PDF has 1 page" : "This PDF has \(model.pageCount) pages").font(.caption).foregroundStyle(.primary.opacity(0.72))
                }
                if action == .lock {
                    SecureField("Password", text: $model.password).textFieldStyle(.plain).padding(.horizontal, 14).frame(height: 40)
                        .background(.primary.opacity(0.09), in: Capsule()).onSubmit { model.save() }
                }
                Button { model.save() } label: {
                    Text(action == .lock ? "Lock a copy" : "Save a copy").fontWeight(.semibold).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 40).background(Color.joindowBlue, in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain).keyboardShortcut(.defaultAction).disabled(!model.canSave).opacity(model.canSave ? 1 : 0.4)
            }
        }
        .disabled(model.busy)
    }

    private func slider(_ title: String, _ value: Binding<Double>) -> some View {
        HStack {
            Text(title).font(.callout).frame(width: 36, alignment: .leading)
            Slider(value: value, in: 0...max(model.length, 0.1)).accessibilityLabel(title)
            Text(String(format: "%d:%04.1f", Int(value.wrappedValue) / 60, value.wrappedValue.truncatingRemainder(dividingBy: 60))).monospacedDigit().font(.caption).foregroundStyle(.primary.opacity(0.72)).frame(width: 44, alignment: .trailing)
        }
        .padding(.horizontal, 4)
    }
}

/// The photo with the part to keep on top. Drag it to move it, or a corner to change its size.
private struct CropBox: View {
    @ObservedObject var model: EditModel
    let image: NSImage

    var body: some View {
        GeometryReader { space in
            let scale = min(space.size.width / max(image.size.width, 1), space.size.height / max(image.size.height, 1))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale), part = model.crop.part
            let box = CGRect(x: part.minX * size.width, y: part.minY * size.height, width: part.width * size.width, height: part.height * size.height)
            ZStack(alignment: .topLeading) {
                Image(nsImage: image).resizable().frame(width: size.width, height: size.height)
                Path { $0.addRect(CGRect(origin: .zero, size: size)); $0.addRect(box) }.fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
                // Thirds, to line things up.
                Path { p in
                    for i in 1...2 {
                        let x = box.minX + box.width * CGFloat(i) / 3, y = box.minY + box.height * CGFloat(i) / 3
                        p.move(to: CGPoint(x: x, y: box.minY)); p.addLine(to: CGPoint(x: x, y: box.maxY))
                        p.move(to: CGPoint(x: box.minX, y: y)); p.addLine(to: CGPoint(x: box.maxX, y: y))
                    }
                }
                .stroke(.white.opacity(0.45), lineWidth: 0.7)
                Path(box).stroke(.white, lineWidth: 1.5)
                Path { p in
                    let long = min(14, box.width / 3, box.height / 3)
                    for (x, dx) in [(box.minX, long), (box.maxX, -long)] { for (y, dy) in [(box.minY, long), (box.maxY, -long)] { p.move(to: CGPoint(x: x + dx, y: y)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + dy)) } }
                }
                .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle().inset(by: -12))
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                func unit(_ x: CGFloat, _ y: CGFloat) -> CGSize { CGSize(width: x / size.width, height: y / size.height) }
                if model.cropping == nil, let grip = model.crop.grip(at: CGPoint(x: d.startLocation.x / size.width, y: d.startLocation.y / size.height), reach: unit(16, 16)) { model.cropping = (grip, part) }
                if let c = model.cropping { model.crop.drag(c.grip, from: c.from, by: unit(d.translation.width, d.translation.height)) }
            }.onEnded { _ in model.cropping = nil })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
