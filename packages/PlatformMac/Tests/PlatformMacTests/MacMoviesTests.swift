import AVFoundation
@testable import PlatformMac
import PlatformServices
import XCTest

final class MacMoviesTests: XCTestCase {
    private let movies = MacMovies()
    private let pictures = MacPlatform().pictures
    private var files: [URL] = []

    override func tearDown() {
        for file in files { try? FileManager.default.removeItem(at: file) }
        super.tearDown()
    }

    private func temporary(_ suffix: String) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(suffix)
        files.append(url)
        return url
    }

    private func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> PlatformPicture {
        pictures.color(PlatformColor(red: red, green: green, blue: blue)).cropped(to: CGRect(x: 0, y: 0, width: 180, height: 320))
    }

    private func clip(_ picture: PlatformPicture, frames: Int = 30) throws -> PlatformMovieFile {
        let url = temporary("mp4")
        let written = expectation(description: "written")
        let still = PlatformStillMovie(picture: picture, width: 180, height: 320, framesPerSecond: 30, frameCount: frames, duration: Double(frames) / 30)
        let export = movies.write(still, to: url) { succeeded in
            XCTAssertTrue(succeeded)
            written.fulfill()
        }
        wait(for: [written], timeout: 30)
        XCTAssertEqual(try XCTUnwrap(export).progress, 1)
        return movies.file(url)
    }

    private func tone(seconds: Double) throws -> PlatformMovieFile {
        let url = temporary("caf")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let count = AVAudioFrameCount(seconds * 44_100)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
        buffer.frameLength = count
        let samples = try XCTUnwrap(buffer.floatChannelData)[0]
        for index in 0 ..< Int(count) { samples[index] = 0.5 * sin(Float(index) * 0.0627) }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        return movies.file(url)
    }

    private func pixel(_ image: PlatformImage?) throws -> [Int] {
        let pixels = try XCTUnwrap(image?.pixels(width: 1, height: 1, colorSpace: .sRGB))
        return [UInt8](pixels.premultipliedRGBA).prefix(3).map(Int.init)
    }

    private func assertColor(_ image: PlatformImage?, _ expected: [Int], line: UInt = #line) throws {
        for (channel, wanted) in zip(try pixel(image), expected) {
            XCTAssertEqual(channel, wanted, accuracy: 24, line: line)
        }
    }

    private func export(_ movie: PlatformMovie, as container: PlatformMovieContainer = .mp4, range: PlatformMovieRange? = nil, muted: Bool = false) throws -> PlatformMovieFile {
        let url = temporary(container == .mov ? "mov" : "mp4")
        let exported = expectation(description: "exported")
        let export = movie.export(to: url, as: container, range: range, muted: muted) { succeeded in
            XCTAssertTrue(succeeded)
            exported.fulfill()
        }
        XCTAssertNotNil(export)
        wait(for: [exported], timeout: 60)
        return movies.file(url)
    }

    private func loudness(_ file: PlatformMovieFile) -> Int {
        var peak = 0
        file.readSound(sampleRate: 8000) { samples, _ in
            for index in 0 ..< samples.count / 2 {
                peak = max(peak, abs(Int(Int16(bitPattern: UInt16(samples[index * 2]) | UInt16(samples[index * 2 + 1]) << 8))))
            }
        }
        return peak
    }

    private func range(_ start: Double, _ end: Double) -> PlatformMovieRange {
        PlatformMovieRange(start: PlatformMovieTime(seconds: start), end: PlatformMovieTime(seconds: end))
    }

    func testAStillMovieHasItsSizeAndLength() throws {
        let file = try clip(color(1, 0, 0), frames: 45)
        XCTAssertEqual(file.duration, 1.5, accuracy: 0.001)
        XCTAssertEqual(file.video?.size, CGSize(width: 180, height: 320))
        XCTAssertTrue(file.audio.isEmpty)
        try assertColor(file.frame(at: 1, maximumSize: CGSize(width: 180, height: 320)), [255, 0, 0])
    }

    func testScenesShowTheirOwnTracks() throws {
        let red = try clip(color(1, 0, 0)), blue = try clip(color(0, 0, 1))
        let redTrack = try XCTUnwrap(red.video), blueTrack = try XCTUnwrap(blue.video)
        var edit = PlatformMovieEdit(size: CGSize(width: 180, height: 320), framesPerSecond: 30)
        let first = edit.addVideo([.init(url: red.url, track: redTrack.id, source: range(0, 1), position: .zero)])
        let second = edit.addVideo([.init(url: blue.url, track: blueTrack.id, source: range(0, 0.5), position: PlatformMovieTime(seconds: 0.5))])
        edit.pictures = .scenes([
            .init(range: range(0, 0.5), tracks: [first]) { _, frames in frames(first) },
            .init(range: range(0.5, 1), tracks: [first, second]) { _, frames in frames(second) }
        ])
        let movie = try XCTUnwrap(movies.movie(edit))
        XCTAssertEqual(movie.size, CGSize(width: 180, height: 320))
        for shown in [movie as PlatformMovieFrames, try export(movie, as: .mov)] {
            try assertColor(shown.frame(at: 0.2, maximumSize: movie.size), [255, 0, 0])
            try assertColor(shown.frame(at: 0.8, maximumSize: movie.size), [0, 0, 255])
        }
    }

    func testClipsOfOneTrackFollowEachOther() throws {
        let red = try clip(color(1, 0, 0)), blue = try clip(color(0, 0, 1))
        var edit = PlatformMovieEdit(pictures: .filter { picture, _ in picture })
        _ = edit.addVideo([
            .init(url: red.url, track: try XCTUnwrap(red.video).id, source: range(0, 0.5), position: .zero),
            .init(url: blue.url, track: try XCTUnwrap(blue.video).id, source: range(0, 1), position: PlatformMovieTime(seconds: 0.5))
        ])
        let file = try export(try XCTUnwrap(movies.movie(edit)))
        XCTAssertEqual(file.duration, 1.5, accuracy: 0.04)
        try assertColor(file.frame(at: 0.2, maximumSize: CGSize(width: 180, height: 320)), [255, 0, 0])
        try assertColor(file.frame(at: 1, maximumSize: CGSize(width: 180, height: 320)), [0, 0, 255])
    }

    func testMutingKeepsTheSoundtrack() throws {
        let red = try clip(color(1, 0, 0)), song = try tone(seconds: 1)
        func movie(_ sound: PlatformMovieEdit.Sound) throws -> PlatformMovie {
            var edit = PlatformMovieEdit(pictures: .filter { picture, _ in picture })
            _ = edit.addVideo([.init(url: red.url, track: try XCTUnwrap(red.video).id, source: range(0, 1), position: .zero)])
            edit.addSound(of: song, in: range(0, 1), at: .zero, as: sound)
            return try XCTUnwrap(movies.movie(edit))
        }
        XCTAssertNil(try movie(.original(volume: 1)).nativeVolumes(muted: false))
        let full = loudness(try export(try movie(.original(volume: 1))))
        XCTAssertGreaterThan(full, 12_000)
        XCTAssertLessThan(loudness(try export(try movie(.original(volume: 1)), muted: true)), 200)
        XCTAssertEqual(Double(loudness(try export(try movie(.soundtrack(volume: 0.5)), muted: true))), Double(full) / 2, accuracy: Double(full) * 0.1)
    }

    func testAWholeFileCanBeTrimmed() throws {
        let red = try clip(color(1, 0, 0), frames: 60)
        let edit = PlatformMovieEdit(pictures: .filter { [self] _, time in time.seconds < 1 ? color(0, 1, 0) : color(0, 0, 1) })
        let file = try export(try XCTUnwrap(movies.movie(red, edit)), range: range(0.5, 1.5))
        XCTAssertEqual(file.duration, 1, accuracy: 0.04)
        try assertColor(file.frame(at: 0.1, maximumSize: CGSize(width: 180, height: 320)), [0, 255, 0])
        try assertColor(file.frame(at: 0.9, maximumSize: CGSize(width: 180, height: 320)), [0, 0, 255])
    }

    func testACancelledExportFails() throws {
        let red = try clip(color(1, 0, 0), frames: 300)
        let movie = try XCTUnwrap(movies.movie(red, PlatformMovieEdit(pictures: .filter { picture, _ in picture })))
        let cancelled = expectation(description: "cancelled")
        let export = movie.export(to: temporary("mp4"), as: .mp4, range: nil, muted: false) { succeeded in
            XCTAssertFalse(succeeded)
            cancelled.fulfill()
        }
        try XCTUnwrap(export).cancel()
        wait(for: [cancelled], timeout: 30)
    }

    func testMissingFilesMakeNoMovie() {
        let file = movies.file(temporary("mp4"))
        XCTAssertNil(file.video)
        XCTAssertNil(file.frame(at: 0, maximumSize: CGSize(width: 10, height: 10)))
        var edit = PlatformMovieEdit(pictures: .filter { picture, _ in picture })
        _ = edit.addVideo([.init(url: file.url, track: 1, source: range(0, 1), position: .zero)])
        XCTAssertNil(movies.movie(edit))
        XCTAssertNil(movies.movie(PlatformMovieEdit()))
    }
}
