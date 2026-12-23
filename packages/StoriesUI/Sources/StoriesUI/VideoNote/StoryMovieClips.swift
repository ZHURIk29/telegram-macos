import Foundation
import PlatformServices

struct StoryTileClip: Equatable {
    let clip: PlatformMovieRange?
    let lastFrame: Double

    init(track: PlatformMovieRange, trim: ClosedRange<Double>, story: ClosedRange<Double>) {
        let start = track.start + PlatformMovieTime(seconds: trim.lowerBound)
        let end = min(track.end, track.start + PlatformMovieTime(seconds: trim.upperBound))
        lastFrame = max(start.seconds, end.seconds - 1.0 / 30.0)
        let shown = PlatformMovieRange(start: start + PlatformMovieTime(seconds: story.lowerBound),
                                       end: min(end, start + PlatformMovieTime(seconds: story.upperBound)))
        clip = shown.isEmpty ? nil : shown
    }
}

struct StoryNoteClip: Equatable {
    let clip: PlatformMovieRange
    let position: PlatformMovieTime

    var shown: PlatformMovieRange { PlatformMovieRange(start: position, end: position + clip.duration) }

    init?(track: PlatformMovieRange, noteTime: Double, duration: Double, position: PlatformMovieTime) {
        let start = track.start + PlatformMovieTime(seconds: noteTime)
        let requested = PlatformMovieRange(start: start, end: start + PlatformMovieTime(seconds: duration))
        guard let clip = track.intersection(requested) else { return nil }
        self.clip = clip
        self.position = position
    }
}

extension StoryAudioTiming {
    func add(_ file: PlatformMovieFile, sourceStart: Double, to edit: inout PlatformMovieEdit, story: ClosedRange<Double>) {
        guard let clip = clip(in: story, sourceStart: sourceStart) else { return }
        let start = PlatformMovieTime(seconds: clip.sourceTime)
        edit.addSound(of: file, in: PlatformMovieRange(start: start, end: start + PlatformMovieTime(seconds: clip.duration)),
                      at: PlatformMovieTime(seconds: clip.storyTime), as: .soundtrack(volume: playbackVolume))
    }
}
