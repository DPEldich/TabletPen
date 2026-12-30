import AppKit

extension CGRect {
    func limited(_ delta: CGPoint, to size: CGSize = Page.size) -> CGPoint {
        // Clamp once for the entire selection, preserving spacing at page edges.
        CGPoint(x: max(min(0, -minX), min(max(0, size.width - maxX), delta.x)),
                y: max(min(0, -minY), min(max(0, size.height - maxY), delta.y)))
    }
}

extension Item {
    func transformed(origin: CGPoint, scale: CGFloat, delta: CGPoint) -> Item {
        func map(_ p: CGPoint) -> CGPoint { origin + (p - origin) * scale + delta }
        let frame = CGRect(origin: map(bounds.origin),
                           size: CGSize(width: bounds.width * scale, height: bounds.height * scale))
        switch self {
        case .image(var photo):
            photo.frame = CGRect(origin: map(photo.frame.origin),
                                 size: CGSize(width: photo.frame.width * scale, height: photo.frame.height * scale))
            return .image(photo)
        case .ink(var mark):
            mark.points = mark.points.map(map)
            mark.width *= scale
            if let phase = mark.dashPhase { mark.dashPhase = phase * scale }
            mark.bounds = frame
            return .ink(mark)
        }
    }
}

// A freehand lasso consists of straight segments. Group the edges by height
// once, then test entire object bounds before sampling individual strokes.
// Curved paths and ambiguous boundary hits still go through Core Graphics.
private struct LassoIndex {
    private struct Edge {
        let a, b: CGPoint
    }
    private let top, factor: CGFloat
    private let rows: [[Edge]]

    init?(_ region: CGPath, bounds: CGRect) {
        guard bounds.height > 0, bounds.height.isFinite else { return nil }
        var vertices = [CGPoint]()
        var polygon = true
        region.applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint:
                if !vertices.isEmpty { polygon = false }
                vertices.append(element.pointee.points[0])
            case .addLineToPoint: vertices.append(element.pointee.points[0])
            case .closeSubpath:
                if let first = vertices.first { vertices.append(first) }
            default: polygon = false
            }
        }
        guard polygon, vertices.count >= 3, let first = vertices.first else { return nil }
        if vertices.last != first { vertices.append(first) }
        let count = min(128, max(1, vertices.count / 3))
        let scale = CGFloat(count) / bounds.height
        guard scale.isFinite else { return nil }
        var bins = Array(repeating: [Edge](), count: count)
        func bin(_ y: CGFloat) -> Int { min(count-1, max(0, Int((y-bounds.minY) * scale))) }
        for (a, b) in zip(vertices, vertices.dropFirst()) {
            for i in bin(min(a.y, b.y))...bin(max(a.y, b.y)) {
                bins[i].append(Edge(a: a, b: b))
            }
        }
        rows = bins
        top = bounds.minY
        factor = scale
    }

    func contains(_ p: CGPoint, path: CGPath) -> Bool {
        let row = Int(min(CGFloat(rows.count-1), max(0, (p.y-top) * factor)))
        var inside = false
        for edge in rows[row] {
            let a = edge.a, b = edge.b
            if max(a.x, b.x) < p.x { continue }
            if (a.y > p.y) != (b.y > p.y) {
                let x = a.x + (p.y-a.y) * (b.x-a.x) / (b.y-a.y)
                if abs(x-p.x) < 0.001 { return path.contains(p, using: .evenOdd) }
                if x > p.x { inside.toggle() }
            } else if p.y == a.y || p.y == b.y {
                return path.contains(p, using: .evenOdd)
            }
        }
        return inside
    }

    // Return nil when an edge may intersect the object. Otherwise a ray
    // through the center classifies the whole box using the even-odd rule.
    func classify(_ box: CGRect) -> Bool? {
        func row(_ y: CGFloat) -> Int {
            Int(min(CGFloat(rows.count-1), max(0, (y-top) * factor)))
        }
        let middle = row(box.midY)
        var inside = false
        for i in row(box.minY)...row(box.maxY) {
            for edge in rows[i] {
                let a = edge.a, b = edge.b
                if max(a.x, b.x) < box.minX { continue }
                if min(a.x, b.x) <= box.maxX && max(a.y, b.y) >= box.minY && min(a.y, b.y) <= box.maxY {
                    return nil
                }
                if i == middle && (a.y > box.midY) != (b.y > box.midY) { inside.toggle() }
            }
        }
        return inside
    }
}

extension Sheet {
    func bounds(of ids: IndexSet) -> CGRect {
        let source = items
        var rect = CGRect.null
        for range in ids.rangeView {
            for i in range { rect = rect.union(source[i].bounds) }
        }
        return rect
    }

    func selection(in region: CGPath) -> IndexSet {
        let area = region.boundingBoxOfPath
        let rectangle = region.isRect(nil)
        let index = rectangle ? nil : LassoIndex(region, bounds: area)
        return IndexSet(items.indices.filter { i in
            let item = items[i]
            guard !item.isLockedPhoto, area.intersects(item.bounds) else { return false }
            // Only marks crossing the box edge need curve sampling.
            if rectangle && area.contains(item.bounds) { return true }
            if let result = index?.classify(item.bounds) { return result }
            switch item {
            case .image(let photo):
                return region.contains(CGPoint(x: photo.frame.midX, y: photo.frame.midY), using: .evenOdd)
            case .ink(let mark):
                // Sample by arc length so a slow part of a gesture carries no extra weight.
                let line = mark.centerline
                guard let first = line.first else { return false }
                var total: CGFloat = 0, inside: CGFloat = 0
                for (p, q) in zip(line, line.dropFirst()) {
                    let segment = q.distance(to: p)
                    let steps = max(1, Int(ceil(segment / 3)))
                    total += segment
                    for j in 0..<steps {
                        let sample = p + (q - p) * ((CGFloat(j) + 0.5) / CGFloat(steps))
                        if index?.contains(sample, path: region) ?? region.contains(sample, using: .evenOdd) {
                            inside += segment / CGFloat(steps)
                        }
                    }
                }
                return total == 0 ? region.contains(first, using: .evenOdd) : inside >= total * 0.5
            }
        })
    }

    // Share the exact same clamping and proportional resize math between
    // the screen preview and the final edit.
    func selectionTarget(_ frame: CGRect, delta: CGPoint, resize: Bool) -> CGRect {
        if !resize {
            let movement = isFreeDraw ? delta : frame.limited(delta, to: size)
            return frame.offsetBy(dx: movement.x, dy: movement.y)
        }
        let d = CGPoint(x: frame.width, y: frame.height)
        let projected = (delta.x * d.x + delta.y * d.y) / (d.x*d.x + d.y*d.y)
        let limit = isFreeDraw ? CGFloat.infinity : min((size.width-frame.minX)/frame.width, (size.height-frame.minY)/frame.height)
        let scale = min(max(1, limit), max(min(1, 4/max(frame.width, frame.height)), 1 + projected))
        return CGRect(origin: frame.origin, size: CGSize(width: d.x * scale, height: d.y * scale))
    }

    mutating func transform(_ ids: IndexSet, from source: Sheet, delta: CGPoint, resize: Bool) {
        let frame = source.bounds(of: ids)
        guard !frame.isEmpty else { return }
        let sourceItems = source.items
        let target = selectionTarget(frame, delta: delta, resize: resize)
        let movement = target.origin - frame.origin
        let scale = target.width / frame.width
        func apply(_ destination: inout [Item]) {
            for range in ids.rangeView {
                for i in range {
                    destination[i] = sourceItems[i].transformed(origin: frame.origin, scale: scale, delta: movement)
                }
            }
        }
        apply(&items)
    }

    // Use the whole segment between events so fast motion cannot skip thin
    // strokes. Only objects within the swept bounds need exact geometry tests.
    func objectsCrossed(from start: CGPoint, to end: CGPoint, tolerance: CGFloat) -> IndexSet {
        let area = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                          width: abs(end.x-start.x), height: abs(end.y-start.y))
            .insetBy(dx: -tolerance, dy: -tolerance)
        var hits = IndexSet()
        for i in items.indices where items[i].bounds.intersects(area) {
            switch items[i] {
            case .ink(let mark):
                let sweep = Sweep(start, end, radius: tolerance + mark.width/2)
                if mark.crosses(sweep) { hits.insert(i) }
            case .image(let photo):
                let rect = photo.frame
                guard photo.locked != true else { continue }
                let start = photo.unrotate(start), end = photo.unrotate(end)
                let sweep = Sweep(start, end, radius: tolerance)
                let a = rect.origin, b = CGPoint(x: rect.maxX, y: rect.minY)
                let c = CGPoint(x: rect.maxX, y: rect.maxY), d = CGPoint(x: rect.minX, y: rect.maxY)
                if rect.contains(start) || rect.contains(end) ||
                    sweep.intersection(a,b) != nil || sweep.intersection(b,c) != nil ||
                    sweep.intersection(c,d) != nil || sweep.intersection(d,a) != nil { hits.insert(i) }
            }
        }
        return hits
    }

    @discardableResult
    mutating func erase(from start: CGPoint, to end: CGPoint, radius: CGFloat, whole: Bool = true) -> CGRect {
        var changed = CGRect.null
        var edits: [(index: Int, parts: [Mark])] = []
        var delta = 0
        let area = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                          width: abs(end.x-start.x), height: abs(end.y-start.y)).insetBy(dx: -radius, dy: -radius)
        do {
            let source = items
            for i in source.indices.reversed() {
                guard case .ink(let mark) = source[i], mark.bounds.intersects(area) else { continue }
                // Round caps extend into the gap. A flat highlighter already ends
                // at the cut, so its stroke width must not enlarge the eraser.
                let overhang = (!whole && mark.nib == .flat && mark.points.count > 1) ? 0 : mark.width / 2
                let sweep = Sweep(start, end, radius: radius + overhang)
                if let parts = mark.cutting(sweep, whole: whole) {
                    changed = changed.union(mark.bounds)
                    edits.append((i, parts))
                    delta += parts.count - 1
                }
            }
        }
        guard !edits.isEmpty else { return .null }
        if edits.count == 1 {
            let edit = edits[0]
            items.replaceSubrange(edit.index...edit.index, with: edit.parts.map(Item.ink))
            return changed
        }
        let source = items
        var rebuilt: [Item] = []
        rebuilt.reserveCapacity(source.count + delta)
        var cursor = 0
        for edit in edits.reversed() {
            if cursor < edit.index { rebuilt.append(contentsOf: source[cursor..<edit.index]) }
            for part in edit.parts { rebuilt.append(.ink(part)) }
            cursor = edit.index + 1
        }
        if cursor < source.count { rebuilt.append(contentsOf: source[cursor..<source.count]) }
        items = rebuilt
        return changed
    }
}

extension Mark {
    // Use the same subdivision for selection, cutting, and hit testing.
    // Hit tests can skip entire quadratic hulls and stop at the first hit
    // without allocating a flattened copy of a long stroke.
    private func visitSegments(in area: CGRect?, until hit: (CGPoint, CGPoint) -> Bool) -> Bool {
        guard points.count > 1 else { return false }
        if linear == true || points.count == 2 {
            for i in 1..<points.count where hit(points[i-1], points[i]) { return true }
            return false
        }
        func visit(_ a: CGPoint, _ control: CGPoint, _ b: CGPoint, _ depth: Int) -> Bool {
            if depth == 0 || control.distance(from: a, to: b) <= 0.08 { return hit(a, b) }
            let l = (a + control) * 0.5, r = (control + b) * 0.5, m = (l + r) * 0.5
            return visit(a, l, m, depth - 1) || visit(m, r, b, depth - 1)
        }
        var a = points[0]
        for i in 1..<(points.count - 1) {
            let p = points[i], b = (p + points[i+1]) * 0.5
            if let area, max(a.x, p.x, b.x) < area.minX || min(a.x, p.x, b.x) > area.maxX ||
                max(a.y, p.y, b.y) < area.minY || min(a.y, p.y, b.y) > area.maxY {
                a = b
                continue
            }
            if visit(a, p, b, 10) { return true }
            a = b
        }
        return hit(a, points.last!)
    }

    var centerline: [CGPoint] {
        guard linear != true, points.count > 2 else { return points }
        var result = [points[0]]
        result.reserveCapacity(points.count)
        _ = visitSegments(in: nil) { _, b in result.append(b); return false }
        return result
    }

    fileprivate func crosses(_ sweep: Sweep) -> Bool {
        guard let first = points.first else { return false }
        if sweep.contains(first) { return true }
        let a = sweep.start, b = sweep.end
        let area = CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(a.x-b.x), height: abs(a.y-b.y))
            .insetBy(dx: -sweep.radius, dy: -sweep.radius)
        return visitSegments(in: area) { sweep.intersection($0, $1) != nil }
    }

    fileprivate func cutting(_ sweep: Sweep, whole: Bool) -> [Mark]? {
        if whole { return crosses(sweep) ? [] : nil }
        let line = centerline
        guard let first = line.first else { return nil }
        if line.count == 1 { return sweep.contains(first) ? [] : nil }
        var result: [Mark] = [], current = [first]
        var touched = false
        func finish() {
            if current.count >= 2 {
                var part = Mark(at: current[0], width: width, color: color, highlight: highlight, nib: nib)
                part.linear = true
                if let dash {
                    // Dashed lines have a straight centerline. Keep the original
                    // dash positions even after several cuts or a resize.
                    part.dash = dash
                    part.dashPhase = (dashPhase ?? 0) + first.distance(to: current[0])
                }
                for p in current.dropFirst() { part.append(p) }
                result.append(part)
            }
            current.removeAll(keepingCapacity: true)
        }
        for (a, b) in zip(line, line.dropFirst()) {
            guard let cut = sweep.intersection(a, b) else {
                if current.isEmpty { current.append(a) }
                current.append(b)
                continue
            }
            touched = true
            if cut.lowerBound > 0 {
                if current.isEmpty { current.append(a) }
                current.append(a + (b - a) * cut.lowerBound)
            }
            finish()
            if cut.upperBound < 1 {
                current = [a + (b - a) * cut.upperBound, b]
            }
        }
        guard touched else { return nil }
        finish()
        return result
    }
}

// The area covered between two eraser samples is a rectangle with semicircular
// ends. Clip each line against it even when both mouse events miss the ink.
private struct Sweep {
    let start, end, axis: CGPoint
    let length, radius: CGFloat

    init(_ a: CGPoint, _ b: CGPoint, radius: CGFloat) {
        start = a
        end = b
        self.radius = radius
        length = a.distance(to: b)
        axis = length > 0 ? (b-a) * (1/length) : .zero
    }

    func contains(_ point: CGPoint) -> Bool { point.distance(from: start, to: end) < radius }

    func intersection(_ a: CGPoint, _ b: CGPoint) -> ClosedRange<CGFloat>? {
        func dot(_ p: CGPoint, _ q: CGPoint) -> CGFloat { p.x*q.x + p.y*q.y }
        let v = b-a, len2 = dot(v,v)
        if len2 < 1e-16 { return contains(a) ? 0...1 : nil }
        var lower: CGFloat = 1, upper: CGFloat = 0
        func include(_ lo: CGFloat, _ hi: CGFloat) {
            guard lo < hi, lo < 1, hi > 0 else { return }
            lower = min(lower, max(lo, 0))
            upper = max(upper, min(hi, 1))
        }
        func cap(_ center: CGPoint) {
            let p = center-a
            let t = dot(p,v)/len2
            let d = p - v*t
            let h2 = (radius*radius - dot(d,d))/len2
            if h2 > 0 { include(t-sqrt(h2), t+sqrt(h2)) }
        }
        cap(start)
        if length > 0 {
            cap(end)
            var low: CGFloat = 0, high: CGFloat = 1
            func slab(_ n: CGPoint, _ minV: CGFloat, _ maxV: CGFloat) {
                let p = dot(a-start,n), velocity = dot(v,n)
                if abs(velocity) < 1e-12 {
                    if p < minV || p > maxV { high = -1 }
                } else {
                    let t1 = (minV-p)/velocity, t2 = (maxV-p)/velocity
                    low = max(low, min(t1,t2))
                    high = min(high, max(t1,t2))
                }
            }
            slab(axis, 0, length)
            slab(CGPoint(x: -axis.y, y: axis.x), -radius, radius)
            include(low, high)
        }
        return upper > lower ? lower...upper : nil
    }
}
