import Foundation
import PDFKit
import Quartz

public enum PDFEdits {
    public static func combine(_ url: URL, with others: [URL]) async throws -> URL {
        let result = PDFDocument()
        // PDFKit pages stop drawing once their document is gone, so hold on to every document until the save.
        let docs = try ([url] + others).map(open)
        for doc in docs {
            for i in 0..<doc.pageCount {
                if let page = doc.page(at: i)?.copy() as? PDFPage { result.insert(page, at: result.pageCount) }
            }
        }
        return try await Output.save(for: url, suffix: "combined") { out in
            guard withExtendedLifetime(docs, { result.write(to: out) }) else { throw EditError("Couldn’t save the PDF") }
        }
    }

    /// Recompresses the images inside with a Quartz filter. Text stays text.
    /// PDFKit's own .optimizeImagesForScreenOption made files no smaller on macOS 27.
    public static func shrink(_ url: URL, quality: Quality) async throws -> URL {
        let doc = try open(url), before = Output.size(of: url)
        guard let filter = QuartzFilter(properties: [
            "Name": "Joindow", "FilterType": 1, "Domains": ["Applications": true, "Printing": true],
            "FilterData": ["ColorSettings": ["ImageSettings": [
                "Compression Quality": quality.jpeg, "ImageCompression": "ImageJPEGCompress",
                "ImageScaleSettings": ["ImageResolution": quality.dpi, "ImageScaleInterpolate": true],
            ]]],
        ]) else { throw EditError("Couldn’t shrink this PDF") }
        return try await Output.save(for: url, suffix: "small") {
            guard doc.write(to: $0, withOptions: [PDFDocumentWriteOption(rawValue: "QuartzFilter"): filter]) else { throw EditError("Couldn’t save the PDF") }
            guard Output.size(of: $0) < before else { throw EditError("This PDF is already as small as Joindow can make it") }
        }
    }

    public static func addPassword(_ url: URL, password: String) async throws -> URL {
        guard !password.isEmpty else { throw EditError("Type a password first") }
        let doc = try open(url)
        return try await Output.save(for: url, suffix: "locked") {
            guard doc.write(to: $0, withOptions: [.userPasswordOption: password, .ownerPasswordOption: password]),
                  PDFDocument(url: $0)?.isLocked == true else { throw EditError("Couldn’t lock the PDF") }
        }
    }

    /// Reads "1-3, 5" as page numbers, in that order. Nil if it isn't clear or a page doesn't exist.
    public static func pages(_ text: String, of count: Int) -> [Int]? {
        var out: [Int] = []
        for part in text.split(whereSeparator: { ",;".contains($0) }).map({ $0.trimmingCharacters(in: .whitespaces) }) where !part.isEmpty {
            let ends = part.split(omittingEmptySubsequences: false, whereSeparator: { "-–".contains($0) }).map { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard ends.count <= 2, let a = ends.first ?? nil, let b = ends.last ?? nil, (1...max(1, count)).contains(a), (1...max(1, count)).contains(b) else { return nil }
            out += a <= b ? Array(a...b) : Array((b...a).reversed())
        }
        return out.isEmpty ? nil : out
    }
    public static func count(_ url: URL) -> Int { PDFDocument(url: url).map { $0.isLocked ? 0 : $0.pageCount } ?? 0 }

    public static func pick(_ url: URL, pages text: String) async throws -> URL {
        let doc = try open(url)
        guard let pages = pages(text, of: doc.pageCount) else { throw EditError("Type pages like 1-3, 5. This PDF has \(doc.pageCount)") }
        return try await Output.save(for: url, suffix: "pages") { try write(pages.map { $0 - 1 }, of: doc, to: $0) }
    }

    /// Every page as a PDF of its own, in a folder.
    public static func split(_ url: URL) async throws -> URL {
        let doc = try open(url)
        guard doc.pageCount > 1 else { throw EditError("This PDF has only one page") }
        return try await Output.saveFolder(for: url, suffix: "pages", ext: "pdf", count: doc.pageCount) { try write([$0], of: doc, to: $1) }
    }

    private static func write(_ pages: [Int], of doc: PDFDocument, to url: URL) throws {
        let part = PDFDocument()
        for i in pages { if let page = doc.page(at: i)?.copy() as? PDFPage { part.insert(page, at: part.pageCount) } }
        guard withExtendedLifetime(doc, { part.pageCount == pages.count && part.write(to: url) }) else { throw EditError("Couldn’t save the PDF") }
    }

    public static func rotate(_ url: URL, by degrees: Int) async throws -> URL {
        let doc = try open(url)
        for i in 0..<doc.pageCount { if let page = doc.page(at: i) { page.rotation = ((page.rotation + degrees) % 360 + 360) % 360 } }
        return try await Output.save(for: url, suffix: "turned") { guard doc.write(to: $0) else { throw EditError("Couldn’t save the PDF") } }
    }

    /// The words in it. A scan has none of its own, so those are read from the picture.
    public static func text(in url: URL) async throws -> String {
        let doc = try open(url)
        guard doc.allowsCopying else { throw EditError("This PDF doesn’t allow copying its text") }
        if let words = doc.string?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty { return words }
        var out: [String] = []
        for i in 0..<min(doc.pageCount, 100) { if let page = doc.page(at: i), case let words = try PhotoEdits.words(in: draw(page, dpi: 200)), !words.isEmpty { out.append(words) } }
        guard !out.isEmpty else { throw EditError("No words found in this PDF") }
        return out.joined(separator: "\n\n")
    }

    /// One picture for each page: a folder of them, or a single file for a single page.
    public static func pictures(_ url: URL, as format: PhotoFormat) async throws -> URL {
        let doc = try open(url)
        func save(_ i: Int, _ out: URL) throws {
            guard let page = doc.page(at: i) else { throw EditError("Couldn’t read page \(i + 1)") }
            try PhotoEdits.write(try draw(page, dpi: 200), to: out, type: format.type)
        }
        if doc.pageCount == 1 { return try await Output.save(for: url, ext: format.ext) { try save(0, $0) } }
        return try await Output.saveFolder(for: url, suffix: "pictures", ext: format.ext, count: doc.pageCount, save)
    }

    private static func draw(_ page: PDFPage, dpi: CGFloat) throws -> CGImage {
        let box = page.bounds(for: .cropBox), turned = page.rotation % 180 != 0, size = turned ? CGSize(width: box.height, height: box.width) : box.size
        // Very large pages, such as posters, stay within reason.
        let scale = min(dpi / 72, 8000 / max(size.width, size.height, 1))
        guard let ctx = CGContext(data: nil, width: max(1, Int(size.width * scale)), height: max(1, Int(size.height * scale)), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw EditError("Couldn’t draw this page") }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: ctx)
        guard let image = ctx.makeImage() else { throw EditError("Couldn’t draw this page") }
        return image
    }

    private static func open(_ url: URL) throws -> PDFDocument {
        guard let doc = PDFDocument(url: url) else { throw EditError("Couldn’t open \(url.lastPathComponent)") }
        guard !doc.isLocked else { throw EditError("\(url.lastPathComponent) needs its password first") }
        return doc
    }
}
