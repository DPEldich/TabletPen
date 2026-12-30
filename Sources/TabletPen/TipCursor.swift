import AppKit

// Use a native cursor so movement stays independent of page rendering. All
// geometry is in view points with the contact point at the center of the image.
struct TipCursor: Equatable {
    let tool: Tool
    let diameter: CGFloat
    let rgb: Int

    init(tool: Tool, width: CGFloat, eraser: Eraser, color: Int, scale: CGFloat) {
        self.tool = tool
        rgb = tool == .eraser ? 0 : color
        let size = (tool == .eraser ? eraser.diameter : width) * scale
        // Bound bitmap allocations even on exceptionally large displays.
        diameter = min(384, max(0.1, (size * 4).rounded() / 4))
    }

    private var side: CGFloat { max(20, ceil(diameter / 2 + 4) * 2) }

    func makeCursor() -> NSCursor {
        let size = NSSize(width: side, height: side)
        let image = NSImage(size: size)
        for scale: CGFloat in [1, 2] {
            let pixels = Int(side * scale)
            guard let context = CGContext(data: nil, width: pixels, height: pixels,
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            context.translateBy(x: CGFloat(pixels)/2, y: CGFloat(pixels)/2)
            context.scaleBy(x: scale, y: -scale)
            draw(in: context, scale: scale)
            guard let bitmap = context.makeImage() else { continue }
            let rep = NSBitmapImageRep(cgImage: bitmap)
            rep.size = size
            image.addRepresentation(rep)
        }
        guard !image.representations.isEmpty else { return .crosshair }
        return NSCursor(image: image, hotSpot: NSPoint(x: side/2, y: side/2))
    }

    private func draw(in ctx: CGContext, scale: CGFloat) {
        let dark = NSColor(rgb: 0x17191F, alpha: 0.85).cgColor
        let light = NSColor.white.withAlphaComponent(0.92).cgColor
        func outline(_ path: CGPath) {
            ctx.addPath(path)
            ctx.setStrokeColor(light)
            ctx.setLineWidth(2.5)
            ctx.strokePath()
            ctx.addPath(path)
            ctx.setStrokeColor(dark)
            ctx.setLineWidth(1)
            ctx.strokePath()
        }
        func circle(_ diameter: CGFloat) -> CGRect {
            CGRect(x: -diameter/2, y: -diameter/2, width: diameter, height: diameter)
        }

        if tool == .eraser {
            outline(CGPath(ellipseIn: circle(diameter), transform: nil))
            if diameter >= 7 {
                ctx.setFillColor(light)
                ctx.fillEllipse(in: circle(3.5))
                ctx.setFillColor(dark)
                ctx.fillEllipse(in: circle(1.7))
            }
            return
        }

        let marker = tool == .marker
        let fountain = tool == .fountain
        let size = max(diameter, max(1.5, 2 / scale))
        let bounds = circle(size)
        var transform = fountain ? Mark.Nib.fountainTransform : .identity
        let tip = marker ? CGPath(rect: bounds, transform: nil) : CGPath(ellipseIn: bounds, transform: &transform)
        // A thin guide around very small tips keeps subpixel ink easy to find.
        // Give subpixel strokes a visible center on both display densities.
        if diameter < 6 {
            outline(CGPath(ellipseIn: circle(10), transform: nil))
            let brightness = 299 * (rgb >> 16 & 255) + 587 * (rgb >> 8 & 255) + 114 * (rgb & 255)
            ctx.addPath(tip)
            ctx.setStrokeColor(brightness > 145_000 ? dark : light)
            ctx.setLineWidth(1.5)
            ctx.strokePath()
        } else {
            outline(tip)
        }
        ctx.addPath(tip)
        ctx.setFillColor(NSColor(rgb: rgb, alpha: marker ? 0.38 : 1).cgColor)
        ctx.fillPath()
    }
}
