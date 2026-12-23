import LoomAppKit
import PlatformServices
import SwiftSignalKit

func storyMovieFile(_ url: URL) -> PlatformMovieFile? { Platform.current.movies?.file(url) }

struct StoryCollageTile {
    private final class PosterCache {
        let lock = NSLock()
        var frame: (time: Double, image: CGImage)?
    }

    private let cache = PosterCache()
    let file: StoryDraftFile
    let poster: CGImage
    let videoDuration: Double?
    let videoStart: Double
    var trim: ClosedRange<Double>?
    var framing = StoryCollageFraming()
    var volume: Float = 1
    let hasAudio: Bool

    var displaySize: CGSize { CGSize(width: poster.width, height: poster.height) }

    var playbackVolume: Float {
        return volume.isFinite ? min(1.5, max(0, volume)) : 1
    }

    init?(file: StoryDraftFile) {
        self.file = file
        if let photo = StoryCreationRendering.readPhoto(file.url, maximumPixelSize: 1280) {
            self.poster = photo
            self.videoDuration = nil
            self.videoStart = 0
            self.hasAudio = false
        } else {
            guard let movie = storyMovieFile(file.url), let track = movie.video, !track.range.isEmpty,
                  let frame = StoryCreationRendering.videoPreview(movie, at: track.range.start.seconds) else { return nil }
            self.poster = frame
            self.videoDuration = track.range.duration.seconds
            self.videoStart = track.range.start.seconds
            self.hasAudio = !movie.audio.isEmpty
        }
    }

    func finalPoster(for movie: PlatformMovieFile, at time: Double) -> CGImage {
        cache.lock.lock()
        defer { cache.lock.unlock() }
        if let frame = cache.frame, frame.time == time {
            return frame.image
        }
        let image = StoryCreationRendering.videoPreview(movie, at: time) ?? poster
        cache.frame = (time, image)
        return image
    }

    var range: ClosedRange<Double>? {
        guard let videoDuration else { return nil }
        return StoryCreationRendering.videoRange(duration: videoDuration, start: trim?.lowerBound, end: trim?.upperBound)
    }
}

private struct StoryCollageVideoCell {
    let frame: CGRect
    let track: Int?
    let transform: AffineTransform
    let poster: PlatformPicture
    let framing: StoryCollageFraming

    var frozen: Self {
        return .init(frame: frame, track: nil, transform: .identity, poster: poster, framing: framing)
    }
}

struct StoryVideoCollage {
    let grid: StoryPhotoCollage
    let tiles: [StoryCollageTile]

    static let size = CGSize(width: 1080, height: 1920)

    var duration: Double {
        return tiles.compactMap { tile in tile.range.map { $0.upperBound - $0.lowerBound } }.max() ?? 0
    }

    func compose(range: ClosedRange<Double>? = nil, adjustments: StoryCreationDrafts.Adjustments = .init(),
                 canvas: (any StoryCanvasEdits)? = nil, note: StoryCreationVideoNote? = nil, soundtrack: StoryCreationAudioTrack? = nil) -> PlatformMovie? {
        let range = range ?? 0...duration
        guard tiles.count == grid.count, range.lowerBound >= 0, range.upperBound <= duration + 0.001,
              range.upperBound > range.lowerBound,
              let processor = StoryCreationRendering.videoFrameProcessor(size: Self.size, adjustments: adjustments, canvas: canvas) else { return nil }
        let size = Self.size
        var edit = PlatformMovieEdit(size: processor.size, framesPerSecond: 30)
        var inputs: [(cell: StoryCollageVideoCell, duration: PlatformMovieTime)] = []
        for (tile, frame) in zip(tiles, grid.frames(in: CGRect(origin: .zero, size: size))) {
            let rect = CGRect(x: frame.minX, y: size.height - frame.maxY, width: frame.width, height: frame.height)
            guard let tileRange = tile.range else {
                inputs.append((StoryCollageVideoCell(frame: rect, track: nil, transform: .identity, poster: storyPicture(tile.poster), framing: tile.framing), .zero))
                continue
            }
            guard let source = storyMovieFile(tile.file.url), let track = source.video else { return nil }
            let shown = StoryTileClip(track: track.range, trim: tileRange, story: range)
            let poster = storyPicture(tile.finalPoster(for: source, at: shown.lastFrame))
            guard let clip = shown.clip else {
                inputs.append((StoryCollageVideoCell(frame: rect, track: nil, transform: .identity, poster: poster, framing: tile.framing), .zero))
                continue
            }
            let index = edit.addVideo([.init(url: source.url, track: track.id, source: clip, position: .zero)])
            edit.addSound(of: source, in: clip, at: .zero, as: .original(volume: tile.playbackVolume))
            inputs.append((StoryCollageVideoCell(frame: rect, track: index, transform: track.transform, poster: poster, framing: tile.framing), clip.duration))
        }
        var noteSegment: (track: Int, transform: AffineTransform, placement: StoryCreationVideoNote.Placement, shown: PlatformMovieRange)?
        if let note, let overlap = note.timing.overlap(from: range.lowerBound, to: range.upperBound),
           let noteTime = note.timing.noteTime(at: overlap.start) {
            guard let source = storyMovieFile(note.file.url), let track = source.video else { return nil }
            if let clip = StoryNoteClip(track: track.range, noteTime: noteTime, duration: overlap.end - overlap.start,
                                        position: PlatformMovieTime(seconds: overlap.start - range.lowerBound)) {
                let index = edit.addVideo([.init(url: source.url, track: track.id, source: clip.clip, position: clip.position)])
                edit.addSound(of: source, in: clip.clip, at: clip.position, as: .overlay)
                noteSegment = (index, track.transform, note.timing.placement ?? .init(), clip.shown)
            }
        }
        var boundaries = Set(inputs.map(\.duration) + [.zero])
        if let noteSegment {
            boundaries.formUnion([noteSegment.shown.start, noteSegment.shown.end])
        }
        edit.pictures = .scenes(PlatformMovieRange.between(boundaries).map { shown in
            let cells = inputs.map { cell, duration in shown.start >= duration ? cell.frozen : cell }
            let note = noteSegment.flatMap { $0.shown.contains(shown.start) ? $0 : nil }
            return PlatformMovieEdit.Scene(range: shown, tracks: cells.compactMap(\.track) + (note.map { [$0.track] } ?? [])) { time, frames in
                var result = storyPictures.color(PlatformColor(red: 0, green: 0, blue: 0)).cropped(to: CGRect(origin: .zero, size: StoryVideoCollage.size))
                for cell in cells {
                    let image = cell.track.flatMap(frames)?.transformed(by: cell.transform) ?? cell.poster
                    let extent = image.extent
                    guard extent.width > 0, extent.height > 0 else { continue }
                    let display = cell.framing.imageFrame(size: extent.size, in: cell.frame, topDown: false)
                    let scale = display.width / extent.width
                    let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                    let positioned = scaled.transformed(by: CGAffineTransform(translationX: display.midX - scaled.extent.midX,
                                                                              y: display.midY - scaled.extent.midY))
                    result = positioned.cropped(to: cell.frame).composited(over: result)
                }
                let note = note.flatMap { note in
                    frames(note.track).map {
                        StoryCreationVideoNote.Frame(image: $0.transformed(by: note.transform), placement: note.placement)
                    }
                }
                return processor.render(result, time.seconds + range.lowerBound, note)
            }
        })
        if let soundtrack, let song = storyMovieFile(soundtrack.file.url) {
            soundtrack.timing.add(song, sourceStart: soundtrack.sourceStart, to: &edit, story: range)
        }
        return Platform.current.movies?.movie(edit)
    }
}

extension StoryCreationVideoNote {
    struct Frame {
        let image: PlatformPicture
        var placement: Placement

        func composited(over base: PlatformPicture) -> PlatformPicture {
            let rect = placement.drawnFrame(in: base.extent)
            let size = rect.width
            let foreground = StoryDualCameraVideo.fill(image, in: rect, rotation: placement.rotation ?? 0)
            let white = PlatformColor(red: 1, green: 1, blue: 1), black = PlatformColor(red: 0, green: 0, blue: 0)
            let mask = storyPictures.radialGradient((white, black), center: CGPoint(x: rect.midX, y: rect.midY), radii: (size / 2 - 1, size / 2)).cropped(to: rect)
            return foreground.applying(.masked(mask, over: base))
        }
    }

    final class FrameCache {
        let lock = NSLock()
        var frame: (time: Double, image: PlatformPicture?)?
    }

    func frame(at position: Double) -> Frame? {
        guard let time = timing.noteTime(at: position) else { return nil }
        cache.lock.lock()
        defer { cache.lock.unlock() }
        if cache.frame?.time != time {
            let movie = storyMovieFile(file.url)
            let image = movie?.video.flatMap { track in
                StoryCreationRendering.videoPreview(movie, at: track.range.start.seconds + time)
            }
            cache.frame = (time, image.map { storyPicture($0) })
        }
        return cache.frame?.image.map { Frame(image: $0, placement: timing.placement ?? .init()) }
    }

    func compose(base: PlatformMovieFile, range: ClosedRange<Double>, adjustments: StoryCreationDrafts.Adjustments = .init(),
                 canvas: (any StoryCanvasEdits)? = nil, soundtrack: StoryCreationAudioTrack? = nil) -> PlatformMovie? {
        guard timing.isValid, let baseTrack = base.video else { return nil }
        let dualVideo = timing.dualVideo
        let orientedSize = baseTrack.orientedSize
        let dualProcessor = dualVideo.flatMap {
            StoryCreationRendering.dualVideoFrameProcessor(video: $0, sourceSize: orientedSize, adjustments: adjustments, canvas: canvas)
        }
        guard let processor = dualProcessor?.processor ?? StoryCreationRendering.videoFrameProcessor(size: orientedSize, adjustments: adjustments, canvas: canvas),
              let sourceRange = baseTrack.range.intersection(.init(range)) else { return nil }
        var edit = PlatformMovieEdit(size: processor.size, framesPerSecond: 30)
        let baseIndex = edit.addVideo([.init(url: base.url, track: baseTrack.id, source: sourceRange, position: .zero)])
        edit.addSound(of: base, in: sourceRange, at: .zero, as: .original(volume: 1))

        var noteIndex: Int?
        var noteTransform = AffineTransform.identity
        var noteShown = PlatformMovieRange(start: .zero, end: .zero)
        if let overlap = timing.overlap(from: sourceRange.start.seconds, to: sourceRange.end.seconds), dualVideo?.showsInset != false {
            guard let source = storyMovieFile(file.url), let track = source.video else { return nil }
            let position = PlatformMovieTime(seconds: overlap.start) - sourceRange.start
            noteShown = PlatformMovieRange(start: position, end: position)
            if let clip = StoryNoteClip(track: track.range, noteTime: timing.trimStart + overlap.start - timing.start,
                                        duration: overlap.end - overlap.start, position: position) {
                noteIndex = edit.addVideo([.init(url: source.url, track: track.id, source: clip.clip, position: position)])
                edit.addSound(of: source, in: clip.clip, at: position, as: dualVideo == nil ? .overlay : .original(volume: 1))
                noteTransform = track.transform
                noteShown = clip.shown
            }
        }

        let startTime = sourceRange.start.seconds
        let baseStart = baseTrack.range.start.seconds
        let insetTimeOffset = startTime - timing.start + timing.trimStart
        let baseTransform = baseTrack.transform
        let insetTransform = noteTransform
        let placement = timing.placement ?? .init()
        edit.pictures = .scenes(StoryNoteSegment.around(note: noteShown.start, noteShown.end, from: .zero, to: sourceRange.duration).map { segment in
            let inset = segment.showsNote ? noteIndex : nil
            return .init(range: .init(start: segment.start, end: segment.end), tracks: [baseIndex] + (inset.map { [$0] } ?? [])) { moment, frames in
                guard let source = frames(baseIndex) else { return nil }
                let main = Self.upright(source, transform: baseTransform)
                let note = inset.flatMap(frames).map {
                    Frame(image: Self.upright($0, transform: insetTransform), placement: placement)
                }
                let time = moment.seconds
                if let dualProcessor {
                    return dualProcessor.render(main: main, inset: note?.image, at: time + startTime - baseStart,
                                                sourceTime: time + startTime, insetTime: time + insetTimeOffset, placement: placement)
                }
                return processor.render(main, time + startTime, note)
            }
        })
        if let soundtrack, let song = storyMovieFile(soundtrack.file.url) {
            soundtrack.timing.add(song, sourceStart: soundtrack.sourceStart, to: &edit, story: sourceRange.start.seconds...sourceRange.end.seconds)
        }
        return Platform.current.movies?.movie(edit)
    }

    private static func upright(_ frame: PlatformPicture, transform: AffineTransform) -> PlatformPicture {
        let image = frame.transformed(by: transform)
        return image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
    }
}

extension PlatformMovieRange {
    init(_ seconds: ClosedRange<Double>) {
        self.init(start: PlatformMovieTime(seconds: seconds.lowerBound), end: PlatformMovieTime(seconds: seconds.upperBound))
    }
}

extension PlatformMovieTrack {
    var orientedSize: CGSize {
        let transform = CGAffineTransform(a: transform.m11, b: transform.m12, c: transform.m21, d: transform.m22, tx: transform.tX, ty: transform.tY)
        return CGRect(origin: .zero, size: size).applying(transform).standardized.size
    }
}

extension StoryCreationAudioTrack {
    init?(file: StoryDraftFile, start: Double = 0, maximumDuration: Double, title: String? = nil) {
        guard let movie = storyMovieFile(file.url), let track = movie.audio.first else { return nil }
        let duration = track.range.duration.seconds
        guard duration > 0, maximumDuration > 0 else { return nil }
        self.file = file
        self.duration = duration
        self.sourceStart = track.range.start.seconds
        self.title = title ?? movie.title ?? file.url.deletingPathExtension().lastPathComponent
        self.timing = Timing(start: start, trim: 0...min(duration, maximumDuration))
    }

    func waveform() -> [Double] {
        var waveform = StoryWaveform(duration: duration)
        guard let movie = storyMovieFile(file.url), !movie.audio.isEmpty else { return [] }
        var isRead = false
        movie.readSound(sampleRate: 8000) { samples, time in
            isRead = true
            waveform.add(samples, at: time - sourceStart)
        }
        return isRead ? waveform.levels : []
    }

    static func makePhotoVideo(_ image: CGImage, duration: Double) -> Signal<StoryDraftFile?, NoError> {
        return Signal { subscriber in
            let file = StoryDraftFile.temporary("mp4")
            let size = StoryPhotoVideoSize(imageWidth: image.width)
            let picture = storyPicture(image, stretchedTo: CGSize(width: size.width, height: size.height))
            let export = duration.isFinite && duration > 0 ? Platform.current.movies?.write(
                PlatformStillMovie(picture: picture, width: size.width, height: size.height, framesPerSecond: Int32(StoryPhotoVideoSize.framesPerSecond),
                                   frameCount: StoryPhotoVideoSize.frameCount(duration: duration), duration: duration),
                to: file.url
            ) { succeeded in
                subscriber.putNext(succeeded ? file : nil)
                subscriber.putCompletion()
            } : nil
            if export == nil {
                subscriber.putNext(nil)
                subscriber.putCompletion()
            }
            return ActionDisposable { export?.cancel() }
        } |> runOn(Queue.concurrentDefaultQueue())
    }
}
