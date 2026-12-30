import AppKit

// The in-flight, opaque pen stroke lives above the page bitmap. The quadratic
// midpoint rule is the same as Renderer.draw. Only the last segment is tentative.
final class InkPreview {
    private let clip = CALayer()
    private let ink: CGColor
    private let width: CGFloat
    private let nib: CGAffineTransform
    private let mapping: CGAffineTransform
    private var tail = CAShapeLayer()
    private var curve = CGMutablePath()
    private var last: CGPoint
    private var count = 1
    private(set) var pieces = 1

    init?(host: CALayer, visible: CGRect, pageToLayer: CGAffineTransform, stroke: Mark) {
        guard !visible.isEmpty, let p = stroke.points.first, !stroke.highlight else { return nil }
        let scale = abs(pageToLayer.a)
        width = stroke.width * scale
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
        last = p.applying(mapping)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        clip.name = "InkPreview"
        clip.frame = visible
        clip.masksToBounds = true
        clip.contentsScale = host.contentsScale
        host.addSublayer(clip)
        installTail()
        curve.move(to: last)
        tail.fillColor = ink
        tail.strokeColor = nil
        updatePath(CGPath(ellipseIn: CGRect(origin: last, size: .zero)
            .insetBy(dx: -width/2, dy: -width/2), transform: nil))
    }

    private func installTail() {
        tail.anchorPoint = .zero
        tail.contentsScale = clip.contentsScale
        tail.setAffineTransform(nib)
        tail.lineWidth = width
        tail.lineCap = .round
        tail.lineJoin = .round
        tail.fillColor = nil
        tail.strokeColor = ink
        clip.addSublayer(tail)
    }

    // Keep the render surface close to the ink instead of allocating a
    // viewport-sized backing for each dot or section of a long stroke.
    private func updatePath(_ path: CGPath) {
        let pad = width/2 + 3
        let box = path.boundingBox.insetBy(dx: -pad, dy: -pad).integral
        tail.bounds = box
        tail.position = box.origin.applying(nib)
        tail.path = path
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
            curve.addQuadCurve(to: mid, control: last)
            // Bound the cost of copying and tessellating the path even for
            // continuous handwriting. Finished sections never change again.
            if count % 96 == 0 {
                updatePath(curve)
                curve = CGMutablePath()
                curve.move(to: mid)
                tail = CAShapeLayer()
                installTail()
                pieces += 1
            }
        }
        let path = CGMutablePath()
        path.addPath(curve)
        path.addLine(to: next)
        updatePath(path)
        last = next
        count += 1
    }

    func remove() { clip.removeFromSuperlayer() }
}
