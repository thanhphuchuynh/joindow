import AppKit
import CoreImage
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

public enum PhotoFormat: String, CaseIterable, Sendable {
    // macOS can read WebP but has no built-in way to write it.
    case png = "PNG", jpeg = "JPEG", heic = "HEIC"
    var type: UTType { switch self { case .png: .png; case .jpeg: .jpeg; case .heic: .heic } }
    var ext: String { switch self { case .png: "png"; case .jpeg: "jpg"; case .heic: "heic" } }
}

/// How much detail a smaller copy keeps.
public enum Quality: String, CaseIterable, Sendable {
    case best = "Best", balanced = "Balanced", smallest = "Smallest"
    /// For photos: the longest side, and how closely the picture is kept.
    var longest: Int { switch self { case .best: 6000; case .balanced: 3200; case .smallest: 1800 } }
    var photo: Double { switch self { case .best: 0.75; case .balanced: 0.6; case .smallest: 0.45 } }
    /// For the pictures inside a PDF.
    var dpi: Int { switch self { case .best: 200; case .balanced: 150; case .smallest: 100 } }
    var jpeg: Double { switch self { case .best: 0.75; case .balanced: 0.6; case .smallest: 0.45 } }
}

public enum PhotoEdits {
    public static func convert(_ url: URL, to format: PhotoFormat) async throws -> URL {
        let image = try load(url)
        return try await Output.save(for: url, ext: format.ext) { try write(image, to: $0, type: format.type) }
    }

    public static func resize(_ url: URL, percent: Int) async throws -> URL {
        let image = try load(url, scale: Double(percent) / 100)
        return try await saveAlike(image, url, suffix: "\(percent)%")
    }

    /// Saves in the photo's own format, or as a PNG when macOS can't write that.
    private static func saveAlike(_ image: CGImage, _ url: URL, suffix: String) async throws -> URL {
        let writable = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        let type = UTType(filenameExtension: url.pathExtension) ?? .png
        let keep = writable.contains(type.identifier) && type != .gif
        return try await Output.save(for: url, suffix: suffix, ext: keep ? nil : "png") {
            try write(image, to: $0, type: keep ? type : .png)
        }
    }

    /// A lighter copy that looks much the same.
    public static func shrink(_ url: URL, quality: Quality) async throws -> URL {
        let full = try load(url), scale = min(1, Double(quality.longest) / Double(max(full.width, full.height)))
        let image = scale < 1 ? try load(url, scale: scale) : full, before = Output.size(of: url)
        let clear = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) && hasClearParts(image)
        let heic = clear || ["heic", "heif"].contains(url.pathExtension.lowercased())
        return try await Output.save(for: url, suffix: "small", ext: heic ? "heic" : "jpg") {
            try write(image, to: $0, type: heic ? .heic : .jpeg, quality: quality.photo)
            guard Output.size(of: $0) < before else { throw EditError("This photo is already as small as Joindow can make it") }
        }
    }

    /// `part` is counted from the top left, from 0 to 1.
    public static func crop(_ url: URL, to part: CGRect) async throws -> URL {
        let image = try load(url), w = CGFloat(image.width), h = CGFloat(image.height)
        let box = CGRect(x: (part.minX * w).rounded(), y: (part.minY * h).rounded(), width: max(1, (part.width * w).rounded()), height: max(1, (part.height * h).rounded()))
        guard let cut = image.cropping(to: box) else { throw EditError("Couldn’t crop this photo") }
        return try await saveAlike(cut, url, suffix: "cropped")
    }

    /// A copy without where, when and with what it was taken. Copies never keep that, so this only has to save one.
    public static func hideDetails(_ url: URL) async throws -> URL { try await saveAlike(try load(url), url, suffix: "to share") }

    /// The same, with faces blurred, and how many. It can miss one, so say how many it found.
    public static func blurFaces(_ url: URL) async throws -> (url: URL, count: Int) {
        let image = try load(url), faces = try findFaces(image)
        guard !faces.isEmpty else { throw EditError("No faces found in this photo") }
        return (try await saveAlike(try blur(faces, in: image), url, suffix: "to share"), faces.count)
    }

    /// Looks at the whole photo, then at overlapping parts of it, because small faces are easily missed in a large picture.
    private static func findFaces(_ image: CGImage) throws -> [CGRect] {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        var parts = [CGRect(x: 0, y: 0, width: w, height: h)], found: [CGRect] = []
        if min(w, h) >= 500 { for n in max(w, h) > 2500 ? [2, 3] : [2] { let k = CGFloat(n), size = CGSize(width: w / k * 1.3, height: h / k * 1.3); for i in 0..<n { for j in 0..<n { parts.append(CGRect(origin: CGPoint(x: min(CGFloat(i) * w / k, w - size.width).rounded(), y: min(CGFloat(j) * h / k, h - size.height).rounded()), size: size).integral.intersection(parts[0])) } } } }
        func same(_ a: CGRect, _ b: CGRect) -> Bool { let both = a.intersection(b); return both.width * both.height > 0.3 * min(a.width * a.height, b.width * b.height) }
        for part in parts {
            guard let piece = image.cropping(to: part) else { continue }
            let request = VNDetectFaceRectanglesRequest()
            try VNImageRequestHandler(cgImage: piece).perform([request])
            for r in request.results ?? [] {
                // Vision counts from the bottom left, cropping from the top left.
                let face = VNImageRectForNormalizedRect(r.boundingBox, piece.width, piece.height).offsetBy(dx: part.minX, dy: h - part.maxY)
                if let i = found.firstIndex(where: { same($0, face) }) { found[i] = found[i].union(face) } else { found.append(face) }
            }
        }
        return found
    }

    /// Turns faces into large squares and then blurs those, so there's nothing left to bring back.
    private static func blur(_ faces: [CGRect], in image: CGImage) throws -> CGImage {
        let whole = CIImage(cgImage: image)
        var out = whole
        for face in faces {
            let box = face.insetBy(dx: -face.width * 0.22, dy: -face.height * 0.3), side = max(face.width, face.height)
            let blurred = whole.clampedToExtent().applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: max(4, side / 4), kCIInputCenterKey: CIVector(x: box.midX, y: box.midY)]).applyingGaussianBlur(sigma: side / 14).cropped(to: whole.extent)
            // A soft-edged oval, stretched from a circle.
            let r = 100.0, circle = CIFilter(name: "CIRadialGradient", parameters: ["inputCenter": CIVector(x: 0, y: 0), "inputRadius0": r * 0.88, "inputRadius1": r, "inputColor0": CIColor.white, "inputColor1": CIColor.clear])!.outputImage!
            let oval = circle.transformed(by: CGAffineTransform(scaleX: box.width / 2 / r, y: box.height / 2 / r).concatenating(CGAffineTransform(translationX: box.midX, y: box.midY))).cropped(to: whole.extent)
            out = blurred.applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: out, kCIInputMaskImageKey: oval])
        }
        guard let done = CIContext().createCGImage(out, from: whole.extent, format: .RGBA8, colorSpace: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!) else { throw EditError("Couldn’t blur the faces") }
        return done
    }

    /// One page in the photo's shape.
    public static func makePDF(_ url: URL) async throws -> URL {
        let image = try load(url), scale = 842 / CGFloat(max(image.width, image.height)), size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        let options: [PDFPage.ImageInitializationOption: Any] = [.mediaBox: CGRect(origin: .zero, size: size), .compressionQuality: 0.85]
        guard let page = PDFPage(image: NSImage(cgImage: image, size: size), options: options) else { throw EditError("Couldn’t make the PDF") }
        let doc = PDFDocument()
        doc.insert(page, at: 0)
        return try await Output.save(for: url, ext: "pdf") { guard doc.write(to: $0) else { throw EditError("Couldn’t save the PDF") } }
    }

    public static func removeBackground(_ url: URL) async throws -> URL {
        let handler = VNImageRequestHandler(cgImage: try load(url))
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])
        guard let result = request.results?.first, !result.allInstances.isEmpty else {
            throw EditError("No clear subject in this photo")
        }
        let buffer = try result.generateMaskedImage(ofInstances: result.allInstances, from: handler, croppedToInstancesExtent: false)
        let ci = CIImage(cvPixelBuffer: buffer)
        guard let image = CIContext().createCGImage(ci, from: ci.extent) else { throw EditError("Couldn’t cut out the subject") }
        return try await Output.save(for: url, suffix: "cutout", ext: "png") { try write(image, to: $0, type: .png) }
    }

    public static func text(in url: URL) async throws -> String {
        let words = try words(in: try load(url))
        guard !words.isEmpty else { throw EditError("No words found in this photo") }
        return words
    }
    static func words(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// Loads the image upright, optionally scaled down.
    static func load(_ url: URL, scale: Double = 1) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int
        else { throw EditError("Couldn’t open this photo") }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int((Double(max(w, h)) * scale).rounded())),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw EditError("Couldn’t open this photo") }
        return image
    }

    static func write(_ image: CGImage, to url: URL, type: UTType, quality: Double = 0.9) throws {
        let image = type == .jpeg ? try onWhite(image) : image
        guard let out = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { throw EditError("Can’t save that format") }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(out) else { throw EditError("Couldn’t save the photo") }
    }

    /// Many screenshots could be see-through but aren't. Looking at a small copy is enough.
    private static func hasClearParts(_ image: CGImage) -> Bool {
        let side = 64
        var bytes = [UInt8](repeating: 0, count: side * side)
        return bytes.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return true }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return raw.contains { $0 < 250 }
        }
    }

    /// JPEG has no transparency, so clear areas become white instead of black.
    private static func onWhite(_ image: CGImage) throws -> CGImage {
        if [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) { return image }
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw EditError("Couldn’t convert this photo") }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(rect)
        ctx.draw(image, in: rect)
        guard let flat = ctx.makeImage() else { throw EditError("Couldn’t convert this photo") }
        return flat
    }
}
