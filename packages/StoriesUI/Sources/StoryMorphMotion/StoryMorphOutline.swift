import Foundation

public enum StoryMorphOutline {
    public static func cornerRadius(rgba pixels: [UInt8], side: Int, displaySize: CGSize) -> CGFloat? {
        guard side > 0, pixels.count >= side * side * 4, displaySize.width > 0, displaySize.height > 0 else {
            return nil
        }
        func alpha(_ x: Int, _ y: Int) -> UInt8 {
            return pixels[(y * side + x) * 4 + 3]
        }
        let center = side / 2
        if alpha(center, center) < 128 {
            return nil
        }
        var corners: [Int] = []
        for (dx, dy, x0, y0) in [(1, 1, 0, 0), (-1, 1, side - 1, 0), (1, -1, 0, side - 1), (-1, -1, side - 1, side - 1)] {
            var step = 0
            while step < center, alpha(x0 + dx * step, y0 + dy * step) < 128 {
                step += 1
            }
            corners.append(step)
        }
        let inset = CGFloat(corners.max() ?? 0) / CGFloat(side)
        let diagonal: CGFloat = 1.0 - 1.0 / 2.0.squareRoot()
        let half = min(displaySize.width, displaySize.height) / 2.0
        let radius = inset * min(displaySize.width, displaySize.height) / diagonal
        return min(half, max(0, radius))
    }
}
