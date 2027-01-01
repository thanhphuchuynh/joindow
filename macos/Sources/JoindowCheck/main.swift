import AVFoundation
import AppKit
import CryptoKit
import JoindowCore
import PDFKit

// Runs every edit on files made here, in a temporary folder.
setvbuf(stdout, nil, _IONBF, 0)
alarm(240)  // Stop instead of hanging if something gets stuck.
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("JoindowCheck-" + UUID().uuidString)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
var failures = 0
@MainActor func check(_ name: String, _ body: () async throws -> Bool) async {
    do { let ok = try await body(); if !ok { failures += 1 }; print(ok ? "ok  " : "FAIL", name) }
    catch { failures += 1; print("FAIL", name, "-", error.localizedDescription) }
}
func fails(_ body: () async throws -> URL) async -> Bool { do { _ = try await body(); return false } catch { return true } }

func drawing(_ w: Int, _ h: Int, _ text: String, hue: CGFloat = 0.5, clear: Bool = false) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    if !clear { ctx.setFillColor(NSColor(hue: hue, saturation: 0.3, brightness: 1, alpha: 1).cgColor); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h)) }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    (text as NSString).draw(at: NSPoint(x: w / 10, y: h / 2), withAttributes: [.font: NSFont.boldSystemFont(ofSize: CGFloat(h) / 6), .foregroundColor: NSColor.black])
    return ctx.makeImage()!
}
func pixels(_ url: URL) -> (Int, Int) {
    guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return (0, 0) }
    return (i.width, i.height)
}
func corner(_ url: URL) -> NSColor? { NSBitmapImageRep(data: try! Data(contentsOf: url))?.colorAt(x: 2, y: 2)?.usingColorSpace(.sRGB) }

// Photos
let photo = folder.appendingPathComponent("Photo.png"), clear = folder.appendingPathComponent("Clear.png")
try NSBitmapImageRep(cgImage: drawing(800, 600, "INVOICE 148")).representation(using: .png, properties: [:])!.write(to: photo)
try NSBitmapImageRep(cgImage: drawing(400, 300, "Hi", clear: true)).representation(using: .png, properties: [:])!.write(to: clear)
let original = try Data(contentsOf: photo)
for format in PhotoFormat.allCases {
    await check("convert to \(format.rawValue)") { pixels(try await PhotoEdits.convert(photo, to: format)) == (800, 600) }
}
await check("clear areas turn white in JPEG") { let c = corner(try await PhotoEdits.convert(clear, to: .jpeg)); return (c?.redComponent ?? 0) > 0.95 }
await check("resize 50%") { pixels(try await PhotoEdits.resize(photo, percent: 50)) == (400, 300) }
await check("second copy gets a new name") { try await PhotoEdits.resize(photo, percent: 50).lastPathComponent == "Photo 50% 2.png" }
await check("copy text") { try await PhotoEdits.text(in: photo).contains("INVOICE") }
await check("original photo unchanged") { try Data(contentsOf: photo) == original }
let turned = folder.appendingPathComponent("Turned.jpg")
let dest = CGImageDestinationCreateWithURL(turned as CFURL, "public.jpeg" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, drawing(400, 200, "x"), [kCGImagePropertyOrientation: 6] as CFDictionary); CGImageDestinationFinalize(dest)
await check("sideways photo is kept upright") { pixels(try await PhotoEdits.convert(turned, to: .png)) == (200, 400) }
let samples = FileManager.default.enumerator(at: URL(fileURLWithPath: "/Library/User Pictures"), includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }.filter { FileKind($0) == .photo } ?? []
if let sample = samples.first(where: { $0.path.contains("Animals") }) ?? samples.first {
    let copy = folder.appendingPathComponent("Animal." + sample.pathExtension)
    try FileManager.default.copyItem(at: sample.resolvingSymlinksInPath(), to: copy)
    await check("remove background") { (corner(try await PhotoEdits.removeBackground(copy))?.alphaComponent ?? 1) < 0.1 }
} else { print("skip remove background (no sample photo)") }

func kind(_ url: URL) -> String { CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceGetType($0) as String? } ?? "" }
func colour(_ url: URL, _ x: Int, _ y: Int) -> NSColor? { NSBitmapImageRep(data: try! Data(contentsOf: url))?.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) }
await check("shrink a photo, and keep a clear one clear") {
    let busy = folder.appendingPathComponent("Busy.png"); try NSBitmapImageRep(cgImage: noise(2000)).representation(using: .png, properties: [:])!.write(to: busy)
    let half = CGContext(data: nil, width: 900, height: 900, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    half.draw(noise(900), in: CGRect(x: 450, y: 0, width: 450, height: 900))
    let seeThrough = folder.appendingPathComponent("Half.png"); try NSBitmapImageRep(cgImage: half.makeImage()!).representation(using: .png, properties: [:])!.write(to: seeThrough)
    let sizes = try await [Quality.best, .balanced, .smallest].asyncMap { Output.size(of: try await PhotoEdits.shrink(busy, quality: $0)) }, clear = try await PhotoEdits.shrink(seeThrough, quality: .best)
    let small = folder.appendingPathComponent("Busy small 3.jpg")
    return sizes[0] < Output.size(of: busy) && sizes[0] > sizes[1] && sizes[1] > sizes[2] && pixels(small) == (1800, 1800) && clear.pathExtension == "heic" && (corner(clear)?.alphaComponent ?? 1) < 0.1
}
await check("a photo that can't get smaller is refused") {
    let once = try await PhotoEdits.shrink(folder.appendingPathComponent("Busy.png"), quality: .smallest)
    return await fails { try await PhotoEdits.shrink(once, quality: .best) }
}
await check("crop keeps the right part") {
    // Four colours, so it's clear which corner is left.
    let ctx = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for (c, x, y) in [(NSColor.red, 0, 100), (.green, 200, 100), (.blue, 0, 0), (.white, 200, 0)] { ctx.setFillColor(c.cgColor); ctx.fill(CGRect(x: x, y: y, width: 200, height: 100)) }
    let four = folder.appendingPathComponent("Four.png"); try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: four)
    let out = try await PhotoEdits.crop(four, to: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)), c = colour(out, 100, 50)
    return pixels(out) == (200, 100) && (c?.blueComponent ?? 0) > 0.9 && (c?.redComponent ?? 1) < 0.3 && out.lastPathComponent == "Four cropped.png"
}
await check("the crop box stays inside and keeps its shape") {
    var c = Crop(photo: CGSize(width: 1600, height: 900))
    for shape in Crop.Shape.allCases {
        c.choose(shape)
        for grip in [Crop.Grip.inside, .topLeft, .topRight, .bottomLeft, .bottomRight] {
            for (dx, dy) in [(0.3, 0.2), (-0.4, 0.1), (2.0, 2.0), (-2.0, -2.0), (0.9, -0.9)] {
                c.choose(shape); c.drag(.topLeft, from: c.part, by: CGSize(width: 0.2, height: 0.2)); let from = c.part
                c.drag(grip, from: from, by: CGSize(width: dx, height: dy)); let p = c.part, tiny = 1e-6
                guard p.minX >= -tiny, p.minY >= -tiny, p.maxX <= 1 + tiny, p.maxY <= 1 + tiny, p.width > 0.02, p.height > 0.02 else { return false }
                let want: CGFloat? = switch shape { case .free: nil; case .square: 1; case .portrait: 0.8; case .wide: 16.0 / 9; case .tall: 9.0 / 16 }
                if let want, abs(p.width * 1600 / (p.height * 900) - want) > 0.01 { return false }
            }
        }
    }
    c.choose(.free)
    return c.grip(at: CGPoint(x: 0.01, y: 0.01), reach: CGSize(width: 0.05, height: 0.05)) == .topLeft && c.grip(at: CGPoint(x: 0.5, y: 0.5), reach: CGSize(width: 0.05, height: 0.05)) == .inside
}
await check("hiding details leaves out the place") {
    let placed = folder.appendingPathComponent("Placed.jpg"), out = CGImageDestinationCreateWithURL(placed as CFURL, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(out, drawing(300, 200, "x"), [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 10.77, kCGImagePropertyGPSLatitudeRef: "N"], kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:12:31 10:00:00"]] as CFDictionary)
    CGImageDestinationFinalize(out)
    func has(_ url: URL) -> (Bool, Bool) { let p = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil) as! [CFString: Any]; return (p[kCGImagePropertyGPSDictionary] != nil, (p[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] != nil) }
    let before = has(placed), after = has(try await PhotoEdits.hideDetails(placed))
    return before == (true, true) && after == (false, false)
}
await check("a photo without faces says so") { await fails { try await PhotoEdits.blurFaces(photo).url } }
await check("faces are blurred, and only those") {
    // Vision sees a face in a drawn one too, so nobody's photo is needed.
    let ctx = CGContext(data: nil, width: 1400, height: 700, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 0.6, green: 0.8, blue: 0.9, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 1400, height: 700))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    for (face, x) in [("👨🏽", 100), ("🧑🏻", 800)] { (face as NSString).draw(at: NSPoint(x: x, y: 200), withAttributes: [.font: NSFont.systemFont(ofSize: 300)]) }
    let faces = folder.appendingPathComponent("Faces.png"); try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: faces)
    let (out, count) = try await PhotoEdits.blurFaces(faces)
    if let i = CommandLine.arguments.firstIndex(of: "--keep"), i + 1 < CommandLine.arguments.count { try? FileManager.default.copyItem(at: out, to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
    let a = colour(faces, 20, 20)!, b = colour(out, 20, 20)!, none = await fails { try await PhotoEdits.blurFaces(out).url }
    return count == 2 && none && abs(a.redComponent - b.redComponent) < 0.02 && abs(a.blueComponent - b.blueComponent) < 0.02 && pixels(out) == (1400, 700)
}
await check("photo to PDF, in its own shape") {
    let out = try await PhotoEdits.makePDF(turned), doc = PDFDocument(url: out), box = doc?.page(at: 0)?.bounds(for: .cropBox) ?? .zero
    return doc?.pageCount == 1 && abs(box.height - 842) < 1 && abs(box.width - 421) < 1 && Output.size(of: out) < 200_000
}

// PDFs
func makePDF(_ name: String, pages: Int, image: CGImage? = nil) -> URL {
    let url = folder.appendingPathComponent(name)
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
    for _ in 0..<pages { ctx.beginPDFPage(nil); if let image { ctx.draw(image, in: box) }; ctx.endPDFPage() }
    ctx.closePDF()
    return url
}
func noise(_ side: Int) -> CGImage {
    var bytes = [UInt8](repeating: 255, count: side * side * 4)
    for i in bytes.indices where i % 4 != 3 { bytes[i] = UInt8.random(in: 0...255) }
    let ctx = CGContext(data: &bytes, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    return ctx.makeImage()!
}
extension Array { func asyncMap<T>(_ f: (Element) async throws -> T) async rethrows -> [T] { var out: [T] = []; for x in self { out.append(try await f(x)) }; return out } }
let a = makePDF("A.pdf", pages: 2), b = makePDF("B.pdf", pages: 3), heavy = makePDF("Heavy.pdf", pages: 1, image: noise(2400))
await check("combine PDFs") { PDFDocument(url: try await PDFEdits.combine(a, with: [b]))?.pageCount == 5 }
await check("shrink PDF") { let out = try await PDFEdits.shrink(heavy, quality: .balanced); return Output.size(of: out) < Output.size(of: heavy) / 2 }
await check("shrinking keeps links") {
    let doc = PDFDocument(url: heavy)!, link = PDFAnnotation(bounds: CGRect(x: 50, y: 50, width: 90, height: 20), forType: .link, withProperties: nil)
    link.url = URL(string: "https://example.com"); doc.page(at: 0)!.addAnnotation(link)
    let linked = folder.appendingPathComponent("Linked.pdf"); doc.write(to: linked)
    return PDFDocument(url: try await PDFEdits.shrink(linked, quality: .balanced))?.page(at: 0)?.annotations.first?.url != nil
}
await check("lock PDF") { let d = PDFDocument(url: try await PDFEdits.addPassword(a, password: "pear")); return d?.isLocked == true && d?.unlock(withPassword: "pear") == true }
await check("locked PDF is refused") { await fails { try await PDFEdits.combine(folder.appendingPathComponent("A locked.pdf"), with: [b]) } }
await check("page numbers are read") {
    func p(_ s: String) -> [Int]? { PDFEdits.pages(s, of: 9) }
    return p("1-3, 5") == [1, 2, 3, 5] && p("9") == [9] && p("4-2") == [4, 3, 2] && p(" 2 – 3 ,,7 ") == [2, 3, 7] && ["", " ", "0", "10", "1-", "-2", "a", "1-2-3", "1 3", "3-12"].allSatisfy { p($0) == nil }
}
func words(_ name: String, _ pages: [String]) -> URL {
    let url = folder.appendingPathComponent(name); var box = CGRect(x: 0, y: 0, width: 612, height: 792); let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
    for text in pages { ctx.beginPDFPage(nil); NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false); (text as NSString).draw(at: NSPoint(x: 72, y: 650), withAttributes: [.font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.black]); ctx.endPDFPage() }
    ctx.closePDF(); return url
}
let book = words("Book.pdf", (1...12).map { "Page \($0) apples" })
await check("pick pages, in the order asked") {
    let d = PDFDocument(url: try await PDFEdits.pick(book, pages: "11, 2-3"))
    return d?.pageCount == 3 && d?.page(at: 0)?.string?.contains("Page 11") == true && d?.page(at: 2)?.string?.contains("Page 3") == true
}
await check("split into a folder, in order") {
    let out = try await PDFEdits.split(book), names = try FileManager.default.contentsOfDirectory(atPath: out.path).sorted(), again = try await PDFEdits.split(book).lastPathComponent
    return out.lastPathComponent == "Book pages" && names.count == 12 && names.first == "Book 01.pdf" && names.last == "Book 12.pdf" && again == "Book pages 2" && PDFDocument(url: out.appendingPathComponent("Book 07.pdf"))?.string?.contains("Page 7") == true && Output.size(of: out) > 1000
}
await check("one page can't be split") { await fails { try await PDFEdits.split(heavy) } }
await check("rotate every page") { let d = PDFDocument(url: try await PDFEdits.rotate(book, by: -90)); return d?.page(at: 0)?.rotation == 270 && d?.page(at: 11)?.rotation == 270 && PDFDocument(url: book)?.page(at: 0)?.rotation == 0 }
await check("copy text from a PDF") { try await PDFEdits.text(in: book).contains("Page 12 apples") }
await check("copy text from a scan") { let t = try await PDFEdits.text(in: makePDF("Scan.pdf", pages: 1, image: drawing(1224, 1584, "SCAN 7"))); return t.contains("SCAN 7") }
await check("pages to pictures, upright") {
    let turned = try await PDFEdits.rotate(book, by: 90), out = try await PDFEdits.pictures(turned, as: .jpeg), first = out.appendingPathComponent(turned.deletingPathExtension().lastPathComponent + " 01.jpg"), single = try await PDFEdits.pictures(heavy, as: .png)
    let count = try FileManager.default.contentsOfDirectory(atPath: out.path).count, read = try await PhotoEdits.text(in: try await PDFEdits.pictures(book, as: .png).appendingPathComponent("Book 03.png"))
    return count == 12 && pixels(first) == (2200, 1700) && kind(first) == "public.jpeg" && single.lastPathComponent == "Heavy.png" && pixels(single) == (1700, 2200) && read.contains("Page 3 apples")
}

// Video, with sound
func makeVideo(_ name: String, seconds: Int) async throws -> URL {
    let url = folder.appendingPathComponent(name), writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1280, AVVideoHeightKey: 720, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000]])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 1280, kCVPixelBufferHeightKey as String: 720])
    let s = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 1, AVSampleRateKey: 44_100, AVEncoderBitRateKey: 64_000])
    // Otherwise each input can wait for the other to catch up, and the loop below never ends.
    v.expectsMediaDataInRealTime = true; s.expectsMediaDataInRealTime = true
    writer.add(v); writer.add(s); writer.startWriting(); writer.startSession(atSourceTime: .zero)
    let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    for f in 0..<(seconds * 30) {
        while !v.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
        var px: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &px)
        CVPixelBufferLockBaseAddress(px!, []); arc4random_buf(CVPixelBufferGetBaseAddress(px!), CVPixelBufferGetDataSize(px!)); CVPixelBufferUnlockBaseAddress(px!, [])
        adaptor.append(px!, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: 30))
        if f % 30 == 0 {
            let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100)!; pcm.frameLength = 44_100
            for i in 0..<44_100 { pcm.floatChannelData![0][i] = sin(Float(i) * 0.06) * 0.2 }
            var sample: CMSampleBuffer?
            var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 44_100), presentationTimeStamp: CMTime(value: CMTimeValue(f / 30), timescale: 1), decodeTimeStamp: .invalid)
            CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: format.formatDescription, sampleCount: 44_100, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample)
            CMSampleBufferSetDataBufferFromAudioBufferList(sample!, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: pcm.audioBufferList)
            while !s.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            s.append(sample!)
        }
    }
    v.markAsFinished(); s.markAsFinished(); await writer.finishWriting()
    if let e = writer.error { throw e }
    return url
}
do {
    let clip = try await makeVideo("Clip.mov", seconds: 6)
    print("     test clip:", Output.size(of: clip) / 1000, "KB")
    await check("trim video") { abs(try await VideoEdits.duration(try await VideoEdits.trim(clip, from: 1, to: 3)) - 2) < 0.15 }
    await check("compress under 2 MB, with sound") {
        let out = try await VideoEdits.compress(clip, underMB: 2)
        let sound = try await AVURLAsset(url: out).loadTracks(withMediaType: .audio).count
        let seconds = try await VideoEdits.duration(out)
        return Output.size(of: out) <= 2_000_000 && sound == 1 && abs(seconds - 6) < 0.2
    }
    await check("already small video is refused") { await fails { try await VideoEdits.compress(clip, underMB: 500) } }
    await check("make GIF") {
        let out = try await VideoEdits.makeGIF(clip, from: 1, to: 2, size: .small)
        return CGImageSourceGetCount(CGImageSourceCreateWithURL(out as CFURL, nil)!) == 10 && pixels(out).0 == 320
    }
    func tracks(_ url: URL, _ type: AVMediaType) async throws -> Int { try await AVURLAsset(url: url).loadTracks(withMediaType: type).count }
    await check("faster and slower, with sound") {
        let fast = try await VideoEdits.changeSpeed(clip, to: 2), slow = try await VideoEdits.changeSpeed(clip, to: 0.5), (a, b, sound) = (try await VideoEdits.duration(fast), try await VideoEdits.duration(slow), try await tracks(fast, .audio))
        return abs(a - 3) < 0.15 && abs(b - 12) < 0.2 && sound == 1 && fast.lastPathComponent == "Clip fast.mov"
    }
    await check("convert to MP4 without losing anything") {
        let out = try await VideoEdits.convert(clip, to: .mp4), (v, s) = (try await tracks(out, .video), try await tracks(out, .audio)), length = try await VideoEdits.duration(out)
        return out.pathExtension == "mp4" && v == 1 && s == 1 && abs(length - 6) < 0.15 && abs(Double(Output.size(of: out)) / Double(Output.size(of: clip)) - 1) < 0.05
    }
    await check("remove the sound, or keep only that") {
        let silent = try await VideoEdits.removeSound(clip), sound = try await VideoEdits.justSound(clip)
        let counts = [try await tracks(silent, .video), try await tracks(silent, .audio), try await tracks(sound, .video), try await tracks(sound, .audio)], length = try await VideoEdits.duration(sound)
        let refused = await fails { try await VideoEdits.justSound(silent) }, again = await fails { try await VideoEdits.removeSound(silent) }
        return counts == [1, 0, 0, 1] && sound.pathExtension == "m4a" && abs(length - 6) < 0.2 && refused && again
    }
    await check("save one moment as a picture, even the last") {
        let out = try await VideoEdits.savePicture(clip, at: 2.5), last = try await VideoEdits.savePicture(clip, at: 99)
        return pixels(out) == (1280, 720) && pixels(last) == (1280, 720)
    }
} catch { failures += 1; print("FAIL make test clip -", error.localizedDescription) }

// Fitting windows
let area = CGRect(x: 0, y: 30, width: 1600, height: 900)
func tidy(_ g: TileGroup) -> Bool {
    let r = Array(g.layout().windows.values)
    for i in r.indices { if !g.frame.insetBy(dx: -1, dy: -1).contains(r[i]) { return false }; for j in r.indices where j > i { if r[i].insetBy(dx: 1, dy: 1).intersects(r[j]) { return false } } }
    return r.count == g.tree.windows.count
}
func make(_ name: String, _ ids: [Int]) -> TileGroup { TileGroup(frame: area, tree: Layout.all(for: ids, in: area.size).first { $0.name == name }!.tree) }
await check("every layout fits, matches its picture and has no overlaps") {
    (2...6).allSatisfy { n in
        Layout.all(for: Array(1...n), in: area.size).allSatisfy { l in
            var g = TileGroup(frame: area, tree: l.tree); guard Set(l.tree.windows) == Set(1...n) else { return false }
            // Too many for the screen is fine as long as it says so.
            guard g.fit(in: area) else { return n > 3 }
            let real = g.layout().windows, cells = l.tree.cells(in: area, gap: TileGroup.gap)
            return tidy(g) && cells.allSatisfy { abs(real[$0.id]!.midX - $0.rect.midX) < 12 && abs(real[$0.id]!.midY - $0.rect.midY) < 12 }
        }
    }
}
await check("columns are even") { let w = make("Columns", [1, 2, 3]).layout().windows.values.map(\.width); return w.max()! - w.min()! <= 2 }
await check("moving a bar keeps the rest in place") {
    var g = make("One large", [1, 2, 3]); let old = g.layout(), bar = old.bars.first { $0.axis == .row }!
    g.setSplit(bar.id, first: bar.first - 200); let now = g.layout()
    return tidy(g) && now.windows[1]!.width == old.windows[1]!.width - 200 && now.windows[1]!.minX == old.windows[1]!.minX && now.windows[3]!.maxX == old.windows[3]!.maxX
}
await check("a window that won't shrink keeps its room") {
    var g = make("Halves", [1, 2]); g.minimum[2] = CGSize(width: 500, height: 100)
    g.setSplit(g.layout().bars[0].id, first: 5000); return g.layout().windows[2]!.width == 500 && tidy(g)
}
await check("joining matches the edge, and stays on screen") {
    [Edge.left, .right, .top, .bottom].allSatisfy { e in
        var g = TileGroup(frame: CGRect(x: 100, y: 100, width: 900, height: 600), window: 1); g.add(2, at: e, length: 500); g.fit(in: area)
        let w = g.layout().windows, a = w[1]!, b = w[2]!
        let placed = switch e { case .left: b.maxX < a.minX; case .right: b.minX > a.maxX; case .top: b.maxY < a.minY; case .bottom: b.minY > a.maxY }
        return placed && tidy(g) && area.contains(g.frame)
    }
}
await check("joining keeps the dragged window's width and matches heights") {
    let a = CGRect(x: 60, y: 100, width: 700, height: 600)
    var g = TileGroup(frame: a, window: 1); g.add(2, at: .right, length: 400); g.fit(in: area)
    let w = g.layout().windows
    return w[1] == a && w[2]!.width == 400 && w[2]!.height == 600 && w[2]!.minX == a.maxX + TileGroup.gap
}
await check("a third window joins the whole group") {
    var g = TileGroup(frame: CGRect(x: 60, y: 100, width: 700, height: 600), window: 1); g.add(2, at: .bottom, length: 300)
    let old = g.layout().windows; g.add(3, at: .right, length: 400); let w = g.layout().windows
    return tidy(g) && w[1] == old[1] && w[2] == old[2] && w[3]!.height == 908 && w[3]!.width == 400
}
await check("swapping two windows changes only their places") {
    var g = make("One large", [1, 2, 3]); let old = g.layout().windows; g.swap(1, 3); let w = g.layout().windows
    return w[1] == old[3] && w[3] == old[1] && w[2] == old[2]
}
await check("taking one out fills the space") { var g = make("One large", [1, 2, 3]); let ok = g.remove(1); return ok && tidy(g) && g.layout().windows[2]!.width == area.width }
await check("resizing a window by its edge moves its neighbours") {
    var g = make("One large", [1, 2, 3]); let a = g.layout().windows[1]!; var b = a; b.size.width -= 80
    g.resized(1, from: a, to: b); let w = g.layout().windows
    var h = make("One large", [1, 2, 3]); let c = h.layout().windows[3]!; var d = c; d.origin.y += 60; d.size.height -= 60
    h.resized(3, from: c, to: d); return abs(w[1]!.width - b.width) <= 1 && tidy(g) && abs(h.layout().windows[3]!.minY - d.minY) <= 1 && tidy(h)
}
await check("a saved layout comes back the same") {
    let g = make("Grid", [1, 2, 3, 4]), back = try JSONDecoder().decode(Tile.self, from: JSONEncoder().encode(g.tree))
    var h = TileGroup(frame: area, tree: back); h.add(9, at: .right, length: 300)   // new bars mustn't clash with old ones
    return back == g.tree && Set(h.layout().bars.map(\.id)).count == 4 && back.renamed { $0 * 10 }.windows == g.tree.windows.map { $0 * 10 }
}
await check("windows notice each other only when close and level") {
    let still = CGRect(x: 100, y: 100, width: 600, height: 500)
    func at(_ x: CGFloat, _ y: CGFloat) -> Liquid.Meeting? { Liquid.meeting(CGRect(x: x, y: y, width: 300, height: 300), still) }
    return at(900, 150) == nil && at(720, 700) == nil && at(780, 150)?.edge == .right && at(780, 150)?.connected == false && at(720, 150)?.connected == true && at(708, 150)?.closeness == 1 && at(300, 620)?.edge == .bottom && at(250, 200) == nil
}
await check("the glass becomes one piece when the windows connect") {
    let still = CGRect(x: 100, y: 100, width: 600, height: 500)
    for (dx, dy) in [(CGFloat(1), CGFloat(0)), (0, 1)] {
        for gap in stride(from: CGFloat(90), through: 10, by: -4) {
            let moving = CGRect(x: 100 + dx * (600 + gap), y: 100 + dy * (500 + gap), width: 400, height: 300)
            guard let m = Liquid.meeting(moving, still) else { return false }
            let p = Liquid.path(still: still, moving: moving, m, rim: 7, radius: 24)
            let middle = dx > 0 ? CGPoint(x: 700 + gap / 2, y: 250) : CGPoint(x: 300, y: 600 + gap / 2)
            if gap > 16, p.contains(middle) != m.connected { return false }
        }
    }
    return true
}

// Shortcut
await check("two quick taps count, once the second one ends") {
    var t = DoubleTap()
    let early = [t.modifiersChanged(alone: true, none: false, at: 0), t.modifiersChanged(alone: false, none: true, at: 0.1), t.modifiersChanged(alone: true, none: false, at: 0.25)]
    return !early.contains(true) && t.modifiersChanged(alone: false, none: true, at: 0.35) && !t.modifiersChanged(alone: true, none: false, at: 0.45) && !t.modifiersChanged(alone: false, none: true, at: 0.5)
}
await check("slow taps don't count") {
    var t = DoubleTap()
    _ = t.modifiersChanged(alone: true, none: false, at: 0); _ = t.modifiersChanged(alone: false, none: true, at: 0.1); _ = t.modifiersChanged(alone: true, none: false, at: 0.8)
    return !t.modifiersChanged(alone: false, none: true, at: 0.9)
}
await check("capital letters and Shift-drags don't count") {
    var t = DoubleTap()
    _ = t.modifiersChanged(alone: true, none: false, at: 0); t.reset(); _ = t.modifiersChanged(alone: false, none: true, at: 0.1)
    _ = t.modifiersChanged(alone: true, none: false, at: 0.2); t.reset(); let typed = t.modifiersChanged(alone: false, none: true, at: 0.3)
    // A tap, then Shift held for a drag.
    _ = t.modifiersChanged(alone: true, none: false, at: 1); _ = t.modifiersChanged(alone: false, none: true, at: 1.1); _ = t.modifiersChanged(alone: true, none: false, at: 1.2)
    return !typed && !t.modifiersChanged(alone: false, none: true, at: 3)
}

// Clipboard
func clip(_ s: String, app: String = "Notes", _ kind: Clip.Kind = .text) -> Clip { Clip(kind: kind, text: s, app: nil, appName: app, date: Date()) }
await check("copying again moves it to the top and keeps its pin") {
    var h = ClipHistory(); h.add(clip("one")); h.add(clip("two")); h.togglePin(h.items[1].id); h.add(clip("three")); h.add(clip("one"))
    return h.items.map(\.text) == ["one", "three", "two"] && h.items[0].pinned
}
await check("old items go, pinned ones stay") {
    var h = ClipHistory(); h.add(clip("keep")); h.togglePin(h.items[0].id)
    for i in 0..<250 { h.add(clip("item \(i)")) }
    for i in 0..<60 { h.add(clip("Picture", app: "\(i)", .image)) }
    let full = h; h.clear()
    return full.items.count <= ClipHistory.limit + 1 && full.items.filter { $0.kind == .image }.count == ClipHistory.limit / 5 && full.items.contains { $0.text == "keep" } && h.items.map(\.text) == ["keep"]
}
await check("search looks at text and app names") {
    var h = ClipHistory(); h.add(clip("Gate opens at 18:45")); h.add(clip("River Street", app: "Mail")); h.add(clip("gate code", app: "Mail")); h.togglePin(h.items[2].id)
    return h.find("GATE").map(\.text) == ["Gate opens at 18:45", "gate code"] && h.find("mail gate").count == 1 && h.find("").count == 3 && h.find("zzz").isEmpty
}
await check("limits: how many, how long, and pinned ones stay") {
    var h = ClipHistory()
    for i in 0..<60 { var c = clip("n\(i)"); c.date = Date().addingTimeInterval(Double(i - 60) * 3600); h.add(c, limit: 500) }
    h.togglePin(h.items.last!.id)
    var few = h, recent = h
    few.trim(limit: 50); recent.trim(limit: 500, before: Date().addingTimeInterval(-10.5 * 3600))
    return h.items.count == 60 && few.items.count == 51 && few.items.last?.text == "n0" && recent.items.count == 11 && recent.items.last?.text == "n0"
}
await check("passwords are never kept") { ClipHistory.isPrivate(["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]) && !ClipHistory.isPrivate(["public.utf8-plain-text"]) }
await check("shortcuts are saved and read back") {
    let all: [Trigger] = [.none, .twice(.shift), .twice(.command), .keys(code: 9, holding: [.command, .option], label: "V"), .keys(code: 122, holding: [], label: "F1"), .keys(code: 49, holding: [.control], label: "Space")]
    return all.allSatisfy { Trigger($0.saved) == $0 } && ["", "twice", "twice fn", "keys", "keys x shift A", "keys 9 fn V", "other"].allSatisfy { Trigger($0) == nil }
        && all[3].short == "⌥⌘V" && all[3].caps == ["⌥", "⌘", "V"] && all[1].short == "⇧ twice" && all[1].spoken == "Shift twice"
}
await check("shortcuts that would get in the way are refused") {
    func p(_ h: Set<HoldKey>, _ l: String) -> Bool { Trigger.keys(code: 0, holding: h, label: l).problem != nil }
    return p([], "A") && p([.shift], "A") && p([.command], "C") && p([], "F") && !p([], "F5") && !p([.option], "Space") && !p([.shift, .command], "V") && Trigger.twice(.shift).problem == nil
}
await check("titles and colours") {
    clip("\n\n  Hello there \nmore").title == "Hello there" && clip("/a/b.png\n/c/d.pdf", app: "Finder", .files).title == "b.png and 1 more" && clip("#E5447C").colour.map { abs($0.0 - 229.0 / 255) < 0.001 } == true && clip("#hello!").colour == nil
}
await check("newer versions are noticed") {
    func v(_ s: String) -> Version { Version(s)! }
    return v("0.2.10") > v("0.2.9") && v("v1.0") > v("0.9.9") && v("0.2") == v("0.2.0") && v("v0.2.1").description == "0.2.1" && !(v("0.2.1") > v("0.2.1"))
        && ["", "v", "1..2", "1.2-beta", "1.2.3.4.5", "../x", "1.٣", "-1.0", "1.2/../..", "999999999"].allSatisfy { Version($0) == nil }
}
await check("GitHub's answer is read with care") {
    func read(_ s: String) -> String? { Release.version(in: Data(s.utf8))?.description }
    return read(#"{"tag_name":"v0.3.0","draft":false,"prerelease":false,"html_url":"https://elsewhere.example"}"#) == "0.3.0" && Release.page(Version("0.3")!).host == "github.com"
        && [#"{"tag_name":"v0.3.0","prerelease":true}"#, #"{"tag_name":"v0.3.0/../evil"}"#, #"{"message":"rate limit"}"#, "<html>", ""].allSatisfy { read($0) == nil }
}
await check("only a genuine update is accepted") {
    let mine = Curve25519.Signing.PrivateKey(), other = Curve25519.Signing.PrivateKey(), key = mine.publicKey.rawRepresentation.base64EncodedString()
    let zip = Data("an app".utf8), v = Version("0.3.0")!
    func sign(_ k: Curve25519.Signing.PrivateKey, _ v: Version, _ zip: Data) -> Data { Data((try! k.signature(for: Release.message(v, zip)).base64EncodedString() + "\n").utf8) }
    return Release.genuine(zip, sign(mine, v, zip), v, key: key)
        && !Release.genuine(Data("another".utf8), sign(mine, v, zip), v, key: key)          // changed
        && !Release.genuine(zip, sign(mine, Version("0.2.9")!, zip), v, key: key)           // an old one under a new number
        && !Release.genuine(zip, sign(other, v, zip), v, key: key)                          // somebody else's
        && !Release.genuine(zip, sign(mine, v, zip), v) && !Release.genuine(zip, Data(), v, key: key) && !Release.genuine(zip, Data("nonsense".utf8), v, key: key)
}
try? FileManager.default.removeItem(at: folder)
print(failures == 0 ? "All checks passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
