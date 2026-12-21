import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let output = root.appendingPathComponent("work/AppIcon.png")
let size = 1024

guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fatalError("Unable to create bitmap")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
guard let context = NSGraphicsContext.current?.cgContext else {
    fatalError("Unable to create graphics context")
}

let rect = CGRect(x: 64, y: 64, width: 896, height: 896)
let rounded = NSBezierPath(roundedRect: rect, xRadius: 212, yRadius: 212)

context.saveGState()
rounded.addClip()
let background = NSGradient(colors: [
    NSColor(calibratedRed: 0.035, green: 0.045, blue: 0.095, alpha: 1),
    NSColor(calibratedRed: 0.09, green: 0.045, blue: 0.16, alpha: 1),
    NSColor(calibratedRed: 0.035, green: 0.10, blue: 0.16, alpha: 1)
])!
background.draw(
    from: CGPoint(x: 170, y: 900),
    to: CGPoint(x: 850, y: 100),
    options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation]
)

for (center, radius, color) in [
    (CGPoint(x: 260, y: 280), CGFloat(360), NSColor.cyan.withAlphaComponent(0.14)),
    (CGPoint(x: 760, y: 640), CGFloat(330), NSColor.magenta.withAlphaComponent(0.14))
] {
    let colors = [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray
    if let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors,
        locations: [0, 1]
    ) {
        context.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: radius,
            options: []
        )
    }
}
context.restoreGState()

// Touch Bar 底座
let barRect = CGRect(x: 164, y: 366, width: 696, height: 292)
let barPath = NSBezierPath(roundedRect: barRect, xRadius: 74, yRadius: 74)
NSGradient(colors: [
    NSColor(calibratedWhite: 0.10, alpha: 0.98),
    NSColor(calibratedWhite: 0.015, alpha: 0.98)
])!.draw(in: barPath, angle: -90)
NSColor.white.withAlphaComponent(0.18).setStroke()
barPath.lineWidth = 5
barPath.stroke()

// 彩色频谱方块
let count = 17
for index in 0..<count {
    let position = CGFloat(index) / CGFloat(count - 1)
    let height: CGFloat = 58 + 142 * abs(sin(CGFloat(index) * 0.67 + 0.4))
    let width: CGFloat = 25
    let x = 205 + position * 614
    let y = 512 - height / 2
    let block = NSBezierPath(
        roundedRect: CGRect(x: x, y: y, width: width, height: height),
        xRadius: 10,
        yRadius: 10
    )
    let hue = 0.48 + position * 0.43
    let top = NSColor(calibratedHue: hue.truncatingRemainder(dividingBy: 1), saturation: 0.82, brightness: 1, alpha: 1)
    let bottom = NSColor(calibratedHue: (0.36 + position * 0.54).truncatingRemainder(dividingBy: 1), saturation: 0.94, brightness: 0.80, alpha: 1)
    NSGradient(starting: bottom, ending: top)?.draw(in: block, angle: 90)
    block.lineWidth = 1
    NSColor.white.withAlphaComponent(0.26).setStroke()
    block.stroke()
}

context.saveGState()
let highlight = NSBezierPath(
    roundedRect: CGRect(x: 184, y: 598, width: 656, height: 34),
    xRadius: 17,
    yRadius: 17
)
NSColor.white.withAlphaComponent(0.055).setFill()
highlight.fill()
context.restoreGState()

NSGraphicsContext.restoreGraphicsState()

try FileManager.default.createDirectory(
    at: output.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Unable to create PNG")
}
try png.write(to: output)
print(output.path)
