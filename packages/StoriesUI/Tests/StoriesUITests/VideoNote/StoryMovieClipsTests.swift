import Foundation
import PlatformServices
import XCTest
@testable import StoriesUI

final class StoryMovieClipsTests: XCTestCase {
    private func time(_ seconds: Double) -> PlatformMovieTime { PlatformMovieTime(seconds: seconds) }

    private func range(_ start: Double, _ end: Double) -> PlatformMovieRange {
        PlatformMovieRange(start: time(start), end: time(end))
    }

    func testATileFollowsItsTrimAndTheStory() {
        let tile = StoryTileClip(track: range(1, 11), trim: 2...8, story: 1...4)
        XCTAssertEqual(tile.clip, range(4, 7))
        XCTAssertEqual(tile.lastFrame, 9 - 1.0 / 30.0, accuracy: 1e-12)
    }

    func testAShortTileStopsAtItsEnd() {
        XCTAssertEqual(StoryTileClip(track: range(0, 3), trim: 0...10, story: 1...6).clip, range(1, 3))
        XCTAssertNil(StoryTileClip(track: range(0, 3), trim: 0...2, story: 2...6).clip)
        XCTAssertEqual(StoryTileClip(track: range(0, 3), trim: 1...1.01, story: 0...1).lastFrame, 1)
    }

    func testANoteEndsWithItsRecording() {
        let note = StoryNoteClip(track: range(0.5, 4), noteTime: 1, duration: 10, position: time(2))
        XCTAssertEqual(note?.clip, range(1.5, 4))
        XCTAssertEqual(note?.shown, range(2, 4.5))
        XCTAssertNil(StoryNoteClip(track: range(0, 4), noteTime: 5, duration: 1, position: time(0)))
    }

    func testTheSoundtrackStartsWhereTheStoryDoes() {
        let song = Song()
        var edit = PlatformMovieEdit()
        StoryAudioTiming(start: 2, trim: 10...20, volume: 0.5).add(song, sourceStart: 0.25, to: &edit, story: 5...8)
        XCTAssertEqual(edit.audio, [.init(clips: [.init(url: song.url, track: 1, source: range(13.25, 16.25), position: time(0))],
                                          sound: .soundtrack(volume: 0.5))])
        StoryAudioTiming(start: 9, trim: 10...20).add(song, sourceStart: 0, to: &edit, story: 5...8)
        XCTAssertEqual(edit.audio.count, 1)
    }
}

private final class Song: PlatformMovieFile {
    let url = URL(fileURLWithPath: "/song.m4a")
    let duration = 60.0
    let title: String? = nil
    let video: PlatformMovieTrack? = nil
    let audio = [PlatformMovieTrack(id: 1, range: PlatformMovieRange(start: .zero, end: PlatformMovieTime(seconds: 60)))]

    func frame(at seconds: Double, maximumSize: CGSize) -> PlatformImage? { nil }
    func readSound(sampleRate: Int, _ body: (_ samples: [UInt8], _ seconds: Double) -> Void) {}
}
