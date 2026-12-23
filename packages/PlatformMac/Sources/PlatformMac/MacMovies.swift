import AVFoundation
import PlatformServices

private extension PlatformMovieTime {
    init(_ time: CMTime) { self.init(ticks: time.value, timescale: time.timescale) }
    var native: CMTime { CMTime(value: ticks, timescale: timescale) }
}

private extension PlatformMovieRange {
    init(_ range: CMTimeRange) { self.init(start: .init(range.start), end: .init(range.end)) }
    var native: CMTimeRange { CMTimeRange(start: start.native, end: end.native) }
}

private extension AVAsset {
    func picture(at seconds: Double, maximumSize: CGSize, composition: AVVideoComposition?) -> PlatformImage? {
        let generator = AVAssetImageGenerator(asset: self)
        generator.appliesPreferredTrackTransform = composition == nil
        generator.videoComposition = composition
        generator.maximumSize = maximumSize
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)
        return (try? generator.copyCGImage(at: CMTime(seconds: seconds, preferredTimescale: 600), actualTime: nil)).map { PlatformImage($0) }
    }
}

public final class MacMovies: PlatformMovies {
    public init() {}

    public func file(_ url: URL) -> PlatformMovieFile { MacMovieFile(url: url) }

    public func movie(_ edit: PlatformMovieEdit) -> PlatformMovie? {
        let asset = AVMutableComposition()
        var sources: [URL: AVURLAsset] = [:]
        func add(_ clips: [PlatformMovieEdit.Clip], _ type: AVMediaType) -> AVMutableCompositionTrack? {
            guard let output = asset.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
            for clip in clips {
                let source = sources[clip.url] ?? AVURLAsset(url: clip.url)
                sources[clip.url] = source
                guard let track = source.track(withTrackID: clip.track),
                      (try? output.insertTimeRange(clip.source.native, of: track, at: clip.position.native)) != nil else {
                    asset.removeTrack(output)
                    return nil
                }
            }
            return output
        }
        var tracks: [CMPersistentTrackID] = []
        for clips in edit.video {
            guard let track = add(clips, .video) else { return nil }
            if let transform = edit.transform { track.preferredTransform = transform.native }
            tracks.append(track.trackID)
        }
        var sounds: [MacMovie.Volume] = []
        for sound in edit.audio {
            if let track = add(sound.clips, .audio) {
                sounds.append((track, sound.sound))
            } else if sound.isRequired {
                return nil
            }
        }
        return Self.pictures(edit, of: asset, tracks: tracks).map { MacMovie(asset: asset, pictures: $0, edit: edit, sounds: sounds) }
    }

    public func movie(_ file: PlatformMovieFile, _ edit: PlatformMovieEdit) -> PlatformMovie? {
        let asset = (file as? MacMovieFile)?.asset ?? AVURLAsset(url: file.url)
        guard let pictures = Self.pictures(edit, of: asset, tracks: []) else { return nil }
        return MacMovie(asset: asset, pictures: pictures, edit: edit,
                        sounds: asset.tracks(withMediaType: .audio).map { ($0, .original(volume: 1)) })
    }

    private static func pictures(_ edit: PlatformMovieEdit, of asset: AVAsset, tracks: [CMPersistentTrackID]) -> AVVideoComposition? {
        let result: AVMutableVideoComposition
        switch edit.pictures {
        case let .filter(render):
            result = AVMutableVideoComposition.pictures(of: asset) { render($0, PlatformMovieTime($1)) }
        case let .scenes(scenes):
            guard !scenes.isEmpty, scenes.allSatisfy({ $0.tracks.allSatisfy(tracks.indices.contains) }) else { return nil }
            result = AVMutableVideoComposition()
            result.customVideoCompositorClass = MacVideoCompositor.self
            result.instructions = scenes.map { scene in
                MacVideoInstruction(timeRange: scene.range.native, trackIDs: scene.tracks.map { tracks[$0] }) { time, frames in
                    scene.render(PlatformMovieTime(time)) { frames(tracks[$0]) }
                }
            }
        }
        if let size = edit.size { result.renderSize = size }
        if let rate = edit.framesPerSecond { result.frameDuration = CMTime(value: 1, timescale: rate) }
        return result
    }

    public func write(_ still: PlatformStillMovie, to url: URL, completed: @escaping (Bool) -> Void) -> PlatformMovieExport? {
        MacStillMovieWriter(still, url: url, completed: completed)
    }
}

private extension AffineTransform {
    var native: CGAffineTransform { CGAffineTransform(a: m11, b: m12, c: m21, d: m22, tx: tX, ty: tY) }
}

final class MacMovieFile: PlatformMovieFile {
    let url: URL
    let asset: AVURLAsset
    private(set) lazy var video = asset.tracks(withMediaType: .video).first.map(Self.track)
    private(set) lazy var audio = asset.tracks(withMediaType: .audio).map(Self.track)

    init(url: URL) {
        self.url = url
        self.asset = AVURLAsset(url: url)
    }

    var duration: Double { asset.duration.seconds }
    var title: String? { asset.commonMetadata.first { $0.commonKey == .commonKeyTitle }?.stringValue }

    func frame(at seconds: Double, maximumSize: CGSize) -> PlatformImage? {
        asset.picture(at: seconds, maximumSize: maximumSize, composition: nil)
    }

    func readSound(sampleRate: Int, _ body: (_ samples: [UInt8], _ seconds: Double) -> Void) {
        guard let track = asset.tracks(withMediaType: .audio).first, let reader = try? AVAssetReader(asset: asset) else { return }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
        ])
        guard reader.canAdd(output) else { return }
        reader.add(output)
        guard reader.startReading() else { return }
        while let sample = output.copyNextSampleBuffer(), let data = CMSampleBufferGetDataBuffer(sample) {
            var bytes = [UInt8](repeating: 0, count: CMBlockBufferGetDataLength(data) / 2 * 2)
            guard !bytes.isEmpty,
                  CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: bytes.count, destination: &bytes) == noErr else { continue }
            body(bytes, CMSampleBufferGetPresentationTimeStamp(sample).seconds)
        }
    }

    private static func track(_ track: AVAssetTrack) -> PlatformMovieTrack {
        let transform = track.preferredTransform
        return PlatformMovieTrack(id: track.trackID, range: .init(track.timeRange), size: track.naturalSize,
            transform: AffineTransform(m11: transform.a, m12: transform.b, m21: transform.c, m22: transform.d, tX: transform.tx, tY: transform.ty))
    }
}

final class MacMovie: PlatformMovie {
    typealias Volume = (track: AVAssetTrack, sound: PlatformMovieEdit.Sound)

    private let asset: AVAsset
    private let pictures: AVVideoComposition
    private let edit: PlatformMovieEdit
    private let sounds: [Volume]

    init(asset: AVAsset, pictures: AVVideoComposition, edit: PlatformMovieEdit, sounds: [Volume]) {
        self.asset = asset
        self.pictures = pictures
        self.edit = edit
        self.sounds = sounds
    }

    var size: CGSize { pictures.renderSize }
    var nativeAsset: AnyObject { asset }
    var nativePictures: AnyObject { pictures }

    func nativeVolumes(muted: Bool) -> AnyObject? {
        guard edit.needsVolumes(muted: muted) else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = sounds.compactMap { track, sound in
            guard let volume = sound.volume(muted: muted) else { return nil }
            let parameters = AVMutableAudioMixInputParameters(track: track)
            parameters.setVolume(volume, at: .zero)
            return parameters
        }
        return mix
    }

    func frame(at seconds: Double, maximumSize: CGSize) -> PlatformImage? {
        asset.picture(at: seconds, maximumSize: maximumSize, composition: pictures)
    }

    func export(to url: URL, as container: PlatformMovieContainer, range: PlatformMovieRange?, muted: Bool,
                completed: @escaping (Bool) -> Void) -> PlatformMovieExport? {
        let type: AVFileType = container == .mov ? .mov : .mp4
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality),
              session.supportedFileTypes.contains(type) else { return nil }
        session.shouldOptimizeForNetworkUse = container == .mp4
        session.videoComposition = pictures
        session.audioMix = nativeVolumes(muted: muted) as? AVAudioMix
        if let range { session.timeRange = range.native }
        session.outputURL = url
        session.outputFileType = type
        session.exportAsynchronously { completed(session.status == .completed) }
        return MacMovieExport(session)
    }
}

private final class MacMovieExport: PlatformMovieExport {
    private let session: AVAssetExportSession

    init(_ session: AVAssetExportSession) { self.session = session }

    var progress: Double { Double(session.progress) }
    func cancel() { session.cancelExport() }
}

private final class MacStillMovieWriter: PlatformMovieExport {
    private let still: PlatformStillMovie
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let queue = DispatchQueue(label: "MacStillMovieWriter")
    private let completed: (Bool) -> Void
    private let lock = NSLock()
    private var written = 0
    private var finished = false

    init?(_ still: PlatformStillMovie, url: URL, completed: @escaping (Bool) -> Void) {
        guard still.duration.isFinite, still.duration > 0, still.frameCount > 0, still.width > 0, still.height > 0,
              let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: still.width, AVVideoHeightKey: still.height
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: still.width, kCVPixelBufferHeightKey as String: still.height
        ])
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
        var buffer: CVPixelBuffer?
        if let pool = adaptor.pixelBufferPool {
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        }
        guard let buffer else {
            writer.cancelWriting()
            return nil
        }
        _ = MacPictureRenderer(managesColor: true).draw(still.picture, into: buffer)
        (self.still, self.writer, self.input, self.adaptor, self.completed) = (still, writer, input, adaptor, completed)
        input.requestMediaDataWhenReady(on: queue) { [self] in write(buffer) }
    }

    var progress: Double {
        lock.lock()
        defer { lock.unlock() }
        return Double(written) / Double(still.frameCount)
    }

    func cancel() {
        queue.async { [self] in
            if writer.status == .writing { writer.cancelWriting() }
        }
    }

    private func write(_ buffer: CVPixelBuffer) {
        guard !finished else { return }
        guard writer.status == .writing else { return finish(false) }
        while input.isReadyForMoreMediaData, written < still.frameCount {
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(written), timescale: still.framesPerSecond)) else {
                writer.cancelWriting()
                return finish(false)
            }
            lock.lock()
            written += 1
            lock.unlock()
        }
        guard written == still.frameCount else { return }
        finished = true
        writer.endSession(atSourceTime: CMTime(seconds: still.duration, preferredTimescale: 600))
        input.markAsFinished()
        writer.finishWriting { [self] in completed(writer.status == .completed) }
    }

    private func finish(_ succeeded: Bool) {
        finished = true
        completed(succeeded)
    }
}
