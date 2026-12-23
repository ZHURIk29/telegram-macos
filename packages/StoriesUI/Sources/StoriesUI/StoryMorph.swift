import Foundation
import LoomAppKit
import LoomCore
import InputDataUI
import StoryMorphMotion

let storyViewerMotion = LoomMotionPlan("stories.viewer.motion", bundle: .module)

struct StoryMorphGeometry: Equatable {
    let bubble: CGRect
    let cornerRadius: CGFloat
    let contentScale: CGFloat
    let contentFrame: CGRect
    let snapshotFrame: CGRect

    init(_ frame: LoomRecord) {
        func rect(_ name: String) -> CGRect {
            guard let a = frame[name]?.asList, a.count == 4 else { return .zero }
            return CGRect(x: a[0].asDouble ?? 0, y: a[1].asDouble ?? 0, width: a[2].asDouble ?? 0, height: a[3].asDouble ?? 0)
        }
        bubble = rect("bubble")
        cornerRadius = frame["radius"]?.asDouble ?? 0
        contentScale = frame["scale"]?.asDouble ?? 1
        contentFrame = rect("content")
        snapshotFrame = rect("snapshot")
    }
}

private extension StoryMorphState {
    var motionValue: Value {
        [.double(center.x), .double(center.y), .double(size.width), .double(size.height), .double(roundness), .double(openness)]
    }
}

struct StoryMorphFades {
    let config: Value

    struct Values: Equatable {
        var snapshot: CGFloat
        var chrome: CGFloat
        var bubble: CGFloat
        var source: CGFloat

        var motionValue: Value {
            [.double(snapshot), .double(chrome), .double(bubble), .double(source)]
        }

        static func decode(_ value: Value?) -> Values {
            guard let a = value?.asList, a.count == 4 else { return Values(snapshot: 0, chrome: 1, bubble: 1, source: 0) }
            return Values(snapshot: a[0].asDouble ?? 0, chrome: a[1].asDouble ?? 0, bubble: a[2].asDouble ?? 0, source: a[3].asDouble ?? 0)
        }
    }

    func values(openness: CGFloat) -> Values {
        Values.decode(storyViewerMotion("fades", config, .double(openness))["values"])
    }

    static func opening(hasSnapshot: Bool, startOpenness: CGFloat = 0, start: Values? = nil) -> StoryMorphFades {
        StoryMorphFades(config: ["opening": true, "snapshot": .bool(hasSnapshot), "start": .double(startOpenness), "initial": start?.motionValue ?? .null])
    }

    static func closing(hasSnapshot: Bool, hasDestination: Bool, startOpenness: CGFloat, start: Values) -> StoryMorphFades {
        StoryMorphFades(config: ["opening": false, "snapshot": .bool(hasSnapshot), "destination": .bool(hasDestination), "start": .double(startOpenness), "initial": start.motionValue])
    }
}

struct StoryMorphSample: Equatable {
    let time: Double
    let geometry: StoryMorphGeometry
    let fades: StoryMorphFades.Values
}

struct StoryMorphTimeline {
    let plan: StoryMorphPlan
    let samples: [StoryMorphSample]
    let frames: Value

    init(plan: StoryMorphPlan, contentSize: CGSize, fades: StoryMorphFades) {
        self.plan = plan
        let times = StoryMorphSampling.times(duration: plan.duration)
        let states = times.map { plan.state(at: $0).motionValue }
        let result = storyViewerMotion("timeline", .list(states), [.double(contentSize.width), .double(contentSize.height)], fades.config)
        frames = result["frames"] ?? .null
        samples = zip(times, frames.asList ?? []).compactMap { time, value in
            guard case let .record(frame) = value else { return nil }
            return StoryMorphSample(time: time, geometry: StoryMorphGeometry(frame), fades: .decode(frame["fades"]))
        }
    }

    var keyTimes: [NSNumber] {
        let duration = self.plan.duration
        if duration <= 0 {
            return [0]
        }
        return self.samples.map { NSNumber(value: $0.time / duration) }
    }
}

enum StoryMorphImageShape {
    static func cornerRadius(of image: PlatformImage, displaySize: CGSize) -> CGFloat? {
        let side = 128
        guard displaySize.width > 0, displaySize.height > 0, let sampled = image.pixels(width: side, height: side) else {
            return nil
        }
        return StoryMorphOutline.cornerRadius(rgba: [UInt8](sampled.premultipliedRGBA), side: side, displaySize: displaySize)
    }
}
