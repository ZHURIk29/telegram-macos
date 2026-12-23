import Foundation
import XCTest
import StoryMorphMotion

final class StoryMorphSpringTests: XCTestCase {
    private func integrate(_ spring: StoryMorphSpring, x0: Double, v0: Double, until t: Double) -> (x: Double, v: Double) {
        let k = spring.omega * spring.omega
        let c = 2 * spring.damping * spring.omega
        func acceleration(_ x: Double, _ v: Double) -> Double {
            return -k * x - c * v
        }
        var x = x0
        var v = v0
        let dt = 1e-5
        var time = 0.0
        while time < t - dt / 2 {
            let k1x = v, k1v = acceleration(x, v)
            let k2x = v + 0.5 * dt * k1v, k2v = acceleration(x + 0.5 * dt * k1x, v + 0.5 * dt * k1v)
            let k3x = v + 0.5 * dt * k2v, k3v = acceleration(x + 0.5 * dt * k2x, v + 0.5 * dt * k2v)
            let k4x = v + dt * k3v, k4v = acceleration(x + dt * k3x, v + dt * k3v)
            x += dt / 6 * (k1x + 2 * k2x + 2 * k3x + k4x)
            v += dt / 6 * (k1v + 2 * k2v + 2 * k3v + k4v)
            time += dt
        }
        return (x, v)
    }

    func testAnalyticSolutionMatchesNumericalIntegration() {
        let springs: [StoryMorphSpring] = [.position, .width, .height, .roundness, .openness, .collapse, StoryMorphSpring(omega: 10, damping: 1.6)]
        for spring in springs {
            for (x0, v0) in [(100.0, 0.0), (-37.5, 800.0), (250.0, -1200.0), (0.0, 300.0)] {
                for t in [0.016, 0.05, 0.13, 0.31, 0.6] {
                    let analytic = spring.solve(t, displacement: x0, velocity: v0)
                    let numeric = self.integrate(spring, x0: x0, v0: v0, until: t)
                    XCTAssertEqual(analytic.x, numeric.x, accuracy: 1e-4, "x \(spring) x0=\(x0) v0=\(v0) t=\(t)")
                    XCTAssertEqual(analytic.v, numeric.v, accuracy: 1e-3, "v \(spring) x0=\(x0) v0=\(v0) t=\(t)")
                }
            }
        }
    }

    private func overshoot(_ spring: StoryMorphSpring) -> Double {
        var minimum = 1.0
        var t = 0.0
        while t < 2 {
            minimum = min(minimum, spring.solve(t, displacement: 1, velocity: 0).x)
            t += 0.0005
        }
        return -minimum
    }

    func testExpandSpringsBounceLikeAContextMenuAndCollapseLandsWithoutBounce() {
        XCTAssertGreaterThan(self.overshoot(.width), 0.01)
        XCTAssertLessThan(self.overshoot(.width), 0.05)
        XCTAssertGreaterThan(self.overshoot(.height), 0.01)
        XCTAssertLessThan(self.overshoot(.height), 0.05)
        XCTAssertLessThan(self.overshoot(.position), 0.012)
        XCTAssertEqual(self.overshoot(.openness), 0, accuracy: 1e-9)
        XCTAssertEqual(self.overshoot(.collapse), 0, accuracy: 1e-9)
    }

    func testSettlingTimeIsTheLastExcursionOutsideTolerance() {
        for spring in [StoryMorphSpring.width, .height, .collapse] {
            let settle = spring.settlingTime(displacement: 600, velocity: 0, tolerance: 0.2)
            XCTAssertGreaterThan(settle, 0.1)
            var t = settle
            while t < settle + 1.5 {
                XCTAssertLessThanOrEqual(abs(spring.solve(t, displacement: 600, velocity: 0).x), 0.2 + 1e-9)
                t += 0.0005
            }
        }
        XCTAssertEqual(StoryMorphSpring.collapse.settlingTime(displacement: 0.1, velocity: 0, tolerance: 0.2), 0)
    }
}
