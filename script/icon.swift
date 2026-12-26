import AppKit

// Draw the Dockit mark at the target iconset sizes. Preserve the standard outer margin.
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for base in [16, 32, 128, 256, 512] {
    for density in [1, 2] {
        let size = base * density
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let g = ctx.cgContext
        g.scaleBy(x: CGFloat(size) / 128, y: CGFloat(size) / 128)
        g.translateBy(x: 14, y: 114)
        g.scaleBy(x: 1, y: -1)
        let shape = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 100, height: 100), xRadius: 24, yRadius: 24)
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: -3), blur: 5, color: NSColor.black.withAlphaComponent(0.28).cgColor)
        NSColor.systemBlue.setFill()
        shape.fill()
        g.restoreGState()
        NSGradient(colors: [NSColor(red:0.47,green:0.96,blue:1,alpha:1),
                            NSColor(red:0,green:0.48,blue:1,alpha:1),
                            NSColor(red:0.17,green:0.21,blue:0.73,alpha:1)])!.draw(in:shape, angle:75)
        let wave = NSBezierPath()
        func curve(_ x:CGFloat,_ y:CGFloat,_ a:CGFloat,_ b:CGFloat,_ c:CGFloat,_ d:CGFloat) {
            wave.curve(to:NSPoint(x:x,y:y),controlPoint1:NSPoint(x:a,y:b),controlPoint2:NSPoint(x:c,y:d))
        }
        wave.move(to:NSPoint(x:10,y:66))
        curve(60,24,31,62,28,24)
        curve(88,45,76,24,85,35)
        curve(70,37,83,39,76,37)
        curve(10,66,47,37,51,78)
        wave.move(to:NSPoint(x:33,y:75))
        curve(72,44,60,71,52,44)
        curve(89,56,84,44,89,56)
        curve(66,65,76,46,72,58)
        curve(33,75,58,76,47,79)
        NSColor.white.setFill()
        wave.fill()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(base)x\(base)" + (density == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using:.png, properties:[:])!.write(to:output.appendingPathComponent(name))
    }
}
