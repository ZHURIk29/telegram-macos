import Foundation

public struct StoryMorphShape: Equatable {
    public var rect: CGRect
    public var cornerRadius: CGFloat

    public init(rect: CGRect, cornerRadius: CGFloat) {
        self.rect = rect
        self.cornerRadius = cornerRadius
    }

    public var roundness: CGFloat {
        let half = min(abs(self.rect.size.width), abs(self.rect.size.height)) / 2.0
        if half <= 0 {
            return 0
        }
        return max(0, min(1, self.cornerRadius / half))
    }

    public var isValid: Bool {
        let values = [self.rect.origin.x, self.rect.origin.y, self.rect.size.width, self.rect.size.height, self.cornerRadius]
        return values.allSatisfy { $0.isFinite } && abs(self.rect.size.width) >= 1 && abs(self.rect.size.height) >= 1
    }

    public func state(openness: CGFloat) -> StoryMorphState {
        return StoryMorphState(center: CGPoint(x: self.rect.origin.x + self.rect.size.width / 2.0, y: self.rect.origin.y + self.rect.size.height / 2.0), size: CGSize(width: abs(self.rect.size.width), height: abs(self.rect.size.height)), roundness: self.roundness, openness: openness)
    }

    public static func == (lhs: StoryMorphShape, rhs: StoryMorphShape) -> Bool {
        return lhs.rect.origin.x == rhs.rect.origin.x && lhs.rect.origin.y == rhs.rect.origin.y && lhs.rect.size.width == rhs.rect.size.width && lhs.rect.size.height == rhs.rect.size.height && lhs.cornerRadius == rhs.cornerRadius
    }
}

public struct StoryMorphState: Equatable {
    public var center: CGPoint
    public var size: CGSize
    public var roundness: CGFloat
    public var openness: CGFloat

    public init(center: CGPoint, size: CGSize, roundness: CGFloat, openness: CGFloat) {
        self.center = center
        self.size = size
        self.roundness = roundness
        self.openness = openness
    }

    public var rect: CGRect {
        return CGRect(origin: CGPoint(x: self.center.x - self.size.width / 2.0, y: self.center.y - self.size.height / 2.0), size: self.size)
    }

    public func shrunk(to scale: CGFloat) -> StoryMorphState {
        return StoryMorphState(center: self.center, size: CGSize(width: self.size.width * scale, height: self.size.height * scale), roundness: self.roundness, openness: 0)
    }

    public static func == (lhs: StoryMorphState, rhs: StoryMorphState) -> Bool {
        return lhs.center.x == rhs.center.x && lhs.center.y == rhs.center.y && lhs.size.width == rhs.size.width && lhs.size.height == rhs.size.height && lhs.roundness == rhs.roundness && lhs.openness == rhs.openness
    }
}

public struct StoryMorphVelocity: Equatable {
    public var center: CGPoint
    public var size: CGSize
    public var roundness: CGFloat
    public var openness: CGFloat

    public init(center: CGPoint, size: CGSize, roundness: CGFloat, openness: CGFloat) {
        self.center = center
        self.size = size
        self.roundness = roundness
        self.openness = openness
    }

    public static let zero = StoryMorphVelocity(center: CGPoint(), size: CGSize(), roundness: 0, openness: 0)

    public static func == (lhs: StoryMorphVelocity, rhs: StoryMorphVelocity) -> Bool {
        return lhs.center.x == rhs.center.x && lhs.center.y == rhs.center.y && lhs.size.width == rhs.size.width && lhs.size.height == rhs.size.height && lhs.roundness == rhs.roundness && lhs.openness == rhs.openness
    }
}

public struct StoryMorphSprings: Equatable {
    public var position: StoryMorphSpring
    public var width: StoryMorphSpring
    public var height: StoryMorphSpring
    public var roundness: StoryMorphSpring
    public var openness: StoryMorphSpring

    public init(position: StoryMorphSpring, width: StoryMorphSpring, height: StoryMorphSpring, roundness: StoryMorphSpring, openness: StoryMorphSpring) {
        self.position = position
        self.width = width
        self.height = height
        self.roundness = roundness
        self.openness = openness
    }

    public static let expand = StoryMorphSprings(position: .position, width: .width, height: .height, roundness: .roundness, openness: .openness)
    public static let collapse = StoryMorphSprings(position: .collapse, width: .collapse, height: .collapse, roundness: .collapse, openness: .collapse)
}

public struct StoryMorphPlan: Equatable {
    public static let geometryTolerance: Double = 0.2
    public static let unitTolerance: Double = 0.002

    public let centerX: StoryMorphChannel
    public let centerY: StoryMorphChannel
    public let width: StoryMorphChannel
    public let height: StoryMorphChannel
    public let roundness: StoryMorphChannel
    public let openness: StoryMorphChannel
    public let duration: Double
    public let from: StoryMorphState
    public let to: StoryMorphState

    public init(from: StoryMorphState, to: StoryMorphState, velocity: StoryMorphVelocity = .zero, springs: StoryMorphSprings) {
        self.from = from
        self.to = to
        let geometry = StoryMorphPlan.geometryTolerance
        let unit = StoryMorphPlan.unitTolerance
        self.centerX = StoryMorphChannel(from: Double(from.center.x), to: Double(to.center.x), velocity: Double(velocity.center.x), spring: springs.position, tolerance: geometry)
        self.centerY = StoryMorphChannel(from: Double(from.center.y), to: Double(to.center.y), velocity: Double(velocity.center.y), spring: springs.position, tolerance: geometry)
        self.width = StoryMorphChannel(from: Double(from.size.width), to: Double(to.size.width), velocity: Double(velocity.size.width), spring: springs.width, tolerance: geometry)
        self.height = StoryMorphChannel(from: Double(from.size.height), to: Double(to.size.height), velocity: Double(velocity.size.height), spring: springs.height, tolerance: geometry)
        self.roundness = StoryMorphChannel(from: Double(from.roundness), to: Double(to.roundness), velocity: Double(velocity.roundness), spring: springs.roundness, tolerance: unit)
        self.openness = StoryMorphChannel(from: Double(from.openness), to: Double(to.openness), velocity: Double(velocity.openness), spring: springs.openness, tolerance: unit)
        self.duration = [self.centerX, self.centerY, self.width, self.height, self.roundness, self.openness].map { $0.settlingTime }.max() ?? 0
    }

    public func state(at t: Double) -> StoryMorphState {
        if t <= 0 {
            return self.from
        }
        if t >= self.duration {
            return self.to
        }
        return StoryMorphState(
            center: CGPoint(x: self.centerX.value(at: t), y: self.centerY.value(at: t)),
            size: CGSize(width: max(1, self.width.value(at: t)), height: max(1, self.height.value(at: t))),
            roundness: CGFloat(self.roundness.value(at: t)),
            openness: CGFloat(self.openness.value(at: t))
        )
    }

    public func velocity(at t: Double) -> StoryMorphVelocity {
        if t >= self.duration {
            return .zero
        }
        return StoryMorphVelocity(
            center: CGPoint(x: self.centerX.velocity(at: t), y: self.centerY.velocity(at: t)),
            size: CGSize(width: self.width.velocity(at: t), height: self.height.velocity(at: t)),
            roundness: CGFloat(self.roundness.velocity(at: t)),
            openness: CGFloat(self.openness.velocity(at: t))
        )
    }
}
