// Renders the 1024 px app icon: the whistle dial on graphite, two whistles counted, the third building.
import AppKit

let size = 1024.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
func rgb(_ hex: Int) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
ctx.setFillColor(rgb(0x1E252B)); ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

let center = CGPoint(x: size / 2, y: size / 2), radius = 300.0, width = 120.0
let gap = 0.07 * 2 * .pi / 3
ctx.setLineWidth(width); ctx.setLineCap(.butt)
func arc(_ from: Double, _ to: Double, _ color: CGColor) {
    // Clockwise from 12 o'clock, like the in-app dial.
    ctx.setStrokeColor(color)
    ctx.addArc(center: center, radius: radius, startAngle: .pi / 2 - from, endAngle: .pi / 2 - to, clockwise: true)
    ctx.strokePath()
}
let span = 2 * Double.pi / 3
for i in 0..<3 {
    let a = Double(i) * span + gap / 2, b = Double(i + 1) * span - gap / 2
    switch i {
    case 0, 1: arc(a, b, rgb(0xF5B700))
    default: arc(a, b, rgb(0x3A454F)); arc(a, a + (b - a) * 0.45, rgb(0x3B5BFF))
    }
}
ctx.setFillColor(rgb(0xC9D2D9))
ctx.fillEllipse(in: CGRect(x: center.x - 70, y: center.y - 70, width: 140, height: 140))

let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
