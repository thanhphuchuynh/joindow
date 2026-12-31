import AppKit
import JoindowCore
import PDFKit
import QuickLookThumbnailing

enum Action: String, CaseIterable {
    case convert, shrink, resize, crop, cutout, hide, text, page
    case trim, compress, gif, speed, format, picture, sound, mute
    case combine, pick, split, rotate, pictures, lock

    static func all(for kind: FileKind) -> [Action] {
        switch kind {
        case .photo: [.convert, .shrink, .resize, .crop, .cutout, .hide, .text, .page]
        case .video: [.trim, .compress, .gif, .speed, .format, .picture, .sound, .mute]
        case .pdf: [.combine, .shrink, .pick, .split, .rotate, .text, .pictures, .lock]
        }
    }
    var info: (title: String, detail: String, symbol: String) {
        switch self {
        case .convert: ("Convert", "PNG, JPEG or HEIC", "arrow.left.arrow.right")
        case .shrink: ("Shrink", "Make the file lighter", "arrow.down.right.and.arrow.up.left")
        case .resize: ("Resize", "Make a smaller copy", "arrow.up.left.and.arrow.down.right")
        case .crop: ("Crop", "Keep only a part", "crop")
        case .cutout: ("Remove background", "Keep the subject", "person.crop.rectangle")
        case .hide: ("Hide details", "Leaves out where and when it was taken", "eye.slash")
        case .text: ("Copy text", "Copy the words in it", "text.viewfinder")
        case .page: ("Make a PDF", "One page with this photo", "doc")
        case .trim: ("Trim", "Pick a start and end", "scissors")
        case .compress: ("Compress", "Fit under a size", "arrow.down.right.and.arrow.up.left")
        case .gif: ("Make a GIF", "Loop a short clip", "photo.stack")
        case .speed: ("Speed", "Make it slower or faster", "gauge.with.dots.needle.67percent")
        case .format: ("Convert", "MP4 or MOV", "arrow.left.arrow.right")
        case .picture: ("Save a picture", "One moment, as a PNG", "camera")
        case .sound: ("Just the sound", "An M4A file", "waveform")
        case .mute: ("Remove sound", "The same video, silent", "speaker.slash")
        case .combine: ("Combine", "Add other PDFs", "doc.on.doc")
        case .pick: ("Pick pages", "A copy with only those", "checklist")
        case .split: ("Split", "Every page on its own, in a folder", "square.split.1x2")
        case .rotate: ("Rotate", "Turn every page", "rotate.right")
        case .pictures: ("Make pictures", "One for each page", "photo")
        case .lock: ("Add password", "It’s needed to open the copy", "lock")
        }
    }
    /// These have nothing to choose, so one click does them.
    var immediate: Bool { [.cutout, .text, .page, .sound, .mute, .combine, .split].contains(self) }
    var choices: [String] {
        switch self {
        case .convert: PhotoFormat.allCases.map(\.rawValue)
        case .resize: ["75%", "50%", "25%"]
        case .hide: ["Place and date", "Faces too"]
        case .compress: ["50 MB", "25 MB", "10 MB"]
        case .gif: GIFSize.allCases.map(\.rawValue)
        case .speed: ["0.5×", "1.5×", "2×"]
        case .format: VideoFormat.allCases.map(\.rawValue)
        case .shrink: Quality.allCases.map(\.rawValue)
        case .rotate: ["Left", "Right", "Around"]
        case .pictures: ["JPEG", "PNG"]
        default: []
        }
    }
    /// Said above the choices.
    var note: String {
        switch self {
        case .hide: "Look at the copy before you share it"
        case .pictures: "Saves them next to the original"
        default: "Saves a copy next to the original"
        }
    }
}

@MainActor
final class EditModel: ObservableObject {
    let url: URL, kind: FileKind, look = Look.current
    @Published var thumbnail: NSImage?
    @Published var action: Action?
    // Kept here because @State needs a macro plugin that only ships with full Xcode.
    @Published var hover: Action?
    @Published var hoverChoice: String?
    @Published var choice = ""
    @Published var password = ""
    @Published var start = 0.0 { didSet { if start != oldValue { peek(at: start) } } }
    @Published var end = 1.0 { didSet { if end != oldValue { peek(at: end) } } }
    /// The moment for Save a picture.
    @Published var moment = 0.0 { didSet { if moment != oldValue { peek(at: moment) } } }
    @Published var crop = Crop(photo: CGSize(width: 1, height: 1))
    /// Where a drag on the crop began.
    var cropping: (grip: Crop.Grip, from: CGRect)?
    @Published var pages = ""
    @Published var pageCount = 0
    @Published var length = 0.0
    @Published var busy = false
    @Published var error: String?
    var onClose: () -> Void = {}
    /// Keeps the panel open while a file picker is in front of it.
    private(set) var picking = false

    init(_ url: URL, kind: FileKind) {
        self.url = url
        self.kind = kind
        Task {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 280, height: 150), scale: 2, representationTypes: .thumbnail)
            thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
            if thumbnail == nil { thumbnail = NSWorkspace.shared.icon(forFile: url.path) }
        }
        if kind == .video { Task { length = (try? await VideoEdits.duration(url)) ?? 0; setQuietly { end = length } } }
        if kind == .pdf { Task { pageCount = await Task.detached { PDFEdits.count(url) }.value } }
    }

    // MARK: Showing the moment a slider is on

    @Published private(set) var still: NSImage?
    private var peeking: Task<Void, Never>?, wanted: Double?, quiet = false
    private func setQuietly(_ change: () -> Void) { quiet = true; change(); quiet = false }
    /// One picture at a time. While it's being read, only the newest wish is kept.
    private func peek(at seconds: Double) {
        guard !quiet, kind == .video, !busy else { return }
        wanted = seconds
        guard peeking == nil else { return }
        peeking = Task {
            while let next = wanted {
                wanted = nil
                if let image = try? await VideoEdits.picture(url, at: next, longest: 560) { still = NSImage(cgImage: image, size: .zero) }
            }
            peeking = nil
        }
    }

    /// The preview: the moment you're on, or the file itself.
    var shown: NSImage? { action != nil ? still ?? thumbnail : thumbnail }

    var sizeText: String { ByteCountFormatter.string(fromByteCount: Int64(Output.size(of: url)), countStyle: .file) }
    var canSave: Bool {
        if busy { return false }
        switch action {
        case .lock: return !password.isEmpty
        case .pick: return PDFEdits.pages(pages, of: pageCount) != nil
        case .crop: return crop.part.width < 0.999 || crop.part.height < 0.999
        case .trim: return end > start && (start > 0 || end < length)
        case .gif: return end > start
        default: return true
        }
    }

    func pick(_ action: Action) {
        error = nil
        if action.immediate { return run(action) }
        if action == .crop {
            guard let size = thumbnail?.size, size.width > 0 else { return }
            crop = Crop(photo: size)
        }
        self.action = action
        choice = ""
        setQuietly {
            start = 0
            end = action == .gif ? min(length, 5) : length
            moment = 0
        }
        still = nil
        if action == .picture { peek(at: 0) }
    }

    /// The format it's already in isn't worth offering.
    var choices: [String] {
        let same = ["jpg": "JPEG", "jpeg": "JPEG", "png": "PNG", "heic": "HEIC"][url.pathExtension.lowercased()]
        return (action?.choices ?? []).filter { action == .convert ? $0 != same : action == .format ? $0 != url.pathExtension.uppercased() : true }
    }
    func choose(_ choice: String) { self.choice = choice; save() }

    func back() { if !busy { action = nil; error = nil } }
    func save() { if let action, canSave { run(action) } }

    private func run(_ action: Action) {
        guard !busy else { return }
        var others: [URL] = []
        if action == .combine {
            others = pickPDFs()
            if others.isEmpty { return }
        }
        let url = url, kind = kind, choice = choice, password = password, start = start, end = end, moment = moment, part = crop.part, pages = pages
        busy = true
        error = nil
        Task {
            do {
                if action == .text {
                    let words = try await Task.detached { kind == .pdf ? try await PDFEdits.text(in: url) : try await PhotoEdits.text(in: url) }.value
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(words, forType: .string)
                    Toast.show("Copied the text")
                } else {
                    var blurred = 0
                    let made: URL
                    if action == .hide, choice == "Faces too" { (made, blurred) = try await Task.detached { try await PhotoEdits.blurFaces(url) }.value } else { made = try await Task.detached { () async throws -> URL in
                        switch action {
                        case .convert: try await PhotoEdits.convert(url, to: PhotoFormat(rawValue: choice) ?? .png)
                        case .resize: try await PhotoEdits.resize(url, percent: Int(choice.dropLast()) ?? 50)
                        case .cutout: try await PhotoEdits.removeBackground(url)
                        case .trim: try await VideoEdits.trim(url, from: start, to: end)
                        case .compress: try await VideoEdits.compress(url, underMB: Double(choice.prefix { $0.isNumber }) ?? 25)
                        case .gif: try await VideoEdits.makeGIF(url, from: start, to: end, size: GIFSize(rawValue: choice) ?? .medium)
                        case .combine: try await PDFEdits.combine(url, with: others)
                        case .shrink:
                            if kind == .pdf { try await PDFEdits.shrink(url, quality: Quality(rawValue: choice) ?? .balanced) } else { try await PhotoEdits.shrink(url, quality: Quality(rawValue: choice) ?? .balanced) }
                        case .crop: try await PhotoEdits.crop(url, to: part)
                        case .hide: try await PhotoEdits.hideDetails(url)
                        case .page: try await PhotoEdits.makePDF(url)
                        case .speed: try await VideoEdits.changeSpeed(url, to: Double(choice.dropLast()) ?? 1.5)
                        case .format: try await VideoEdits.convert(url, to: VideoFormat(rawValue: choice) ?? .mp4)
                        case .picture: try await VideoEdits.savePicture(url, at: moment)
                        case .sound: try await VideoEdits.justSound(url)
                        case .mute: try await VideoEdits.removeSound(url)
                        case .pick: try await PDFEdits.pick(url, pages: pages)
                        case .split: try await PDFEdits.split(url)
                        case .rotate: try await PDFEdits.rotate(url, by: ["Left": -90, "Right": 90][choice] ?? 180)
                        case .pictures: try await PDFEdits.pictures(url, as: PhotoFormat(rawValue: choice) ?? .jpeg)
                        case .lock: try await PDFEdits.addPassword(url, password: password)
                        case .text: throw EditError("Nothing to save")
                        }
                    }.value }
                    let size = ByteCountFormatter.string(fromByteCount: Int64(Output.size(of: made)), countStyle: .file)
                    // Undo moves the copy to the Trash, so even that can be reversed.
                    Toast.show(blurred > 0 ? "Blurred \(blurred) \(blurred == 1 ? "face" : "faces") in \(made.lastPathComponent)" : "Saved \(made.lastPathComponent), \(size)", icon: thumbnail) {
                        do { try FileManager.default.trashItem(at: made, resultingItemURL: nil); Toast.show("Moved the copy to the Trash") }
                        catch { Toast.show("Couldn’t undo: \(error.localizedDescription)") }
                    }
                }
                busy = false
                onClose()
            } catch {
                busy = false
                self.error = error.localizedDescription
            }
        }
    }

    private func pickPDFs() -> [URL] {
        let open = NSOpenPanel()
        open.allowedContentTypes = [.pdf]
        open.allowsMultipleSelection = true
        open.directoryURL = url.deletingLastPathComponent()
        open.message = "Choose the PDFs to add after \(url.lastPathComponent)"
        open.prompt = "Combine"
        picking = true
        defer { picking = false }
        NSApp.activate(ignoringOtherApps: true)
        return open.runModal() == .OK ? open.urls : []
    }
}
