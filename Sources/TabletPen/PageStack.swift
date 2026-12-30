import Foundation

/// Page heights use drawing units. The separator stays the same size on screen
/// so it remains easy to see at any zoom level.
struct PageStack {
    static let gap: CGFloat = 18
    private var starts: [CGFloat] = [0]
    private var widths: [CGFloat] = []
    private(set) var widest: CGFloat = 0
    var count: Int { widths.count }

    init(pages: [Page]) {
        for page in pages { append(page.sheet.size) }
    }

    mutating func append(_ size: CGSize) {
        widths.append(size.width)
        widest = max(widest, size.width)
        starts.append(starts[starts.endIndex - 1] + size.height)
    }

    mutating func resize(_ index: Int, to size: CGSize) {
        let delta = size.height - (starts[index+1] - starts[index])
        widths[index] = size.width
        widest = widths.max() ?? 0
        if delta != 0 {
            for i in (index+1)..<starts.count { starts[i] += delta }
        }
    }

    func left(_ index: Int, scale: CGFloat) -> CGFloat {
        guard count > 0 else { return 0 }
        return (widest - widths[index]) * scale / 2
    }

    func top(_ index: Int, scale: CGFloat) -> CGFloat {
        starts[index] * scale + CGFloat(index) * Self.gap
    }

    func frame(_ index: Int, origin: CGPoint, scale: CGFloat) -> CGRect {
        CGRect(x: origin.x + left(index, scale: scale), y: origin.y + top(index, scale: scale),
               width: widths[index] * scale, height: (starts[index+1] - starts[index]) * scale)
    }

    // The halfway point of each separator is the boundary for navigation.
    // Hit testing still checks the paper itself before accepting ink.
    func nearest(to y: CGFloat, scale: CGFloat) -> Int {
        var lo = 0, hi = count
        while lo + 1 < hi {
            let mid = (lo + hi) / 2
            if top(mid, scale: scale) - Self.gap / 2 <= y { lo = mid }
            else { hi = mid }
        }
        return lo
    }

    func visible(in rect: CGRect, origin: CGPoint, scale: CGFloat) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let first = nearest(to: rect.minY-origin.y, scale: scale)
        let last = nearest(to: rect.maxY-origin.y, scale: scale)
        return first..<(last+1)
    }

    func constrained(_ origin: CGPoint, viewport: CGSize, scale: CGFloat, reserveBottomSpace: Bool = true) -> CGPoint {
        guard count > 0 else { return origin }
        let first = frame(0, origin: .zero, scale: scale)
        let last = frame(count-1, origin: .zero, scale: scale)
        let width = widest * scale
        let x = width <= viewport.width ? (viewport.width - width)/2
            : min(0, max(viewport.width - width, origin.x))
        let topInset = max(0, (viewport.height - first.height)/2)
        // Leave room to write the last line above the floating navigation bar.
        let extra = reserveBottomSpace ? min(150, viewport.height * 0.16) : 0
        let bottomInset = max((viewport.height-last.height)/2, extra)
        let lower = viewport.height - last.maxY - bottomInset
        return CGPoint(x: x, y: min(topInset, max(lower, origin.y)))
    }
}

extension Notebook {
    /// Only a newly finished stroke may trigger an insertion. In particular,
    /// loading an annotated PDF, undo, paste and scrolling cannot grow the file.
    @discardableResult
    mutating func continueWriting(after i: Int, stroke: Mark) -> Bool {
        guard !isFreeDraw, pages.indices.contains(i), i == pages.count - 1 else { return false }
        let size = pages[i].sheet.size
        let zone = min(72, size.height * 0.08)
        let bottom = CGRect(x: 0, y: size.height-zone, width: size.width, height: zone)
        guard stroke.bounds.intersects(bottom) else { return false }
        insert(after: i)
        return true
    }
}
