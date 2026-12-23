// Command Line Tools fallback for Macs without actool.
import AppKit

let directory = URL(filePath: CommandLine.arguments[1])
let assets = URL(filePath: CommandLine.arguments[2])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        let factor = CGFloat(pixels) / 1024
        NSGraphicsContext.current!.cgContext.scaleBy(x: factor, y: factor)
        let shape = NSBezierPath(roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832),
                                 xRadius: 186, yRadius: 186)
        NSGradient(starting: NSColor(srgbRed: 0.55, green: 0.52, blue: 1, alpha: 1),
                   ending: NSColor(srgbRed: 0.32, green: 0.29, blue: 0.91, alpha: 1))!.draw(in: shape, angle: -70)
        for layer in ["back", "front"] {
            let svg = NSImage(contentsOf: assets.appending(path: "\(layer).svg"))!
            svg.draw(in: NSRect(x: 68, y: 68, width: 888, height: 888), from: .zero,
                     operation: .sourceOver, fraction: layer == "front" ? 1 : 0.72)
        }
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try image.representation(using: .png, properties: [:])!.write(to:
            directory.appending(path: "icon_\(size)x\(size)\(suffix).png"))
    }
}
