import Foundation
import XCTest
import StoryMorphMotion

final class StoryMorphPlanTests: XCTestCase {
    private let avatar = StoryMorphShape(rect: CGRect(origin: CGPoint(x: 32, y: 410), size: CGSize(width: 50, height: 50)), cornerRadius: 25)
    private let story = StoryMorphShape(rect: CGRect(origin: CGPoint(x: 397.5, y: 20), size: CGSize(width: 405, height: 720)), cornerRadius: 10)

    private func openPlan() -> StoryMorphPlan {
        return StoryMorphPlan(from: self.avatar.state(openness: 0), to: self.story.state(openness: 1), springs: .expand)
    }

    func testDurationsStayInteractive() {
        let open = self.openPlan().duration
        XCTAssertGreaterThan(open, 0.35)
        XCTAssertLessThan(open, 0.75)
        let close = StoryMorphPlan(from: self.story.state(openness: 1), to: self.avatar.state(openness: 0), springs: .collapse).duration
        XCTAssertGreaterThan(close, 0.25)
        XCTAssertLessThan(close, 0.5)
    }

    func testPlanSettlesAndVelocityIsTheDerivative() {
        let plan = self.openPlan()
        XCTAssertEqual(plan.state(at: 0), plan.from)
        XCTAssertEqual(plan.state(at: plan.duration), plan.to)
        var t = plan.duration * 0.98
        while t < plan.duration {
            let state = plan.state(at: t)
            XCTAssertEqual(state.size.height, plan.to.size.height, accuracy: 0.25)
            XCTAssertEqual(state.center.x, plan.to.center.x, accuracy: 0.25)
            t += 0.001
        }
        for t in stride(from: 0.01, to: plan.duration - 0.01, by: 0.037) {
            let h = 1e-6
            let numeric = (plan.state(at: t + h).size.height - plan.state(at: t - h).size.height) / (2 * h)
            XCTAssertEqual(plan.velocity(at: t).size.height, numeric, accuracy: abs(numeric) * 1e-4 + 1e-2)
        }
    }

    func testInterruptedOpenReversesWithContinuousPositionAndVelocity() {
        let open = self.openPlan()
        for interruptAt in [0.02, 0.08, 0.16, 0.3] {
            let state = open.state(at: interruptAt)
            let velocity = open.velocity(at: interruptAt)
            let close = StoryMorphPlan(from: state, to: self.avatar.state(openness: 0), velocity: velocity, springs: .collapse)
            XCTAssertEqual(close.state(at: 0), state)
            XCTAssertEqual(close.velocity(at: 0), velocity)
            let dt = 1.0 / 2000.0
            let after = close.state(at: dt)
            let spring = StoryMorphSprings.collapse.position
            func predicted(_ x: CGFloat, _ v: CGFloat, _ target: CGFloat) -> CGFloat {
                let acceleration = -spring.omega * spring.omega * Double(x - target) - 2 * spring.damping * spring.omega * Double(v)
                return x + CGFloat(Double(v) * dt + 0.5 * acceleration * dt * dt)
            }
            XCTAssertEqual(after.center.x, predicted(state.center.x, velocity.center.x, self.avatar.state(openness: 0).center.x), accuracy: 0.01)
            XCTAssertEqual(after.center.y, predicted(state.center.y, velocity.center.y, self.avatar.state(openness: 0).center.y), accuracy: 0.01)
            XCTAssertEqual(close.state(at: close.duration), self.avatar.state(openness: 0))
            XCTAssertLessThan(close.duration, 0.6)
        }
    }

    func testAShapeKeepsItsRectAndRoundness() {
        let state = self.story.state(openness: 1)
        XCTAssertEqual(state.center.x, 600)
        XCTAssertEqual(state.center.y, 380)
        XCTAssertEqual(state.roundness, 10 / 202.5, accuracy: 1e-12)
        XCTAssertEqual(StoryMorphShape(rect: state.rect, cornerRadius: 10), self.story)
        XCTAssertEqual(self.avatar.roundness, 1)
        XCTAssertEqual(StoryMorphShape(rect: self.avatar.rect, cornerRadius: 90).roundness, 1)
        XCTAssertEqual(StoryMorphShape(rect: self.avatar.rect, cornerRadius: -4).roundness, 0)
        XCTAssertEqual(StoryMorphShape(rect: CGRect(), cornerRadius: 4).roundness, 0)
    }

    func testOnlyFiniteShapesOfAtLeastOnePointAreValid() {
        func shape(_ x: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat = 0) -> StoryMorphShape {
            return StoryMorphShape(rect: CGRect(origin: CGPoint(x: x, y: 0), size: CGSize(width: width, height: height)), cornerRadius: radius)
        }
        XCTAssertTrue(shape(-5, 1, 1).isValid)
        XCTAssertFalse(shape(0, 0.9, 10).isValid)
        XCTAssertFalse(shape(0, 10, 0).isValid)
        XCTAssertFalse(shape(.nan, 10, 10).isValid)
        XCTAssertFalse(shape(0, 10, .infinity).isValid)
        XCTAssertFalse(shape(0, 10, 10, .nan).isValid)
    }

    func testClosingWithoutADestinationShrinksAroundTheSameCenter() {
        let state = self.story.state(openness: 1)
        let shrunk = state.shrunk(to: 0.9)
        XCTAssertEqual(shrunk.center.x, state.center.x)
        XCTAssertEqual(shrunk.center.y, state.center.y)
        XCTAssertEqual(shrunk.size.width, 364.5, accuracy: 1e-9)
        XCTAssertEqual(shrunk.size.height, 648, accuracy: 1e-9)
        XCTAssertEqual(shrunk.roundness, state.roundness)
        XCTAssertEqual(shrunk.openness, 0)
    }

    func testSamplesCoverTheWholeDurationInDisplaySteps() {
        XCTAssertEqual(StoryMorphSampling.times(duration: 0), [0])
        XCTAssertEqual(StoryMorphSampling.times(duration: -1), [0])
        XCTAssertEqual(StoryMorphSampling.times(duration: 0.001), [0, 0.001])
        let times = StoryMorphSampling.times(duration: 0.5)
        XCTAssertEqual(times.count, 61)
        XCTAssertEqual(times.last, 0.5)
        XCTAssertTrue(zip(times, times.dropFirst()).allSatisfy { $0 < $1 && $1 - $0 <= StoryMorphSampling.step + 1e-12 })
    }
}
