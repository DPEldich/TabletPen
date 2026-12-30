import AppKit

// The in-flight, opaque pen stroke lives above the page bitmap. The quadratic
// midpoint rule is the same as Renderer.draw. Only the last segment is tentative.
final class InkPreview {
    private struct PointBounds {
        var minX: CGFloat
        var minY: CGFloat
        var maxX: CGFloat
        var maxY: CGFloat

        init(_ point: CGPoint) {
            minX = point.x
            minY = point.y
            maxX = point.x
            maxY = point.y
        }

        mutating func include(_ point: CGPoint) {
            minX = min(minX, point.x)
            minY = min(minY, point.y)
            maxX = max(maxX, point.x)
            maxY = max(maxY, point.y)
        }

        func padded(by pad: CGFloat, including point: CGPoint) -> CGRect {
            let x0 = min(minX, point.x)
            let y0 = min(minY, point.y)
            let x1 = max(maxX, point.x)
            let y1 = max(maxY, point.y)
            return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
                .insetBy(dx: -pad, dy: -pad).integral
        }
    }

    private let clip = CALayer()
    private let ink: CGColor
    private let width: CGFloat
    private let pad: CGFloat
    private let nib: CGAffineTransform
    private let mapping: CGAffineTransform
    private var tail = CAShapeLayer()
    private var tailBounds = CGRect.null
    private var curve: CGMutablePath?
    private var curveStart: CGPoint
    private var curveBounds: PointBounds
    private var last: CGPoint
    private var count = 1
    private(set) var pieces = 1

    init?(host: CALayer, visible: CGRect, pageToLayer: CGAffineTransform, stroke: Mark) {
        guard !visible.isEmpty, let p = stroke.points.first, !stroke.highlight else { return nil }
        let scale = abs(pageToLayer.a)
        width = stroke.width * scale
        pad = width / 2 + 3
        ink = NSColor(rgb: stroke.color).cgColor
        // Normalize the nib before stroking, then restore its angle on the layer.
        // Account for AppKit backing layers with either vertical orientation.
        var t = stroke.nib == .fountain ? Mark.Nib.fountainTransform : .identity
        if pageToLayer.d < 0 { t.b = -t.b; t.c = -t.c }
        nib = t
        var transform = pageToLayer
        transform.tx -= visible.minX
        transform.ty -= visible.minY
        mapping = transform.concatenating(t.inverted())
        let origin = p.applying(mapping)
        curveStart = origin
        curveBounds = PointBounds(origin)
        last = origin

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        clip.name = "InkPreview"
        clip.frame = visible
        clip.masksToBounds = true
        clip.contentsScale = host.contentsScale
        host.addSublayer(clip)
        installTail(filled: true)
        let dot = CGRect(origin: origin, size: .zero).insetBy(dx: -width/2, dy: -width/2)
        updateLayer(CGPath(ellipseIn: dot, transform: nil),
                    box: dot.insetBy(dx: -pad, dy: -pad).integral)
    }

    private func installTail(filled: Bool = false) {
        tailBounds = .null
        tail.anchorPoint = .zero
        tail.contentsScale = clip.contentsScale
        tail.setAffineTransform(nib)
        tail.lineWidth = width
        tail.lineCap = .round
        tail.lineJoin = .round
        tail.fillColor = filled ? ink : nil
        tail.strokeColor = filled ? nil : ink
        clip.addSublayer(tail)
    }

    // Keep the render surface close to the ink instead of allocating a
    // viewport-sized backing for each dot or section of a long stroke.
    private func updateLayer(_ path: CGPath, box: CGRect) {
        if box != tailBounds {
            let moved = tailBounds.isNull || box.origin != tailBounds.origin
            tailBounds = box
            tail.bounds = box
            if moved { tail.position = box.origin.applying(nib) }
        }
        tail.path = path
    }

    private func tentativePath(to next: CGPoint) -> CGMutablePath {
        let path: CGMutablePath
        if let curve {
            if let copy = curve.mutableCopy() {
                path = copy
            } else {
                path = CGMutablePath()
                path.addPath(curve)
            }
        } else {
            path = CGMutablePath()
            path.move(to: curveStart)
        }
        path.addLine(to: next)
        return path
    }

    func append(_ point: CGPoint) {
        let next = point.applying(mapping)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if count == 1 {
            tail.fillColor = nil
            tail.strokeColor = ink
        } else {
            let mid = (last + next) * 0.5
            let active: CGMutablePath
            if let curve {
                active = curve
            } else {
                active = CGMutablePath()
                active.move(to: curveStart)
                curve = active
            }
            active.addQuadCurve(to: mid, control: last)
            curveBounds.include(last)
            // Bound the cost of copying and tessellating the path even for
            // continuous handwriting. Finished sections never change again.
            if count % 96 == 0 {
                updateLayer(active, box: curveBounds.padded(by: pad, including: mid))
                curve = nil
                curveStart = mid
                curveBounds = PointBounds(mid)
                tail = CAShapeLayer()
                installTail()
                pieces += 1
            }
        }
        updateLayer(tentativePath(to: next), box: curveBounds.padded(by: pad, including: next))
        last = next
        count += 1
    }

    func remove() { clip.removeFromSuperlayer() }
}
