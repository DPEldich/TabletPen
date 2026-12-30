import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for dimension in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let pixels = dimension * factor
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: CGFloat(pixels)/1024, y: CGFloat(pixels)/1024)
        let shape = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                                 xRadius: 185, yRadius: 185)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.27).cgColor)
        NSColor.white.setFill()
        shape.fill()
        ctx.restoreGState()
        shape.addClip()
        NSGradient(starting: .white, ending: NSColor(white: 0.94, alpha: 1))!.draw(in: shape, angle: -90)
        ctx.setStrokeColor(NSColor(red: 0.76, green: 0.83, blue: 0.94, alpha: 1).cgColor)
        ctx.setLineWidth(6)
        for n in 0..<9 {
            let k = CGFloat(n*96+128)
            ctx.move(to: CGPoint(x:k,y:0)); ctx.addLine(to: CGPoint(x:k,y:1024))
            ctx.move(to: CGPoint(x:0,y:k)); ctx.addLine(to: CGPoint(x:1024,y:k))
        }
        ctx.strokePath()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(38)
        ctx.setStrokeColor(NSColor.systemBlue.cgColor)
        ctx.move(to: CGPoint(x:223,y:356))
        ctx.addCurve(to: CGPoint(x:300,y:266), control1: CGPoint(x:540,y:828), control2: CGPoint(x:265,y:319))
        ctx.addCurve(to: CGPoint(x:508,y:351), control1: CGPoint(x:325,y:228), control2: CGPoint(x:483,y:403))
        ctx.strokePath()
        ctx.translateBy(x: 510, y: 351)
        ctx.rotate(by: -0.66)
        NSColor(white:0.15, alpha:1).setFill()
        NSBezierPath(roundedRect: NSRect(x:-74,y:114,width:148,height:456), xRadius: 72, yRadius:72).fill()
        ctx.move(to: CGPoint(x:-74,y:190)); ctx.addLine(to: CGPoint(x:74,y:190))
        ctx.addLine(to: CGPoint(x:74,y:115)); ctx.addLine(to: CGPoint(x:12,y:0))
        ctx.addLine(to: CGPoint(x:-12,y:0)); ctx.addLine(to: CGPoint(x:-74,y:115)); ctx.fillPath()
        NSColor.systemBlue.setFill()
        ctx.fill(CGRect(x:-74,y:417,width:148,height:34))
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(dimension)x\(dimension)" + (factor == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
