import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum GIFSize: String, CaseIterable, Sendable {
    case small = "Small", medium = "Medium", large = "Large"
    var pixels: Double { switch self { case .small: 320; case .medium: 480; case .large: 720 } }
    var fps: Double { switch self { case .small: 10; case .medium: 12; case .large: 15 } }
}

public enum VideoFormat: String, CaseIterable, Sendable {
    case mp4 = "MP4", mov = "MOV"
    var type: AVFileType { self == .mp4 ? .mp4 : .mov }
    var ext: String { rawValue.lowercased() }
    init(alike url: URL) { self = url.pathExtension.lowercased() == "mp4" ? .mp4 : .mov }
}

public enum VideoEdits {
    public static let maxGIFSeconds = 15.0

    public static func duration(_ url: URL) async throws -> Double {
        let seconds = try await AVURLAsset(url: url).load(.duration).seconds
        guard seconds.isFinite, seconds > 0 else { throw EditError("Couldn’t read this video") }
        return seconds
    }

    public static func trim(_ url: URL, from start: Double, to end: Double) async throws -> URL {
        guard end > start else { throw EditError("The end has to come after the start") }
        let box = VideoFormat(alike: url), range = CMTimeRange(start: time(start), end: time(end))
        return try await Output.save(for: url, suffix: "trimmed", ext: box.ext) { try await export(AVURLAsset(url: url), AVAssetExportPresetHighestQuality, to: $0, as: box.type, range: range) }
    }

    private static func export(_ asset: AVAsset, _ preset: String, to out: URL, as type: AVFileType, range: CMTimeRange? = nil) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { throw EditError("Joindow can’t do that with this video") }
        if let range { session.timeRange = range }
        // Keeps voices sounding like themselves when the speed changes.
        session.audioTimePitchAlgorithm = .spectral
        session.shouldOptimizeForNetworkUse = true
        if #available(macOS 15, *) { return try await session.export(to: out, as: type) }
        session.outputURL = out
        session.outputFileType = type
        await session.export()
        if session.status != .completed { throw session.error ?? EditError("Couldn’t save the video") }
    }
    /// Copies the picture and sound as they are when the new file can hold them, which is quick and loses nothing.
    private static func exportKeeping(_ asset: AVAsset, to out: URL, as type: AVFileType) async throws {
        let same = await AVAssetExportSession.compatibility(ofExportPreset: AVAssetExportPresetPassthrough, with: asset, outputFileType: type)
        if same, (try? await export(asset, AVAssetExportPresetPassthrough, to: out, as: type)) != nil { return }
        try? FileManager.default.removeItem(at: out)
        try await export(asset, AVAssetExportPresetHighestQuality, to: out, as: type)
    }

    public static func convert(_ url: URL, to format: VideoFormat) async throws -> URL {
        try await Output.save(for: url, ext: format.ext) { try await exportKeeping(AVURLAsset(url: url), to: $0, as: format.type) }
    }

    /// The tracks of a video in one that can be changed.
    private static func copy(_ url: URL, sound: Bool) async throws -> AVMutableComposition {
        let asset = AVURLAsset(url: url), length = try await asset.load(.duration), out = AVMutableComposition()
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw EditError("There’s no picture in this file") }
        for track in [video] + (sound ? try await asset.loadTracks(withMediaType: .audio) : []) {
            guard let to = out.addMutableTrack(withMediaType: track.mediaType, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw EditError("Couldn’t read this video") }
            let own = try await track.load(.timeRange), range = own.intersection(CMTimeRange(start: .zero, duration: length))
            try to.insertTimeRange(range, of: track, at: range.start)
            if track.mediaType == .video { to.preferredTransform = try await track.load(.preferredTransform) }   // keeps phone videos upright
        }
        return out
    }

    public static func changeSpeed(_ url: URL, to speed: Double) async throws -> URL {
        let edit = try await copy(url, sound: true), length = edit.duration, box = VideoFormat(alike: url)
        edit.scaleTimeRange(CMTimeRange(start: .zero, duration: length), toDuration: CMTimeMultiplyByFloat64(length, multiplier: 1 / speed))
        return try await Output.save(for: url, suffix: speed < 1 ? "slow" : "fast", ext: box.ext) { try await export(edit, AVAssetExportPresetHighestQuality, to: $0, as: box.type) }
    }

    public static func removeSound(_ url: URL) async throws -> URL {
        guard try await !AVURLAsset(url: url).loadTracks(withMediaType: .audio).isEmpty else { throw EditError("This video has no sound") }
        let edit = try await copy(url, sound: false), box = VideoFormat(alike: url)
        return try await Output.save(for: url, suffix: "silent", ext: box.ext) { try await exportKeeping(edit, to: $0, as: box.type) }
    }

    public static func justSound(_ url: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else { throw EditError("This video has no sound") }
        return try await Output.save(for: url, ext: "m4a") { try await export(asset, AVAssetExportPresetAppleM4A, to: $0, as: .m4a) }
    }

    /// The picture at one moment. `longest` limits its size, for showing it.
    public static func picture(_ url: URL, at seconds: Double, longest: Double? = nil) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        if let longest { generator.maximumSize = CGSize(width: longest, height: longest) }
        generator.requestedTimeToleranceBefore = longest == nil ? .zero : time(0.1)
        generator.requestedTimeToleranceAfter = longest == nil ? .zero : time(0.1)
        // The very end of a video has no picture any more.
        return try await generator.image(at: time(max(0, min(seconds, try await duration(url) - 0.05)))).image
    }
    public static func savePicture(_ url: URL, at seconds: Double) async throws -> URL {
        let image = try await picture(url, at: seconds)
        return try await Output.save(for: url, suffix: "picture", ext: "png") { try PhotoEdits.write(image, to: $0, type: .png) }
    }

    public static func makeGIF(_ url: URL, from start: Double, to end: Double, size: GIFSize) async throws -> URL {
        let length = min(end - start, maxGIFSeconds)
        guard length > 0 else { throw EditError("The end has to come after the start") }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: size.pixels, height: size.pixels)
        generator.requestedTimeToleranceBefore = time(0.5 / size.fps)
        generator.requestedTimeToleranceAfter = time(0.5 / size.fps)
        let count = max(1, Int(length * size.fps))
        return try await Output.save(for: url, ext: "gif") { out in
            guard let gif = CGImageDestinationCreateWithURL(out as CFURL, UTType.gif.identifier as CFString, count, nil) else { throw EditError("Couldn’t make the GIF") }
            CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            let frame = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / size.fps]] as CFDictionary
            for i in 0..<count {
                try Task.checkCancellation()
                CGImageDestinationAddImage(gif, try await generator.image(at: time(start + Double(i) / size.fps)).image, frame)
            }
            guard CGImageDestinationFinalize(gif) else { throw EditError("Couldn’t make the GIF") }
        }
    }

    /// Re-encodes to land under a size, trying again with a lower bitrate and a smaller picture if it’s over.
    public static func compress(_ url: URL, underMB target: Double) async throws -> URL {
        let limit = target * 1_000_000
        guard Double(Output.size(of: url)) > limit else { throw EditError("This video is already under \(Int(target)) MB") }
        let seconds = try await duration(url)
        return try await Output.save(for: url, suffix: "small", ext: "mp4") { out in
            var bits = limit * 8 * 0.92, shrink = 1.0
            for _ in 0..<3 {
                try? FileManager.default.removeItem(at: out)
                try await encode(url, to: out, bitsPerSecond: bits / seconds, shrink: shrink)
                let got = Double(Output.size(of: out))
                if got <= limit { return }
                bits *= max(0.6, limit / got * 0.95)
                shrink *= max(0.25, (limit / got).squareRoot() * 0.85)
            }
            throw EditError("Couldn’t get this video under \(Int(target)) MB")
        }
    }

    private static func encode(_ url: URL, to out: URL, bitsPerSecond: Double, shrink: Double) async throws {
        let asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw EditError("There’s no picture in this file") }
        let audio = try await asset.loadTracks(withMediaType: .audio).first
        let audioRate = audio == nil ? 0.0 : 96_000
        let videoRate = bitsPerSecond - audioRate
        guard videoRate > 120_000 else { throw EditError("This video is too long for that size. Trim it first") }

        let (natural, transform) = try await video.load(.naturalSize, .preferredTransform)
        let longest = videoRate < 1_200_000 ? 854.0 : videoRate < 4_000_000 ? 1280 : 1920
        let scale = min(1, longest / max(natural.width, natural.height)) * shrink
        let even = { (v: Double) in max(2, Int(v * scale / 2) * 2) }

        let reader = try AVAssetReader(asset: asset), writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        var pairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = []

        let frames = AVAssetReaderTrackOutput(track: video, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        let picture = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: even(natural.width), AVVideoHeightKey: even(natural.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Int(videoRate)],
        ])
        picture.transform = transform
        pairs.append((frames, picture))
        if let audio {
            let pcm = AVAssetReaderTrackOutput(track: audio, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: 2, AVSampleRateKey: 44_100])
            let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 2, AVSampleRateKey: 44_100, AVEncoderBitRateKey: Int(audioRate)])
            pairs.append((pcm, sound))
        }
        for (output, input) in pairs {
            input.expectsMediaDataInRealTime = false
            guard reader.canAdd(output), writer.canAdd(input) else { throw EditError("Can’t compress this kind of video") }
            reader.add(output); writer.add(input)
        }
        guard reader.startReading() else { throw reader.error ?? EditError("Couldn’t read this video") }
        guard writer.startWriting() else { throw writer.error ?? EditError("Couldn’t save the video") }
        writer.startSession(atSourceTime: .zero)

        await withTaskGroup(of: Void.self) { group in
            for (output, input) in pairs { group.addTask { await pump(output, input) } }
        }
        if reader.status == .failed || writer.status == .failed {
            reader.cancelReading(); writer.cancelWriting()
            throw reader.error ?? writer.error ?? EditError("Couldn’t compress this video")
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? EditError("Couldn’t save the video") }
    }

    private static func pump(_ output: AVAssetReaderOutput, _ input: AVAssetWriterInput) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            var finished = false
            input.requestMediaDataWhenReady(on: DispatchQueue(label: "joindow.pump")) {
                while !finished, input.isReadyForMoreMediaData {
                    if let sample = output.copyNextSampleBuffer(), input.append(sample) { continue }
                    finished = true
                    input.markAsFinished()
                    done.resume()
                }
            }
        }
    }

    private static func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 600) }
}
