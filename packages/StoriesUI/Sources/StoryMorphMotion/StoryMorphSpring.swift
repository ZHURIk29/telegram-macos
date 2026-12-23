import Foundation

public struct StoryMorphSpring: Equatable {
    public var omega: Double
    public var damping: Double

    public init(omega: Double, damping: Double) {
        self.omega = omega
        self.damping = damping
    }

    public static let position = StoryMorphSpring(omega: 21.0, damping: 0.84)
    public static let width = StoryMorphSpring(omega: 22.5, damping: 0.74)
    public static let height = StoryMorphSpring(omega: 19.0, damping: 0.76)
    public static let roundness = StoryMorphSpring(omega: 15.0, damping: 0.92)
    public static let openness = StoryMorphSpring(omega: 21.0, damping: 1.0)
    public static let collapse = StoryMorphSpring(omega: 23.56, damping: 1.0)

    public func solve(_ t: Double, displacement x0: Double, velocity v0: Double) -> (x: Double, v: Double) {
        if t <= 0 {
            return (x0, v0)
        }
        let w = self.omega
        let z = self.damping
        if z < 1.0 - 1e-6 {
            let wd = w * (1.0 - z * z).squareRoot()
            let e = exp(-z * w * t)
            let a = x0
            let b = (v0 + z * w * x0) / wd
            let c = cos(wd * t)
            let s = sin(wd * t)
            let x = e * (a * c + b * s)
            let v = e * ((b * wd - z * w * a) * c - (a * wd + z * w * b) * s)
            return (x, v)
        } else if z > 1.0 + 1e-6 {
            let r = w * (z * z - 1.0).squareRoot()
            let r1 = -z * w + r
            let r2 = -z * w - r
            let c2 = (v0 - r1 * x0) / (r2 - r1)
            let c1 = x0 - c2
            let e1 = exp(r1 * t)
            let e2 = exp(r2 * t)
            return (c1 * e1 + c2 * e2, c1 * r1 * e1 + c2 * r2 * e2)
        } else {
            let e = exp(-w * t)
            let b = v0 + w * x0
            let x = (x0 + b * t) * e
            let v = (b - w * (x0 + b * t)) * e
            return (x, v)
        }
    }

    public func settlingTime(displacement x0: Double, velocity v0: Double, tolerance: Double) -> Double {
        if abs(x0) <= tolerance && abs(v0) * StoryMorphSampling.step <= tolerance {
            return 0
        }
        let step = StoryMorphSampling.step / 4.0
        var lastOutside: Double = 0
        var t: Double = 0
        while t <= StoryMorphSampling.maximumDuration {
            if abs(self.solve(t, displacement: x0, velocity: v0).x) > tolerance {
                lastOutside = t
            }
            t += step
        }
        return min(StoryMorphSampling.maximumDuration, lastOutside + step)
    }
}

public struct StoryMorphChannel: Equatable {
    public var from: Double
    public var to: Double
    public var velocity: Double
    public var spring: StoryMorphSpring
    public var tolerance: Double

    public init(from: Double, to: Double, velocity: Double, spring: StoryMorphSpring, tolerance: Double) {
        self.from = from
        self.to = to
        self.velocity = velocity
        self.spring = spring
        self.tolerance = tolerance
    }

    public func value(at t: Double) -> Double {
        return self.to + self.spring.solve(t, displacement: self.from - self.to, velocity: self.velocity).x
    }

    public func velocity(at t: Double) -> Double {
        return self.spring.solve(t, displacement: self.from - self.to, velocity: self.velocity).v
    }

    public var settlingTime: Double {
        return self.spring.settlingTime(displacement: self.from - self.to, velocity: self.velocity, tolerance: self.tolerance)
    }
}

public enum StoryMorphSampling {
    public static let step: Double = 1.0 / 120.0
    public static let maximumDuration: Double = 2.0

    public static func times(duration: Double) -> [Double] {
        if duration <= 0 {
            return [0]
        }
        let count = max(1, Int((duration / self.step).rounded(.up)))
        return (0 ... count).map { min(duration, Double($0) * self.step) }
    }
}
