import Foundation
import XCTest
import PlatformServices

final class PlatformMoviesTests: XCTestCase {
    private let url = URL(fileURLWithPath: "/clip.mp4")

    private func time(_ ticks: Int64, _ timescale: Int32 = 600) -> PlatformMovieTime {
        PlatformMovieTime(ticks: ticks, timescale: timescale)
    }

    private func range(_ start: Int64, _ end: Int64) -> PlatformMovieRange {
        PlatformMovieRange(start: time(start), end: time(end))
    }

    func testTimesOfDifferentScalesAddExactly() {
        XCTAssertEqual(time(1, 30) + time(1, 44_100), time(1_471, 44_100))
        XCTAssertEqual(time(1_001, 30_000) - time(1_001, 30_000), .zero)
        XCTAssertEqual(time(300) - time(900), time(-600))
        XCTAssertEqual(time(1, 90_000) + time(1, 44_100), time(149, 4_410_000))
    }

    func testEqualMomentsAreEqualInEveryScale() {
        XCTAssertEqual(time(20, 600), time(1, 30))
        XCTAssertEqual(Set([time(20, 600), time(1, 30), time(3_000, 90_000)]).count, 1)
        XCTAssertLessThan(time(1_001, 30_000), time(1, 29))
        XCTAssertLessThan(time(-1), .zero)
    }

    func testSecondsRoundToTheNearestTick() {
        XCTAssertEqual(PlatformMovieTime(seconds: 0.5), time(300))
        XCTAssertEqual(PlatformMovieTime(seconds: 1.0 / 1_200), time(1))
        XCTAssertEqual(PlatformMovieTime(seconds: .nan), .zero)
        XCTAssertEqual(time(1_001, 30_000).seconds, 1_001.0 / 30_000, accuracy: 1e-15)
    }

    func testHugeScalesFallBackToNanoseconds() {
        let first = time(700_000_000, 2_147_483_629), second = time(700_000_000, 2_147_483_587)
        XCTAssertEqual((first + second).seconds, first.seconds + second.seconds, accuracy: 2e-9)
        XCTAssertEqual((first - second).seconds, first.seconds - second.seconds, accuracy: 2e-9)
    }

    func testRangesMeetOnlyWhereBothPlay() {
        XCTAssertEqual(range(0, 600).intersection(range(300, 900)), range(300, 600))
        XCTAssertNil(range(0, 300).intersection(range(300, 600)))
        XCTAssertTrue(PlatformMovieRange(start: time(5), end: time(1)).isEmpty)
        XCTAssertEqual(range(300, 900).duration, time(600))
    }

    func testMomentsSplitAMovieIntoScenes() {
        XCTAssertEqual(PlatformMovieRange.between([time(600), .zero, time(20, 600), time(1, 30)]), [range(0, 20), range(20, 600)])
        XCTAssertEqual(PlatformMovieRange.between([.zero]), [])
        XCTAssertTrue(range(0, 20).contains(.zero))
        XCTAssertFalse(range(0, 20).contains(time(20)))
    }

    func testSoundThatStartsLateKeepsItsDelay() {
        let file = Recording(url: url, audio: [.init(id: 2, range: range(120, 6_000)), .init(id: 3, range: range(900, 1_200))])
        var edit = PlatformMovieEdit()
        edit.addSound(of: file, in: range(60, 660), at: time(600), as: .overlay)
        XCTAssertEqual(edit.audio, [.init(clips: [.init(url: url, track: 2, source: range(120, 660), position: time(660))], sound: .overlay)])
    }

    func testMutingSilencesOnlyTheOriginalSound() {
        XCTAssertEqual(PlatformMovieEdit.Sound.original(volume: 1.5).volume(muted: false), 1.5)
        XCTAssertEqual(PlatformMovieEdit.Sound.original(volume: 1.5).volume(muted: true), 0)
        XCTAssertEqual(PlatformMovieEdit.Sound.soundtrack(volume: 0.4).volume(muted: true), 0.4)
        XCTAssertNil(PlatformMovieEdit.Sound.overlay.volume(muted: true))
    }

    func testPlainSoundNeedsNoVolumes() {
        func needsVolumes(_ sounds: PlatformMovieEdit.Sound..., muted: Bool = false) -> Bool {
            var edit = PlatformMovieEdit()
            edit.audio = sounds.map { .init(clips: [], sound: $0) }
            return edit.needsVolumes(muted: muted)
        }
        XCTAssertFalse(needsVolumes(.original(volume: 1), .overlay))
        XCTAssertTrue(needsVolumes(.original(volume: 1), .original(volume: 0.5)))
        XCTAssertTrue(needsVolumes(.soundtrack(volume: 1)))
        XCTAssertTrue(needsVolumes(muted: true))
    }
}

private final class Recording: PlatformMovieFile {
    let url: URL
    let audio: [PlatformMovieTrack]
    let video: PlatformMovieTrack? = nil
    let title: String? = nil
    let duration = 10.0

    init(url: URL, audio: [PlatformMovieTrack]) {
        self.url = url
        self.audio = audio
    }

    func frame(at seconds: Double, maximumSize: CGSize) -> PlatformImage? { nil }
    func readSound(sampleRate: Int, _ body: (_ samples: [UInt8], _ seconds: Double) -> Void) {}
}
