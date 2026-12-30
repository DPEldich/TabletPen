import AppKit

// A shape becomes one ordinary polyline. Editing, clipboard, PDFs and old
// document readers can all use it without introducing another file format.
enum InkShape: String, CaseIterable {
    case line, dashed, dotted, dashDot, arrow, doubleArrow, circleEnd, circleEnds
    case circle, ellipse, capsule, rectangle, square, sidewaysTriangle, triangle, rightTriangle
    case diamond, pentagon, hexagon, heptagon, octagon, nonagon, decagon, star

    private static let lines: [InkShape] = [.line, .dashed, .dotted, .dashDot, .arrow, .doubleArrow, .circleEnd, .circleEnds]
    static let groups: [[InkShape]] = [
        lines,
        [.circle, .ellipse, .capsule, .rectangle, .square, .sidewaysTriangle, .triangle, .rightTriangle],
        [.diamond, .pentagon, .hexagon, .heptagon, .octagon, .nonagon, .decagon, .star]
    ]

    var label: String {
        switch self {
        case .line: return "Đường thẳng"
        case .dashed: return "Nét đứt"
        case .dotted: return "Nét chấm"
        case .dashDot: return "Nét gạch chấm"
        case .circleEnd: return "Đường có một đầu tròn"
        case .circleEnds: return "Đường có hai đầu tròn"
        case .arrow: return "Mũi tên"
        case .doubleArrow: return "Mũi tên hai đầu"
        case .rectangle: return "Hình chữ nhật"
        case .square: return "Hình vuông"
        case .ellipse: return "Hình elip"
        case .circle: return "Hình tròn"
        case .capsule: return "Hình viên nhộng"
        case .sidewaysTriangle: return "Tam giác hướng phải"
        case .rightTriangle: return "Tam giác vuông"
        case .triangle: return "Hình tam giác"
        case .diamond: return "Hình thoi"
        case .pentagon: return "Hình ngũ giác"
        case .hexagon: return "Hình lục giác"
        case .heptagon: return "Hình thất giác"
        case .octagon: return "Hình bát giác"
        case .nonagon: return "Hình chín cạnh"
        case .decagon: return "Hình thập giác"
        case .star: return "Ngôi sao"
        }
    }

    var isLine: Bool { Self.lines.contains(self) }

    var dash: Mark.Dash? {
        switch self {
        case .dashed: return .dashed
        case .dotted: return .dotted
        case .dashDot: return .dashDot
        default: return nil
        }
    }

    // Precompute unit vertices once, including the exact extrema of each shape.
    private static func polygon(_ count: Int, star: Bool = false, flatTop: Bool = false) -> [CGPoint] {
        let vertices = (0..<count).map { i -> CGPoint in
            let angle = 2 * CGFloat.pi * (CGFloat(i) + (flatTop ? 0.5 : 0)) / CGFloat(count)
            let r: CGFloat = star && i % 2 != 0 ? 0.42 : 1
            return CGPoint(x: sin(angle) * r, y: -cos(angle) * r)
        }
        let xs = vertices.map(\.x), ys = vertices.map(\.y)
        let x = xs.min()!, y = ys.min()!, w = xs.max()! - x, h = ys.max()! - y
        return vertices.map { CGPoint(x: ($0.x-x)/w, y: ($0.y-y)/h) }
    }

    private static let templates: [InkShape: [CGPoint]] = [
        .rectangle: [.zero, CGPoint(x: 1,y: 0), CGPoint(x: 1,y: 1), CGPoint(x: 0,y: 1)],
        .triangle: [CGPoint(x: 0.5,y: 0), CGPoint(x: 1,y: 1), CGPoint(x: 0,y: 1)],
        .sidewaysTriangle: [.zero, CGPoint(x: 1,y: 0.5), CGPoint(x: 0,y: 1)],
        .rightTriangle: [.zero, CGPoint(x: 1,y: 1), CGPoint(x: 0,y: 1)],
        .diamond: polygon(4), .pentagon: polygon(5), .hexagon: polygon(6, flatTop: true),
        .heptagon: polygon(7), .octagon: polygon(8, flatTop: true), .nonagon: polygon(9),
        .decagon: polygon(10, flatTop: true), .star: polygon(10, star: true)
    ]
    private static let curves = [64, 128, 256, 512].map { polygon($0) }

    func mark(from start: CGPoint, to end: CGPoint, on size: CGSize, width: CGFloat,
              color: Int, constrained: Bool, scale: CGFloat, unbounded: Bool = false) -> Mark? {
        let pad = width / 2
        guard size.width > width, size.height > width else { return nil }
        func clamp(_ p: CGPoint) -> CGPoint {
            if unbounded { return p }
            return CGPoint(x: max(pad, min(p.x, size.width-pad)), y: max(pad, min(p.y, size.height-pad)))
        }
        let a = clamp(start)
        var d = clamp(end) - a
        let roomX = unbounded ? CGFloat.infinity : d.x < 0 ? a.x-pad : size.width-pad-a.x
        let roomY = unbounded ? CGFloat.infinity : d.y < 0 ? a.y-pad : size.height-pad-a.y
        let threshold = 2 / scale
        var points: [CGPoint]
        if isLine {
            var length = hypot(d.x, d.y)
            if constrained {
                let step = CGFloat.pi / 4
                let angle = (atan2(d.y, d.x) / step).rounded() * step
                let axis = CGPoint(x: cos(angle), y: sin(angle))
                if abs(axis.x) > 1e-8 { length = min(length, roomX / abs(axis.x)) }
                if abs(axis.y) > 1e-8 { length = min(length, roomY / abs(axis.y)) }
                d = axis * length
            }
            guard length >= threshold else { return nil }
            let b = a + d
            points = [a, b]
            if self == .circleEnd || self == .circleEnds {
                let radius = min(max(6, width * 2), length * 0.18)
                let axis = d * (radius / length)
                let normal = CGPoint(x: -axis.y, y: axis.x)
                func ring(at tip: CGPoint, inward v: CGPoint) -> [CGPoint] {
                    let center = tip + v
                    var loop = Self.curves[0].map {
                        clamp(center + v * (1 - 2 * $0.y) + normal * (2 * $0.x - 1))
                    }
                    loop.append(loop[0])
                    return loop
                }
                points = (self == .circleEnds ? ring(at: a, inward: axis) : [a]) + ring(at: b, inward: axis * -1)
            } else if self == .arrow || self == .doubleArrow {
                let head = min(max(12, width * 4), length * 0.32)
                let back = d * (head / length)
                let wing = CGPoint(x: -back.y, y: back.x) * 0.48
                points += [clamp(b-back+wing), b, clamp(b-back-wing)]
                if self == .doubleArrow {
                    points.insert(contentsOf: [clamp(a+back-wing), a, clamp(a+back+wing)], at: 0)
                }
            }
        } else {
            if constrained || self == .circle || self == .square {
                let side = min(max(abs(d.x), abs(d.y)), roomX, roomY)
                d = CGPoint(x: d.x < 0 ? -side : side, y: d.y < 0 ? -side : side)
            }
            guard min(abs(d.x), abs(d.y)) >= threshold else { return nil }
            let w = abs(d.x), h = abs(d.y)
            let x = min(a.x, a.x+d.x), y = min(a.y, a.y+d.y)
            let unit: [CGPoint]
            if self == .ellipse || self == .circle || self == .capsule {
                let diameter = max(w, h)
                unit = Self.curves[diameter < 50 ? 0 : diameter < 200 ? 1 : diameter < 800 ? 2 : 3]
            } else {
                guard let vertices = Self.templates[self == .square ? .rectangle : self] else { return nil }
                unit = vertices
            }
            if self == .capsule {
                // Two circular ends joined by straight sides, even for tall capsules.
                let r = min(w, h) / 2
                let half = unit.count / 2
                points = (0...half).map { i in
                    let u = unit[i]
                    return CGPoint(x: w >= h ? x+w-2*r+2*r*u.x : x+2*r*u.y,
                                   y: w >= h ? y+2*r*u.y : y+2*r*(1-u.x))
                }
                let opposite = points.map { CGPoint(x: 2*x+w-$0.x, y: 2*y+h-$0.y) }
                points += opposite
            } else {
                points = unit.map { CGPoint(x: x + w * $0.x, y: y + h * $0.y) }
            }
            points.append(points[0])
        }
        var result = Mark(at: points[0], width: width, color: color, highlight: false)
        result.linear = true
        result.dash = dash
        result.points.reserveCapacity(points.count)
        for point in points.dropFirst() { result.append(point) }
        return result
    }

    // Use the same paths as the canvas, with shorter dashes at icon size.
    func drawIcon(in ctx: CGContext, center: CGPoint) {
        let extent: CGPoint
        switch self {
        case .ellipse, .rectangle: extent = CGPoint(x: 10, y: 7)
        case .capsule: extent = CGPoint(x: 10, y: 5.5)
        case .square: extent = CGPoint(x: 8, y: 8)
        case .hexagon, .triangle: extent = CGPoint(x: 10, y: 8.5)
        default: extent = CGPoint(x: 9, y: 9)
        }
        let origin = CGPoint(x: 12, y: 12)
        let delta = isLine ? CGPoint(x: 8, y: -8) : extent
        guard let mark = mark(from: origin-delta, to: origin+delta, on: CGSize(width: 24, height: 24),
                              width: 1.65, color: 0, constrained: false, scale: 1) else { return }
        ctx.saveGState()
        ctx.translateBy(x: center.x-origin.x, y: center.y-origin.y)
        if let dash { ctx.setLineDash(phase: 0, lengths: dash.lengths(width: 1.15)) }
        ctx.addLines(between: mark.points)
        ctx.setLineWidth(mark.width)
        ctx.setStrokeColor(NSColor.systemBlue.cgColor)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }
}
