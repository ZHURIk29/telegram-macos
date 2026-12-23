import Colors; import ImageDecodeXPC
import Foundation
import LoomAppKit
import PlatformServices
import SwiftSignalKit
import TelegramCore

let storyPictures = Platform.current.pictures
private let storyMaskColors = (PlatformColor(red: 0, green: 0, blue: 0), PlatformColor(red: 1, green: 1, blue: 1))

func storyPicture(_ image: CGImage) -> PlatformPicture { storyPictures.picture(PlatformImage(image)) }

func storyPicture(_ image: CGImage, stretchedTo size: CGSize) -> PlatformPicture {
    storyPicture(image).transformed(by: CGAffineTransform(scaleX: size.width / CGFloat(image.width), y: size.height / CGFloat(image.height)))
}

struct StoryCreationColorSettings: Codable {
    enum Tool: String {
        case enhance, brightness, contrast, saturation, warmth, fade, highlights, shadows, grain, vignette
    }

    enum Channel: String, CaseIterable {
        case all, red, green, blue
    }

    enum TintBand: Int, CaseIterable {
        case shadows, highlights
    }

    struct Tint: Codable {
        var color: UInt32?
        var intensity: Double = 0.5

        var isActive: Bool { color != nil && intensity > 0 }

        func apply(to channel: Double, shift: Int, band: TintBand) -> Double {
            guard isActive, let color else { return channel }
            let component = Double((color >> shift) & 255) / 255
            let value = band == .shadows ? channel : 1 - channel
            let weight = band == .shadows ? component : 1 - component
            let raised = ((-0.003671 * value + 0.3842) * value + 0.3764) * value + 0.2515
            let tinted = min(1, max(0, value + (raised - value) * weight * min(1, intensity) * 2))
            return band == .shadows ? tinted : 1 - tinted
        }
    }

    struct Blur: Codable {
        enum Mode: Int, Codable, CaseIterable {
            case off, radial, linear
        }

        var mode: Mode = .off
        var intensity: CGFloat = 0.5
        var position = CGPoint(x: 0.5, y: 0.5)
        var size: CGFloat = 0.24
        var falloff: CGFloat = 0.12
        var rotation: CGFloat = 0

        var isActive: Bool { mode != .off && intensity > 0 }

        func apply(to image: PlatformPicture) -> PlatformPicture {
            let bounds = image.extent
            guard isActive, bounds.width > 0, bounds.height > 0 else { return image }
            let y = bounds.minY + bounds.height * position.y
            let center = CGPoint(x: bounds.minX + bounds.width * position.x, y: bounds.maxY - (y - bounds.minY))
            let radius = max(0.01, size) * bounds.width
            let inner = radius * min(0.98, max(0, falloff))
            let mask: PlatformPicture
            if mode == .radial {
                mask = storyPictures.radialGradient(storyMaskColors, center: center, radii: (inner, radius))
            } else {
                let normal = CGPoint(x: -sin(rotation), y: -cos(rotation))
                let sides = [CGFloat(-1), 1].map { sign in
                    storyPictures.linearGradient(storyMaskColors, from: CGPoint(x: center.x + normal.x * inner * sign, y: center.y + normal.y * inner * sign),
                                                 to: CGPoint(x: center.x + normal.x * radius * sign, y: center.y + normal.y * radius * sign))
                }
                mask = sides[0].applying(.maximum(sides[1]))
            }
            let feathered = mask.cropped(to: bounds).applying(.polynomial(0, 0, 3, -2))
            let sigma = (4 + min(1, intensity) * 26).rounded() * bounds.width / 1080
            return image.applying(.blur(sigma: sigma)).applying(.masked(feathered, over: image)).cropped(to: bounds)
        }
    }

    static let identity: [Double] = [0, 0.25, 0.5, 0.75, 1]
    var values: [String: Double] = [:]
    var curves: [String: [Double]] = [:]
    var shadowsTint: Tint?
    var highlightsTint: Tint?
    var blur: Blur?

    func tint(_ band: TintBand) -> Tint {
        (band == .shadows ? shadowsTint : highlightsTint) ?? .init()
    }

    mutating func setTint(_ tint: Tint, for band: TintBand) {
        switch band {
        case .shadows: shadowsTint = tint
        case .highlights: highlightsTint = tint
        }
    }

    static func colorCube(_ tables: [[Float]], dimension: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: dimension * dimension * dimension * 16)
        var offset = 0
        func put(_ value: Float) {
            let bits = value.bitPattern
            bytes[offset] = UInt8(truncatingIfNeeded: bits)
            bytes[offset + 1] = UInt8(truncatingIfNeeded: bits >> 8)
            bytes[offset + 2] = UInt8(truncatingIfNeeded: bits >> 16)
            bytes[offset + 3] = UInt8(truncatingIfNeeded: bits >> 24)
            offset += 4
        }
        for blue in 0 ..< dimension {
            for green in 0 ..< dimension {
                for red in 0 ..< dimension {
                    put(tables[0][red])
                    put(tables[1][green])
                    put(tables[2][blue])
                    put(1)
                }
            }
        }
        return Data(bytes)
    }

    func value(_ tool: Tool) -> Double { values[tool.rawValue] ?? 0 }

    private static let finishing = storyPictures.program("""
        float noiseHash(vec2 coord) {
            return sin(dot(coord, vec2(12.9898, 78.233))) * 43758.5453;
        }

        float grainCorner(vec2 lattice, vec2 relative) {
            float permutation = fract(noiseHash(lattice) * 1.3647) * 2.0 - 1.0;
            float seed = noiseHash(vec2(permutation, 0.5 / 256.0));
            vec2 gradient = (fract(vec2(seed, seed * 1.2154)) * 2.0 - 1.0) * 4.0 - 1.0;
            return dot(gradient, relative);
        }

        float grainNoise(vec2 position) {
            vec2 lattice = (floor(position) + 0.5) / 256.0;
            vec2 fraction = fract(position);
            vec2 blend = fraction * fraction * fraction * (fraction * (fraction * 6.0 - 15.0) + 10.0);
            float unit = 1.0 / 256.0;
            float lower = mix(grainCorner(lattice, fraction),
                grainCorner(lattice + vec2(unit, 0.0), fraction - vec2(1.0, 0.0)), blend.x);
            float upper = mix(grainCorner(lattice + vec2(0.0, unit), fraction - vec2(0.0, 1.0)),
                grainCorner(lattice + vec2(unit), fraction - vec2(1.0)), blend.x);
            return mix(lower, upper, blend.y);
        }

        kernel vec4 finishStoryColor(__sample sample, vec2 origin, vec2 size, float vignette, float grain) {
            vec4 pixel = unpremultiply(sample);
            vec3 color = pixel.rgb;
            vec2 position = (destCoord() - origin) / size;
            position.y = 1.0 - position.y;
            vec2 centered = position - 0.5;
            if (abs(vignette) > 0.0) {
                float distance = length(centered) / sqrt(0.5) * 0.7;
                float power = 1.0 / (1.0 - 0.62);
                float curve = distance > 0.5 ? 1.0 - pow(2.0 - 2.0 * distance, power) * 0.5 : pow(2.0 * distance, power) * 0.5;
                float amount = curve * abs(vignette) * 0.645;
                vec3 tone = vignette < 0.0 ? 1.0 - color : color;
                vec3 shaded = pow(clamp(tone, 0.0, 1.0), vec3(1.0 / (1.0 - amount))) * (1.0 - amount * amount);
                color = vignette < 0.0 ? 1.0 - shaded : shaded;
            }
            if (grain > 0.0) {
                float sine = sin(1.425);
                float cosine = cos(1.425);
                vec2 rotated = vec2(centered.x * cosine - centered.y * sine, centered.x * sine + centered.y * cosine) + 0.5;
                float luminance = clamp(dot(color, vec3(0.299, 0.587, 0.114)), 0.0, 1.0);
                float weight = 1.0 - pow(clamp(1.0 - smoothstep(0.0, 0.2, luminance) + luminance, 0.0, 1.0), 4.0);
                color += vec3(grainNoise(rotated * size / 2.3) * weight * grain * 0.04);
            }
            return premultiply(vec4(clamp(color, 0.0, 1.0), pixel.a));
        }
    """)

    func transform(allowGrain: Bool = true) -> (PlatformPicture) -> PlatformPicture {
        let channels = [Channel.red, .green, .blue].map { curves[$0.rawValue] ?? Self.identity }
        let cube: Data?
        let dimension = 16
        if channels.allSatisfy({ $0 == Self.identity || $0.count != 5 }) {
            cube = nil
        } else {
            let tables = channels.map { points in
                let points = points.count == 5 ? points : Self.identity
                return (0 ..< dimension).map { index -> Float in
                    let coordinate = Double(index) / Double(dimension - 1) * 4
                    let lower = min(3, Int(coordinate))
                    let fraction = coordinate - Double(lower)
                    return Float(points[lower] + (points[lower + 1] - points[lower]) * fraction)
                }
            }
            cube = Self.colorCube(tables, dimension: dimension)
        }
        let shadows = tint(.shadows)
        let highlights = tint(.highlights)
        let tintCube: Data?
        if shadows.isActive || highlights.isActive {
            let tables = [16, 8, 0].map { shift in
                (0 ..< dimension).map { index -> Float in
                    let channel = Double(index) / Double(dimension - 1)
                    let shaded = shadows.apply(to: channel, shift: shift, band: .shadows)
                    return Float(highlights.apply(to: shaded, shift: shift, band: .highlights))
                }
            }
            tintCube = Self.colorCube(tables, dimension: dimension)
        } else {
            tintCube = nil
        }
        let master = curves[Channel.all.rawValue]
        let fade = min(1, max(0, value(.fade))) * 0.9
        let vignette = min(1, max(-1, value(.vignette)))
        let grain = allowGrain ? min(1, max(0, value(.grain))) : 0
        return { image in
            var image = image
            let brightness = value(.brightness)
            let contrast = value(.contrast)
            let saturation = value(.saturation)
            if brightness != 0 || contrast != 0 || saturation != 0 {
                image = image.applying(.colorControls(brightness: brightness * 0.4, contrast: 1 + contrast * 0.7, saturation: 1 + saturation))
            }
            if value(.warmth) != 0 {
                image = image.applying(.temperature(neutral: 6500, target: 6500 - value(.warmth) * 2300))
            }
            if value(.shadows) != 0 || value(.highlights) != 0 {
                image = image.applying(.highlightShadow(highlights: 1 + value(.highlights), shadows: value(.shadows)))
            }
            if fade > 0 {
                image = image.applying(.encodeSRGB).applying(.polynomial(0.2878 * fade, 1 - 1.1603 * fade, 1.708 * fade, -0.9772 * fade)).applying(.decodeSRGB)
            }
            if let tintCube {
                image = image.applying(.encodeSRGB).applying(.colorCube(tintCube, dimension: dimension)).applying(.decodeSRGB)
            }
            if let master, master.count == 5, master != Self.identity {
                image = image.applying(.toneCurve(master))
            }
            if let cube {
                image = image.applying(.colorCube(cube, dimension: dimension))
            }
            let extent = image.extent
            if (vignette != 0 || grain > 0), let finished = Self.finishing?.apply(in: extent, [
                .picture(image.applying(.encodeSRGB)), .vector([extent.minX, extent.minY]), .vector([extent.width, extent.height]), .number(vignette), .number(grain),
            ]) {
                image = finished.applying(.decodeSRGB)
            }
            return blur?.apply(to: image) ?? image
        }
    }
}

struct StoryCreationFraming: Codable {
    var angle: CGFloat
    private let landscapeFit: Bool?
    private let top: UInt32
    private let bottom: UInt32

    var fitsLandscape: Bool { landscapeFit == true }
    var hasBackdrop: Bool { fitsLandscape || angle != 0 }

    static func forImport(_ poster: CGImage) -> Self? {
        guard poster.width >= poster.height else { return nil }
        return Self(angle: 0, source: poster, landscapeFit: true)
    }

    static func forVideoImport(_ url: URL) -> Self? {
        guard let movie = storyMovieFile(url), let track = movie.video else { return nil }
        let size = track.orientedSize
        guard size.width >= size.height, let poster = StoryCreationRendering.videoPreview(movie) else { return nil }
        return forImport(poster)
    }

    init(angle: CGFloat, source: CGImage, landscapeFit: Bool? = nil) {
        self.angle = angle
        self.landscapeFit = landscapeFit
        let bytes = PlatformImage(source).pixels(width: 5, height: 5, colorSpace: .sRGB).map { [UInt8]($0.premultipliedRGBA) }
        func rgb(row: Int) -> UInt32 {
            let start = (row * 5 + 2) * 4
            return (bytes?[start ..< start + 3] ?? []).reduce(UInt32(0)) { sum, byte in sum << 8 | UInt32(byte) }
        }
        (top, bottom) = (rgb(row: 0), rgb(row: 4))
    }

    private static func color(_ rgb: UInt32) -> PlatformColor {
        PlatformColor(red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255)
    }

    func gradient(in bounds: CGRect) -> PlatformPicture {
        storyPictures.linearGradient((Self.color(bottom), Self.color(top)), from: CGPoint(x: 0, y: bounds.minY), to: CGPoint(x: 0, y: bounds.maxY)).cropped(to: bounds)
    }
}

enum StoryDualCameraCorner: Int {
    case topRight, topLeft, bottomRight, bottomLeft

    func placement(in size: CGSize) -> StoryCreationVideoNote.Placement {
        guard size.width > 0, size.height > 0 else { return .init() }
        let left = self == .topLeft || self == .bottomLeft
        let bottom = self == .bottomLeft || self == .bottomRight
        let x = 267.0 / 1080.0
        let y = size.width / size.height * 438.0 / 1080.0
        return StoryCreationVideoNote.Placement(center: CGPoint(x: left ? x : 1 - x, y: bottom ? 1 - y : y), widthFraction: 160.0 / 393.0)
    }
}

enum StoryDualCameraMotion {
    static let duration = 0.5
    static let spring: [CGFloat] = [0, 0.1123, 0.316, 0.5104, 0.665, 0.7777, 0.8558, 0.908, 0.942,
                                   0.9639, 0.9777, 0.9863, 0.9917, 0.9949, 0.9969, 0.9982, 1]

    static func progress(_ time: Double) -> CGFloat {
        let index = max(0, min(1, time / duration)) * Double(spring.count - 1)
        let lower = Int(index)
        let upper = min(spring.count - 1, lower + 1)
        return spring[lower] + (spring[upper] - spring[lower]) * CGFloat(index - Double(lower))
    }
}

struct StoryDualCameraVideo: Codable, Equatable {
    let mainZoom: StoryCaptureZoom
    let insetZoom: StoryCaptureZoom
    var swaps: [Double] = []
    var showsInset = true

    func transition(at time: Double) -> (swapped: Bool, elapsed: Double) {
        var lower = 0
        var upper = swaps.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if swaps[middle] <= time {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        guard lower > 0 else { return (false, StoryDualCameraMotion.duration) }
        let start = swaps[lower - 1]
        return (!lower.isMultiple(of: 2), start == 0 ? StoryDualCameraMotion.duration : time - start)
    }

    func composite(main: PlatformPicture, inset: PlatformPicture?, at time: Double, placement: StoryCreationVideoNote.Placement, size: CGSize,
                   backgroundFrame: (PlatformPicture) -> PlatformPicture, foregroundFrame: (PlatformPicture) -> PlatformPicture) -> PlatformPicture {
        let bounds = CGRect(origin: .zero, size: size)
        guard showsInset, let inset else { return backgroundFrame(main) }
        let transition = transition(at: time)
        let background = transition.swapped ? inset : main
        let foreground = transition.swapped ? main : inset
        let progress = StoryDualCameraMotion.progress(transition.elapsed)
        if progress >= 1 {
            let frame = StoryCreationVideoNote.Frame(image: foregroundFrame(foreground), placement: placement)
            return frame.composited(over: backgroundFrame(background))
        }

        let topDown = placement.frame(in: size)
        let circle = CGRect(x: topDown.minX, y: bounds.maxY - topDown.maxY, width: topDown.width, height: topDown.height)
        let growing = CGRect(x: circle.minX * (1 - progress), y: circle.minY * (1 - progress),
                             width: circle.width + (bounds.width - circle.width) * progress,
                             height: circle.height + (bounds.height - circle.height) * progress)
        let existing = backgroundFrame(foreground)
        let expansion = Self.overlay(backgroundFrame(background), on: existing, in: growing, radius: circle.width / 2 * (1 - progress), alpha: 1)
        let pop = max(0.01, progress)
        let radius = circle.width / 2 * pop
        let appearing = CGRect(x: circle.midX - radius, y: circle.midY - radius, width: 2 * radius, height: 2 * radius)
        return Self.overlay(foregroundFrame(foreground), on: expansion, in: appearing, radius: radius,
                            alpha: min(1, transition.elapsed / 0.2), rotation: placement.rotation ?? 0)
    }

    static func fill(_ image: PlatformPicture, in rect: CGRect, rotation: CGFloat = 0) -> PlatformPicture {
        let scale = max(rect.width / image.extent.width, rect.height / image.extent.height)
        let transform = CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .rotated(by: rotation.isFinite ? -rotation : 0)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -image.extent.midX, y: -image.extent.midY)
        return image.transformed(by: transform).cropped(to: rect)
    }

    private static func overlay(_ source: PlatformPicture, on base: PlatformPicture, in rect: CGRect, radius: CGFloat, alpha: CGFloat, rotation: CGFloat = 0) -> PlatformPicture {
        let mask = storyPictures.roundedRect(rect, radius: radius, color: PlatformColor(red: 1, green: 1, blue: 1, alpha: alpha))
        return fill(source, in: rect, rotation: rotation).applying(.masked(mask, over: base, byAlpha: true)).cropped(to: base.extent)
    }
}

struct StoryRecordedSegment {
    let file: StoryDraftFile
    let zoom: StoryCaptureZoom
}

struct StoryCaptureZoom: Codable, Equatable {
    private struct Sample: Codable, Equatable {
        let time: Double
        let factor: CGFloat
    }

    private var samples: [Sample]

    init(factor: CGFloat = 1, at time: Double = 0) {
        samples = [Sample(time: time.isFinite ? time : 0, factor: Self.clamped(factor))]
    }

    var needsRendering: Bool { samples.contains { $0.factor > 1 } }

    private static func clamped(_ factor: CGFloat) -> CGFloat {
        factor.isFinite ? min(4, max(1, factor)) : 1
    }

    mutating func record(_ factor: CGFloat, at time: Double) {
        guard time.isFinite, let last = samples.last, time >= last.time else { return }
        let factor = Self.clamped(factor)
        guard factor != last.factor else { return }
        let sample = Sample(time: time, factor: factor)
        if time == last.time {
            samples[samples.count - 1] = sample
        } else {
            samples.append(sample)
        }
    }

    func factor(at time: Double) -> CGFloat {
        var lower = 0
        var upper = samples.count
        while lower < upper {
            let index = lower + (upper - lower) / 2
            if samples[index].time <= time {
                lower = index + 1
            } else {
                upper = index
            }
        }
        return samples.isEmpty ? 1 : Self.clamped(samples[max(0, lower - 1)].factor)
    }

    func starting(at time: Double) -> Self {
        var result = Self(factor: factor(at: time))
        for sample in samples where sample.time > time {
            result.record(sample.factor, at: sample.time - time)
        }
        return result
    }

    func frame(_ image: PlatformPicture, at time: Double) -> PlatformPicture {
        let factor = factor(at: time)
        guard factor > 1 else { return image }
        let bounds = image.extent
        let transform = CGAffineTransform(a: factor, b: 0, c: 0, d: factor,
                                          tx: bounds.midX * (1 - factor), ty: bounds.midY * (1 - factor))
        return image.transformed(by: transform).cropped(to: bounds)
    }
}

enum StoryCreationRendering {
    static let aspectRatio: CGFloat = 9.0 / 16.0
    static let maximumVideoDuration: Double = 60
    private static let queue = Queue(name: "StoryCreationRendering")
    private static let renderer = storyPictures.renderer(managesColor: true)

    static func readPhoto(_ url: URL, maximumPixelSize: Int = 4096, client: ImageDecodeClient = .shared) -> CGImage? {
        photoResult(url, maximumPixelSize: maximumPixelSize, client: client)?.image
    }

    static func photoResult(_ url: URL, maximumPixelSize: Int = 4096, client: ImageDecodeClient = .shared) -> ImageDecodeResult? {
        guard let data = isolatedImageData(contentsOf: url) else { return nil }
        var options = ImageDecodeOptions(maxPixelSize: maximumPixelSize)
        options.preserveSourceColorSpace = true
        return client.decodeSynchronously(data, options: options)
    }

    static func photo(_ image: CGImage, adjustments: StoryCreationDrafts.Adjustments, note: StoryCreationVideoNote.Frame? = nil) -> CGImage? {
        let input = storyPicture(image)
        let crop = cropRect(in: input.extent.size, zoom: adjustments.zoom, offset: adjustments.offset, fitsLandscape: adjustments.framing?.fitsLandscape == true)
        let scale = min(1, 1080 / crop.width)
        let bounds = CGRect(origin: .zero, size: CGSize(width: crop.width * scale, height: crop.height * scale)).integral
        let adjusted = enhanced(input, amount: adjustments.enhance)
        let backdrop = adjustments.framing.flatMap { $0.hasBackdrop ? $0.gradient(in: bounds) : nil }
        var output = framed(adjustments.colors?.transform()(adjusted) ?? adjusted, crop: crop, scale: scale, angle: adjustments.framing?.angle ?? 0, backdrop: backdrop)
        if let note {
            output = note.composited(over: output)
        }
        output = adjustments.link?.exportOverlay(size: bounds.size)?.composited(over: output) ?? output
        return renderer.image(output, in: bounds)?.cgImage
    }

    static func notePlacementPreview(_ image: CGImage, adjustments: StoryCreationDrafts.Adjustments,
                                     canvas: (any StoryCanvasEdits)?, time: Double) -> ((StoryCreationVideoNote.Frame) -> CGImage?)? {
        var framing = adjustments
        framing.link = nil
        guard let framed = photo(image, adjustments: framing) else { return nil }
        let base = storyPicture(framed)
        let linkLayer = adjustments.link?.exportOverlay(size: base.extent.size)
        let canvasLayer = canvas?.videoOverlay(size: base.extent.size)?(time).map(storyPicture)
        let overlay = canvasLayer.map { layer in linkLayer.map { layer.composited(over: $0) } ?? layer } ?? linkLayer
        return { note in
            let media = note.composited(over: base)
            return renderer.image(overlay?.composited(over: media) ?? media, in: base.extent)?.cgImage
        }
    }

    static func blurredPreview(_ image: CGImage) -> CGImage? {
        let source = storyPicture(image)
        let scale = 48 / max(source.extent.width, source.extent.height)
        let small = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return renderer.image(small.applying(.blur(sigma: 4)), in: small.extent)?.cgImage
    }

    static let previewSize = CGSize(width: 1080, height: 1920)

    static func videoPreview(_ movie: PlatformMovieFrames?, at time: Double = 0) -> CGImage? {
        movie?.frame(at: time, maximumSize: previewSize)?.cgImage
    }

    static func dualCameraNote(main: PlatformMovieFile?, inset: StoryDraftFile, offset: Double, corner: StoryDualCameraCorner, video: StoryDualCameraVideo) -> StoryCreationVideoNote? {
        guard offset.isFinite, let baseTrack = main?.video,
              let insetTrack = storyMovieFile(inset.url)?.video else { return nil }
        let duration = insetTrack.range.duration.seconds
        let start = baseTrack.range.start.seconds + max(0, offset)
        let timing = StoryCreationVideoNote.Timing(start: start, duration: duration, trimStart: max(0, -offset), trimEnd: duration,
            placement: corner.placement(in: CGSize(width: 9, height: 16)), dualVideo: video)
        return timing.isValid && timing.start < baseTrack.range.end.seconds ? StoryCreationVideoNote(file: inset, timing: timing) : nil
    }

    static func renderCaptureZoom(_ file: StoryDraftFile, zoom: StoryCaptureZoom) -> Signal<StoryDraftFile?, NoError> {
        return Signal { subscriber in
            guard zoom.needsRendering else {
                subscriber.putNext(file)
                subscriber.putCompletion()
                return EmptyDisposable
            }
            guard let movie = storyMovieFile(file.url), let track = movie.video else {
                subscriber.putNext(nil)
                subscriber.putCompletion()
                return EmptyDisposable
            }
            let videoStart = track.range.start.seconds
            let edit = PlatformMovieEdit(pictures: .filter { zoom.frame($0, at: $1.seconds - videoStart) })
            return runExport(Platform.current.movies?.movie(movie, edit), as: .mov, retaining: file, subscriber: subscriber) { $0 }
        } |> runOn(queue)
    }

    static func joinCameraSegments(_ segments: [StoryRecordedSegment]) -> Signal<StoryDraftFile?, NoError> {
        return Signal { subscriber in
            runExport(cameraSegmentMovie(segments), as: .mov, retaining: segments, subscriber: subscriber) { $0 }
        } |> runOn(queue)
    }

    private static func runExport<Output>(_ movie: PlatformMovie?, as container: PlatformMovieContainer, range: PlatformMovieRange? = nil, muted: Bool = false,
                                          retaining sources: Any, subscriber: Subscriber<Output?, NoError>,
                                          output: @escaping (StoryDraftFile) -> Output?) -> Disposable {
        let file = StoryDraftFile.temporary(container == .mov ? "mov" : "mp4")
        let export = movie?.export(to: file.url, as: container, range: range, muted: muted) { succeeded in
            subscriber.putNext(succeeded ? output(file) : nil)
            subscriber.putCompletion()
            _ = sources
        }
        guard let export else {
            subscriber.putNext(nil)
            subscriber.putCompletion()
            return EmptyDisposable
        }
        return ActionDisposable { export.cancel() }
    }

    private static func cameraSegmentMovie(_ segments: [StoryRecordedSegment]) -> PlatformMovie? {
        struct Part {
            let start: PlatformMovieTime
            let end: PlatformMovieTime
            let transform: AffineTransform
            let zoom: StoryCaptureZoom
        }
        let maximum = PlatformMovieTime(seconds: maximumVideoDuration)
        var size: CGSize?
        var cursor = PlatformMovieTime.zero
        var parts: [Part] = []
        var video: [PlatformMovieEdit.Clip] = []
        var audio: [PlatformMovieEdit.Clip] = []
        for segment in segments {
            guard let source = storyMovieFile(segment.file.url), let track = source.video else { return nil }
            let duration = min(track.range.duration, maximum - cursor)
            guard duration > .zero else { break }
            let range = PlatformMovieRange(start: track.range.start, end: track.range.start + duration)
            video.append(.init(url: source.url, track: track.id, source: range, position: cursor))
            if let sound = source.audio.first, let overlap = range.intersection(sound.range) {
                audio.append(.init(url: source.url, track: sound.id, source: overlap, position: cursor + (overlap.start - range.start)))
            }
            let end = cursor + duration
            parts.append(Part(start: cursor, end: end, transform: track.transform, zoom: segment.zoom))
            if size == nil {
                let crop = cropRect(in: track.orientedSize, zoom: 1, offset: .zero)
                size = videoSize(cappedWidth: min(1080, crop.width))
            }
            cursor = end
        }
        guard let size, let last = parts.last else { return nil }
        let timeline = parts
        var edit = PlatformMovieEdit(pictures: .filter { source, time in
            let part = timeline.first { time < $0.end } ?? last
            let zoomed = part.zoom.frame(source.transformed(by: part.transform), at: (time - part.start).seconds)
            let bounds = zoomed.extent
            let crop = cropRect(in: bounds.size, zoom: 1, offset: .zero).offsetBy(dx: bounds.minX, dy: bounds.minY)
            return framed(zoomed, crop: crop, scale: size.width / crop.width, angle: 0, backdrop: nil)
        }, size: size)
        _ = edit.addVideo(video)
        if !audio.isEmpty {
            edit.audio.append(.init(clips: audio, sound: .overlay, isRequired: true))
        }
        return Platform.current.movies?.movie(edit)
    }

    static func videoRange(duration: Double, start: Double?, end: Double?) -> ClosedRange<Double> {
        let available = max(0, duration.isFinite ? duration : 0)
        let lower = min(max(0, start ?? 0), max(0, available - 0.01))
        let upper = max(min(available, lower + 0.01), min(available, lower + maximumVideoDuration, end ?? available))
        return lower ... upper
    }

    static func videoEdit(_ track: PlatformMovieTrack?, adjustments: StoryCreationDrafts.Adjustments, canvas: (any StoryCanvasEdits)? = nil, timeOffset: Double = 0) -> PlatformMovieEdit? {
        guard let track, let processor = videoFrameProcessor(size: track.orientedSize, adjustments: adjustments, canvas: canvas) else { return nil }
        return PlatformMovieEdit(pictures: .filter { processor.render($0, $1.seconds + timeOffset, nil) }, size: processor.size)
    }

    static func plainVideo(_ movie: PlatformMovieFile, adjustments: StoryCreationDrafts.Adjustments, canvas: (any StoryCanvasEdits)?) -> PlatformMovie? {
        videoEdit(movie.video, adjustments: adjustments, canvas: canvas).flatMap { Platform.current.movies?.movie(movie, $0) }
    }

    struct VideoFrameProcessor {
        let size: CGSize
        let background: (PlatformPicture) -> PlatformPicture
        let effects: (PlatformPicture) -> PlatformPicture
        let finish: (PlatformPicture, Double) -> PlatformPicture

        func render(_ source: PlatformPicture, _ time: Double, _ note: StoryCreationVideoNote.Frame?) -> PlatformPicture {
            let frame = background(source)
            return finish(note?.composited(over: frame) ?? frame, time)
        }
    }

    static func videoFrameProcessor(size: CGSize, adjustments: StoryCreationDrafts.Adjustments, canvas: (any StoryCanvasEdits)?) -> VideoFrameProcessor? {
        let framing = adjustments.framing
        let crop = cropRect(in: size, zoom: adjustments.zoom, offset: adjustments.offset, fitsLandscape: framing?.fitsLandscape == true)
        guard crop.width > 0 else { return nil }
        let renderSize = videoSize(cappedWidth: min(crop.width, 1080))
        let scale = renderSize.width / crop.width
        let overlay = adjustments.link?.exportOverlay(size: renderSize)
        let transform = adjustments.colors?.transform(allowGrain: false)
        let backdrop = framing.flatMap { $0.hasBackdrop ? $0.gradient(in: CGRect(origin: .zero, size: renderSize)) : nil }
        let canvasOverlay = canvas?.videoOverlay(size: renderSize)
        let enhance = adjustments.enhance
        let effects: (PlatformPicture) -> PlatformPicture = { source in
            let image = enhanced(source, amount: enhance)
            return transform?(image) ?? image
        }
        return VideoFrameProcessor(size: renderSize, background: { source in
            let sourceCrop = crop.offsetBy(dx: source.extent.minX, dy: source.extent.minY)
            return framed(effects(source), crop: sourceCrop, scale: scale, angle: framing?.angle ?? 0, backdrop: backdrop)
        }, effects: effects, finish: { media, time in
            let linked = overlay?.composited(over: media) ?? media
            if let canvasFrame = canvasOverlay?(time) {
                return storyPicture(canvasFrame).composited(over: linked)
            }
            return linked
        })
    }

    struct DualVideoFrameProcessor {
        let video: StoryDualCameraVideo
        let portrait: CGSize
        let processor: VideoFrameProcessor
        var size: CGSize { processor.size }

        func render(main: PlatformPicture, inset: PlatformPicture?, at time: Double, sourceTime: Double,
                    insetTime: Double, placement: StoryCreationVideoNote.Placement) -> PlatformPicture {
            let main = video.mainZoom.frame(main, at: time)
            let inset = inset.map { video.insetZoom.frame($0, at: insetTime) }
            let frame = video.composite(main: main, inset: inset, at: time, placement: placement, size: size, backgroundFrame: { image in
                processor.background(StoryDualCameraVideo.fill(image, in: CGRect(origin: .zero, size: portrait)))
            }, foregroundFrame: processor.effects)
            return processor.finish(frame, sourceTime)
        }
    }

    static func dualPortraitSize(for sourceSize: CGSize) -> CGSize {
        let crop = cropRect(in: sourceSize, zoom: 1, offset: .zero)
        return videoSize(cappedWidth: min(crop.width, 1080))
    }

    private static func videoSize(cappedWidth: CGFloat) -> CGSize {
        let width = max(18, floor(cappedWidth / 18) * 18)
        return CGSize(width: width, height: width / aspectRatio)
    }

    static func dualVideoFrameProcessor(video: StoryDualCameraVideo, sourceSize: CGSize, adjustments: StoryCreationDrafts.Adjustments,
                                         canvas: (any StoryCanvasEdits)?) -> DualVideoFrameProcessor? {
        let portrait = dualPortraitSize(for: sourceSize)
        guard let processor = videoFrameProcessor(size: portrait, adjustments: adjustments, canvas: canvas) else { return nil }
        return DualVideoFrameProcessor(video: video, portrait: portrait, processor: processor)
    }

    static func dualVideoPreview(main: CGImage, note: StoryCreationVideoNote, at time: Double, baseStart: Double,
                                 adjustments: StoryCreationDrafts.Adjustments, canvas: (any StoryCanvasEdits)?) -> ((StoryCreationVideoNote.Placement) -> CGImage?)? {
        guard let video = note.timing.dualVideo,
              let processor = dualVideoFrameProcessor(video: video, sourceSize: CGSize(width: main.width, height: main.height),
                adjustments: adjustments, canvas: canvas) else { return nil }
        let base = storyPicture(main)
        let inset = video.showsInset ? note.frame(at: time)?.image : nil
        let insetTime = time - note.timing.start + note.timing.trimStart
        return { placement in
            let frame = processor.render(main: base, inset: inset, at: time - baseStart, sourceTime: time,
                                         insetTime: insetTime, placement: placement)
            return renderer.image(frame, in: CGRect(origin: .zero, size: processor.size))?.cgImage
        }
    }

    static func assembleVideo(base: PlatformMovieFile, range: ClosedRange<Double>, adjustments: StoryCreationDrafts.Adjustments,
                              canvas: (any StoryCanvasEdits)?, note: StoryCreationVideoNote?, collage: StoryVideoCollage?,
                              soundtrack: StoryCreationAudioTrack?, photoFrames: ((Double) -> CGImage?)? = nil) -> PlatformMovie? {
        if let collage {
            return collage.compose(range: range, adjustments: adjustments, canvas: canvas, note: note, soundtrack: soundtrack)
        }
        if let note {
            return note.compose(base: base, range: range, adjustments: adjustments, canvas: canvas, soundtrack: soundtrack)
        }
        guard let soundtrack else { return nil }
        return composeWithSoundtrack(base: base, range: range, adjustments: adjustments, canvas: canvas, soundtrack: soundtrack, photoFrames: photoFrames)
    }

    private static func composeWithSoundtrack(base: PlatformMovieFile, range: ClosedRange<Double>, adjustments: StoryCreationDrafts.Adjustments,
                                              canvas: (any StoryCanvasEdits)?, soundtrack: StoryCreationAudioTrack,
                                              photoFrames: ((Double) -> CGImage?)?) -> PlatformMovie? {
        guard let track = base.video, let clip = track.range.intersection(.init(range)) else { return nil }
        var edit: PlatformMovieEdit
        if let photoFrames {
            let size = track.size
            edit = PlatformMovieEdit(pictures: .filter { source, time in
                photoFrames(time.seconds).map { storyPicture($0, stretchedTo: size) } ?? source
            }, size: size, framesPerSecond: 30)
        } else {
            guard let video = videoEdit(track, adjustments: adjustments, canvas: canvas, timeOffset: clip.start.seconds) else { return nil }
            edit = video
        }
        _ = edit.addVideo([.init(url: base.url, track: track.id, source: clip, position: .zero)])
        edit.transform = track.transform
        edit.addSound(of: base, in: clip, at: .zero, as: .original(volume: 1))
        if let song = storyMovieFile(soundtrack.file.url) {
            soundtrack.timing.add(song, sourceStart: soundtrack.sourceStart, to: &edit, story: clip.start.seconds...clip.end.seconds)
        }
        return Platform.current.movies?.movie(edit)
    }

    static func video(_ file: StoryDraftFile, adjustments: StoryCreationDrafts.Adjustments = .init(),
                      note: StoryCreationVideoNote? = nil, canvas: (any StoryCanvasEdits)? = nil, collage: StoryVideoCollage? = nil,
                      soundtrack: StoryCreationAudioTrack? = nil, photoFrames: ((Double) -> CGImage?)? = nil) -> Signal<StoryCreationMedia?, NoError> {
        return Signal { subscriber in
            guard let source = storyMovieFile(file.url) else {
                subscriber.putNext(nil)
                subscriber.putCompletion()
                return EmptyDisposable
            }
            let range = videoRange(duration: collage?.duration ?? source.duration, start: adjustments.trimStart, end: adjustments.trimEnd)
            let duration = range.upperBound - range.lowerBound
            let assembled = assembleVideo(base: source, range: range, adjustments: adjustments, canvas: canvas, note: note,
                                          collage: collage, soundtrack: soundtrack, photoFrames: photoFrames)
            let isPlain = note == nil && collage == nil && soundtrack == nil
            guard duration > 0, let movie = assembled ?? (isPlain ? plainVideo(source, adjustments: adjustments, canvas: canvas) : nil) else {
                subscriber.putNext(nil)
                subscriber.putCompletion()
                return EmptyDisposable
            }
            let start = PlatformMovieTime(seconds: range.lowerBound)
            let trim = assembled == nil ? PlatformMovieRange(start: start, end: start + PlatformMovieTime(seconds: duration)) : nil
            return runExport(movie, as: .mp4, range: trim, muted: adjustments.muted == true,
                             retaining: (file, note, collage, soundtrack), subscriber: subscriber) { result in
                let written = storyMovieFile(result.url)
                let selectedCover = adjustments.coverTime.map { max(0, min($0 - range.lowerBound, duration - 0.1)) }
                guard let preview = videoPreview(written, at: selectedCover ?? 0) ?? videoPreview(written) else { return nil }
                return StoryCreationMedia(preview: preview, dimensions: PixelDimensions(movie.size),
                    content: .video(result, duration: duration, coverTime: selectedCover),
                    mediaAreas: (adjustments.link.map { [$0.area] } ?? []) + (canvas?.mediaAreas ?? []))
            }
        } |> runOn(queue)
    }

    static func reframedCrop(in size: CGSize, zoom: CGFloat, offset: CGPoint, translation: CGPoint, scale: CGFloat,
                             anchor: CGPoint, fitsLandscape: Bool = false) -> (zoom: CGFloat, offset: CGPoint) {
        let oldCrop = cropRect(in: size, zoom: zoom, offset: offset, fitsLandscape: fitsLandscape)
        let newZoom = min(4, max(1, zoom * scale))
        let newSize = CGSize(width: oldCrop.width * zoom / newZoom, height: oldCrop.height * zoom / newZoom)
        let x = oldCrop.minX + anchor.x * (oldCrop.width - newSize.width) - translation.x * newSize.width
        let y = oldCrop.minY + anchor.y * (oldCrop.height - newSize.height) - translation.y * newSize.height
        let origin = CGPoint(x: cropOrigin(x, available: size.width - newSize.width),
                             y: cropOrigin(y, available: size.height - newSize.height))
        return (newZoom, CGPoint(x: (origin.x - (size.width - newSize.width) / 2) / newSize.width,
                                 y: (origin.y - (size.height - newSize.height) / 2) / newSize.height))
    }

    static func cropRect(in size: CGSize, zoom: CGFloat, offset: CGPoint, fitsLandscape: Bool = false) -> CGRect {
        let width = (fitsLandscape ? size.width : min(size.width, size.height * aspectRatio)) / zoom
        let height = width / aspectRatio
        let x = (size.width - width) / 2 + offset.x * width
        let y = (size.height - height) / 2 + offset.y * height
        return CGRect(x: cropOrigin(x, available: size.width - width), y: cropOrigin(y, available: size.height - height),
                      width: width, height: height)
    }

    static func sourceToStoryTransform(size: CGSize, zoom: CGFloat, offset: CGPoint, framing: StoryCreationFraming?) -> CGAffineTransform {
        let crop = cropRect(in: size, zoom: zoom, offset: offset, fitsLandscape: framing?.fitsLandscape == true)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        return CGAffineTransform(scaleX: 1 / crop.width, y: 1 / crop.height)
            .translatedBy(x: -crop.minX, y: crop.maxY - size.height)
            .translatedBy(x: center.x, y: center.y)
            .rotated(by: -(framing?.angle ?? 0))
            .translatedBy(x: -center.x, y: -center.y)
    }

    private static func cropOrigin(_ origin: CGFloat, available: CGFloat) -> CGFloat {
        min(max(min(0, available), origin), max(0, available))
    }

    private static func framed(_ image: PlatformPicture, crop: CGRect, scale: CGFloat, angle: CGFloat, backdrop: PlatformPicture?) -> PlatformPicture {
        let center = CGPoint(x: image.extent.midX, y: image.extent.midY)
        let rotation = CGAffineTransform(translationX: center.x, y: center.y)
            .rotated(by: angle).translatedBy(x: -center.x, y: -center.y)
        let output = (angle == 0 ? image : image.transformed(by: rotation)).cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return backdrop.map { output.composited(over: $0) } ?? output
    }

    private static func enhanced(_ image: PlatformPicture, amount: CGFloat) -> PlatformPicture {
        guard amount != 0 else { return image }
        return image.applying(.colorControls(brightness: 0, contrast: 1 + amount * 0.3, saturation: 1 + amount * 0.4))
    }
}

private extension StoryCreationLink {
    func exportOverlay(size: CGSize) -> PlatformPicture? { overlay(size: size).map(storyPictures.picture) }
}
