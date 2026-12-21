import AppKit
import CoreGraphics
import CoreImage

struct ArtworkTheme {
    let primary: CGColor
    let secondary: CGColor
    let track: CGColor
    let primaryRGB: RGBColor
    let secondaryRGB: RGBColor
    let wallpaperImage: CGImage?

    static let fallback = ArtworkTheme(
        primary: NSColor.systemCyan.cgColor,
        secondary: NSColor.systemPink.cgColor,
        track: NSColor.white.withAlphaComponent(0.16).cgColor,
        primaryRGB: RGBColor(red: 80 / 255, green: 224 / 255, blue: 230 / 255),
        secondaryRGB: RGBColor(red: 255 / 255, green: 88 / 255, blue: 142 / 255),
        wallpaperImage: nil
    )

    static let initialRandom = ArtworkTheme.random()

    static func random() -> ArtworkTheme {
        let baseHue = Float.random(in: 0...1)
        let direction: Float = Bool.random() ? 1 : -1
        let harmonicSchemes: [Float] = [0.13, 0.20, 0.34, 0.48]
        let hueDistance = (harmonicSchemes.randomElement() ?? 0.20) * direction
        let secondHue = (baseHue + hueDistance + 1)
            .truncatingRemainder(dividingBy: 1)
        let primaryRGB = RGBColor(
            hue: baseHue,
            saturation: Float.random(in: 0.66...0.90),
            brightness: Float.random(in: 0.74...0.94)
        )
        let secondaryRGB = RGBColor(
            hue: secondHue,
            saturation: Float.random(in: 0.60...0.86),
            brightness: Float.random(in: 0.70...0.92)
        )
        return ArtworkTheme(
            primary: primaryRGB.nsColor.cgColor,
            secondary: secondaryRGB.nsColor.cgColor,
            track: NSColor.white.withAlphaComponent(0.17).cgColor,
            primaryRGB: primaryRGB,
            secondaryRGB: secondaryRGB,
            wallpaperImage: nil
        )
    }

    static func extract(from image: NSImage) -> ArtworkTheme {
        guard let cgImage = image.cgImage(
            forProposedRect: nil,
            context: nil,
            hints: nil
        ) else {
            return .fallback
        }

        let size = 32
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .fallback
        }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var weightedRed: Float = 0
        var weightedGreen: Float = 0
        var weightedBlue: Float = 0
        var totalWeight: Float = 0

        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Float(pixels[offset + 3]) / 255
            guard alpha > 0.6 else { continue }
            let red = Float(pixels[offset]) / 255 / alpha
            let green = Float(pixels[offset + 1]) / 255 / alpha
            let blue = Float(pixels[offset + 2]) / 255 / alpha
            let maximum = max(red, green, blue)
            let minimum = min(red, green, blue)
            let brightness = (maximum + minimum) * 0.5
            let delta = maximum - minimum
            let saturation = delta / max(1 - abs(maximum + minimum - 1), 0.001)
            var weight = 0.12 + saturation * 0.88
            if brightness < 0.07 { weight *= 0.25 }
            if brightness > 0.94 { weight *= 0.35 }
            weightedRed += red * weight
            weightedGreen += green * weight
            weightedBlue += blue * weight
            totalWeight += weight
        }

        guard totalWeight > 0 else { return .fallback }
        let average = NSColor(
            deviceRed: CGFloat(weightedRed / totalWeight),
            green: CGFloat(weightedGreen / totalWeight),
            blue: CGFloat(weightedBlue / totalWeight),
            alpha: 1
        )
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        average.getHue(
            &hue,
            saturation: &saturation,
            brightness: &brightness,
            alpha: nil
        )

        let primary = NSColor(
            deviceHue: hue,
            saturation: min(max(saturation + 0.16, 0.52), 0.88),
            brightness: min(max(brightness + 0.16, 0.68), 0.94),
            alpha: 0.94
        )
        let hueShift: CGFloat = hue < 0.5 ? 0.075 : -0.075
        let secondary = NSColor(
            deviceHue: (hue + hueShift).truncatingRemainder(dividingBy: 1),
            saturation: min(max(saturation + 0.08, 0.44), 0.82),
            brightness: min(max(brightness + 0.08, 0.62), 0.90),
            alpha: 0.76
        )
        return ArtworkTheme(
            primary: primary.cgColor,
            secondary: secondary.cgColor,
            track: NSColor.white.withAlphaComponent(0.17).cgColor,
            primaryRGB: primaryRGB(from: primary),
            secondaryRGB: primaryRGB(from: secondary),
            wallpaperImage: blurredWallpaper(from: cgImage)
        )
    }

    private static func primaryRGB(from color: NSColor) -> RGBColor {
        let converted = color.usingColorSpace(.deviceRGB) ?? color
        return RGBColor(
            red: Float(converted.redComponent),
            green: Float(converted.greenComponent),
            blue: Float(converted.blueComponent)
        )
    }

    private static func blurredWallpaper(from source: CGImage) -> CGImage? {
        let side = 96
        guard let context = CGContext(
            data: nil,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .medium
        let sourceAspect = CGFloat(source.width) / CGFloat(source.height)
        let drawRect: CGRect
        if sourceAspect > 1 {
            let width = CGFloat(side) * sourceAspect
            drawRect = CGRect(
                x: (CGFloat(side) - width) * 0.5,
                y: 0,
                width: width,
                height: CGFloat(side)
            )
        } else {
            let height = CGFloat(side) / max(sourceAspect, 0.01)
            drawRect = CGRect(
                x: 0,
                y: (CGFloat(side) - height) * 0.5,
                width: CGFloat(side),
                height: height
            )
        }
        context.draw(source, in: drawRect)
        guard let smallImage = context.makeImage() else { return nil }

        let ciImage = CIImage(cgImage: smallImage)
        let blurred = ciImage
            .clampedToExtent()
            .applyingFilter(
                "CIGaussianBlur",
                parameters: [kCIInputRadiusKey: 19.0]
            )
            .cropped(to: ciImage.extent)
        return CIContext(options: [
            .workingColorSpace: CGColorSpaceCreateDeviceRGB()
        ]).createCGImage(blurred, from: ciImage.extent)
    }
}
