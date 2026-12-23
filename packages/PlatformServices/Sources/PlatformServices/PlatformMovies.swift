import Foundation

public struct PlatformMovieTime: Hashable, Comparable {
    public static let zero = PlatformMovieTime(ticks: 0, timescale: 600)

    public let ticks: Int64
    public let timescale: Int32

    public init(ticks: Int64, timescale: Int32) {
        let scale = Int64(max(1, timescale))
        let divisor = max(1, Self.divisor(ticks, scale))
        self.ticks = ticks / divisor
        self.timescale = Int32(scale / divisor)
    }

    public init(seconds: Double, timescale: Int32 = 600) {
        let ticks = (seconds * Double(timescale)).rounded(.toNearestOrAwayFromZero)
        self.init(ticks: Int64(exactly: ticks) ?? 0, timescale: timescale)
    }

    public var seconds: Double { Double(ticks) / Double(timescale) }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        let left = lhs.ticks.multipliedFullWidth(by: Int64(rhs.timescale))
        let right = rhs.ticks.multipliedFullWidth(by: Int64(lhs.timescale))
        return left.high == right.high ? left.low < right.low : left.high < right.high
    }

    public static func + (lhs: Self, rhs: Self) -> Self { combine(lhs, rhs) { $0.addingReportingOverflow($1) } }
    public static func - (lhs: Self, rhs: Self) -> Self { combine(lhs, rhs) { $0.subtractingReportingOverflow($1) } }

    private static func combine(_ lhs: Self, _ rhs: Self, _ operation: (Int64, Int64) -> (partialValue: Int64, overflow: Bool)) -> Self {
        let left = Int64(lhs.timescale), right = Int64(rhs.timescale)
        let common = left / divisor(left, right) * right
        if common <= Int64(Int32.max) {
            let first = lhs.ticks.multipliedReportingOverflow(by: common / left)
            let second = rhs.ticks.multipliedReportingOverflow(by: common / right)
            let result = operation(first.partialValue, second.partialValue)
            if !first.overflow, !second.overflow, !result.overflow {
                return Self(ticks: result.partialValue, timescale: Int32(common))
            }
        }
        let scale: Int32 = 1_000_000_000
        let first = Self(seconds: lhs.seconds, timescale: scale), second = Self(seconds: rhs.seconds, timescale: scale)
        let sign = operation(0, 1).partialValue
        return Self(seconds: first.seconds + Double(sign) * second.seconds, timescale: scale)
    }

    private static func divisor(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        var (a, b) = (lhs.magnitude, rhs.magnitude)
        while b != 0 { (a, b) = (b, a % b) }
        return Int64(clamping: a)
    }
}

public struct PlatformMovieRange: Hashable {
    public let start: PlatformMovieTime
    public let end: PlatformMovieTime

    public init(start: PlatformMovieTime, end: PlatformMovieTime) {
        self.start = start
        self.end = max(start, end)
    }

    public var duration: PlatformMovieTime { end - start }
    public var isEmpty: Bool { start == end }

    public static func between(_ moments: Set<PlatformMovieTime>) -> [Self] {
        let sorted = moments.sorted()
        return zip(sorted, sorted.dropFirst()).map { Self(start: $0, end: $1) }
    }

    public func contains(_ moment: PlatformMovieTime) -> Bool { moment >= start && moment < end }

    public func intersection(_ other: Self) -> Self? {
        let start = max(self.start, other.start), end = min(self.end, other.end)
        return start < end ? Self(start: start, end: end) : nil
    }
}

public struct PlatformMovieTrack: Equatable {
    public let id: Int32
    public let range: PlatformMovieRange
    public let size: CGSize
    public let transform: AffineTransform

    public init(id: Int32, range: PlatformMovieRange, size: CGSize = CGSize(), transform: AffineTransform = .identity) {
        self.id = id
        self.range = range
        self.size = size
        self.transform = transform
    }
}

public struct PlatformMovieEdit {
    public typealias Frames = (Int) -> PlatformPicture?

    public enum Sound: Equatable {
        case original(volume: Float)
        case overlay
        case soundtrack(volume: Float)

        public func volume(muted: Bool) -> Float? {
            switch self {
            case let .original(volume): return muted ? 0 : volume
            case let .soundtrack(volume): return volume
            case .overlay: return nil
            }
        }
    }

    public struct Clip: Equatable {
        public let url: URL
        public let track: Int32
        public let source: PlatformMovieRange
        public let position: PlatformMovieTime

        public init(url: URL, track: Int32, source: PlatformMovieRange, position: PlatformMovieTime) {
            self.url = url
            self.track = track
            self.source = source
            self.position = position
        }
    }

    public struct SoundTrack: Equatable {
        public let clips: [Clip]
        public let sound: Sound
        public let isRequired: Bool

        public init(clips: [Clip], sound: Sound, isRequired: Bool = false) {
            self.clips = clips
            self.sound = sound
            self.isRequired = isRequired
        }
    }

    public struct Scene {
        public let range: PlatformMovieRange
        public let tracks: [Int]
        public let render: (PlatformMovieTime, Frames) -> PlatformPicture?

        public init(range: PlatformMovieRange, tracks: [Int], render: @escaping (PlatformMovieTime, Frames) -> PlatformPicture?) {
            self.range = range
            self.tracks = tracks
            self.render = render
        }
    }

    public enum Pictures {
        case scenes([Scene])
        case filter((PlatformPicture, PlatformMovieTime) -> PlatformPicture)
    }

    public var video: [[Clip]] = []
    public var transform: AffineTransform?
    public var audio: [SoundTrack] = []
    public var pictures: Pictures
    public var size: CGSize?
    public var framesPerSecond: Int32?

    public init(pictures: Pictures = .scenes([]), size: CGSize? = nil, framesPerSecond: Int32? = nil) {
        self.pictures = pictures
        self.size = size
        self.framesPerSecond = framesPerSecond
    }

    public mutating func addVideo(_ clips: [Clip]) -> Int {
        video.append(clips)
        return video.count - 1
    }

    public mutating func addSound(of file: PlatformMovieFile, in range: PlatformMovieRange, at position: PlatformMovieTime, as sound: Sound) {
        for track in file.audio {
            guard let clip = track.range.intersection(range) else { continue }
            let placed = Clip(url: file.url, track: track.id, source: clip, position: position + clip.start - range.start)
            audio.append(SoundTrack(clips: [placed], sound: sound))
        }
    }

    public func needsVolumes(muted: Bool) -> Bool {
        muted || audio.contains { track in
            switch track.sound {
            case let .original(volume): return volume != 1
            case .soundtrack: return true
            case .overlay: return false
            }
        }
    }
}

public enum PlatformMovieContainer {
    case mp4
    case mov
}

public protocol PlatformMovieFile: AnyObject {
    var url: URL { get }
    var duration: Double { get }
    var title: String? { get }
    var video: PlatformMovieTrack? { get }
    var audio: [PlatformMovieTrack] { get }
    func frame(at seconds: Double, maximumSize: CGSize) -> PlatformImage?
    func readSound(sampleRate: Int, _ body: (_ samples: [UInt8], _ seconds: Double) -> Void)
}

public protocol PlatformMovie: AnyObject {
    var size: CGSize { get }
    var nativeAsset: AnyObject { get }
    var nativePictures: AnyObject { get }
    func nativeVolumes(muted: Bool) -> AnyObject?
    func frame(at seconds: Double, maximumSize: CGSize) -> PlatformImage?
    func export(to url: URL, as container: PlatformMovieContainer, range: PlatformMovieRange?, muted: Bool,
                completed: @escaping (Bool) -> Void) -> PlatformMovieExport?
}

public protocol PlatformMovieExport: AnyObject {
    var progress: Double { get }
    func cancel()
}

public struct PlatformStillMovie {
    public let picture: PlatformPicture
    public let width: Int
    public let height: Int
    public let framesPerSecond: Int32
    public let frameCount: Int
    public let duration: Double

    public init(picture: PlatformPicture, width: Int, height: Int, framesPerSecond: Int32, frameCount: Int, duration: Double) {
        self.picture = picture
        self.width = width
        self.height = height
        self.framesPerSecond = framesPerSecond
        self.frameCount = frameCount
        self.duration = duration
    }
}

public protocol PlatformMovies: AnyObject {
    func file(_ url: URL) -> PlatformMovieFile
    func movie(_ edit: PlatformMovieEdit) -> PlatformMovie?
    func movie(_ file: PlatformMovieFile, _ edit: PlatformMovieEdit) -> PlatformMovie?
    func write(_ still: PlatformStillMovie, to url: URL, completed: @escaping (Bool) -> Void) -> PlatformMovieExport?
}
