import Foundation

public enum PluginColorContrast {
    public static let textRatio: CGFloat = 4.5
    public static let markRatio: CGFloat = 3

    public struct RGB: Equatable {
        public let red: CGFloat
        public let green: CGFloat
        public let blue: CGFloat

        public init(red: CGFloat, green: CGFloat, blue: CGFloat) {
            self.red = red
            self.green = green
            self.blue = blue
        }
    }

    public struct Inks: Equatable {
        public let text: RGB?
        public let placeholder: RGB?
        public let accent: RGB?

        public init(text: RGB?, placeholder: RGB?, accent: RGB?) {
            self.text = text
            self.placeholder = placeholder
            self.accent = accent
        }
    }

    public static func luminance(_ color: RGB) -> CGFloat {
        func channel(_ value: CGFloat) -> CGFloat {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(color.red) + 0.7152 * channel(color.green) + 0.0722 * channel(color.blue)
    }

    public static func ratio(_ a: RGB, _ b: RGB) -> CGFloat {
        let la = self.luminance(a), lb = self.luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    public static func worstRatio(_ ink: RGB?, against samples: [RGB]) -> CGFloat {
        guard let ink else { return 0 }
        return samples.map { self.ratio(ink, $0) }.min() ?? 0
    }

    public static func isDark(_ samples: [RGB]) -> Bool {
        !samples.isEmpty && samples.map(self.luminance).reduce(0, +) / CGFloat(samples.count) < 0.18
    }

    public static func isReadable(_ inks: Inks, on samples: [RGB]) -> Bool {
        self.worstRatio(inks.text, against: samples) >= self.textRatio &&
            self.worstRatio(inks.placeholder, against: samples) >= self.markRatio &&
            self.worstRatio(inks.accent, against: samples) >= self.markRatio
    }

    public static func samples(premultipliedRGBA bytes: [UInt8], width: Int, height: Int, columns: Int, rows: Int) -> [RGB] {
        guard width > 0, height > 0, columns > 0, rows > 0, bytes.count / 4 / width >= height else { return [] }
        var result: [RGB] = []
        for y in stride(from: 0, to: height, by: max(1, height / rows)) {
            for x in stride(from: 0, to: width, by: max(1, width / columns)) {
                let start = (y * width + x) * 4
                let alpha = CGFloat(bytes[start + 3])
                func channel(_ offset: Int) -> CGFloat { alpha > 0 ? min(1, CGFloat(bytes[start + offset]) / alpha) : 0 }
                result.append(RGB(red: channel(0), green: channel(1), blue: channel(2)))
            }
        }
        return result
    }
}
