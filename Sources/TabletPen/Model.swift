import AppKit

enum Paper: String, Codable, CaseIterable {
    case grid, ruled, blank

    var label: String {
        switch self {
        case .grid: return "Caro"
        case .ruled: return "Kẻ ngang"
        case .blank: return "Trắng"
        }
    }

    var icon: String {
        switch self {
        case .grid: return "squareshape.split.3x3"
        case .ruled: return "line.3.horizontal"
        case .blank: return "square"
        }
    }
}

enum Tool: Int, CaseIterable {
    case select, lasso, shape, eraser, marker, fountain, fine, pen

    var icon: String { ["rectangle.dashed", "lasso", "square.on.circle", "eraser.fill", "highlighter", "nib", "pencil", "pencil.tip"][rawValue] }
    var label: String { ["Chọn theo khung", "Khoanh tự do", "Hình dạng", "Tẩy", "Bút highlight", "Bút máy", "Bút nét mảnh", "Bút viết"][rawValue] }
    var shortcut: String { ["v", "l", "s", "e", "h", "f", "m", "b"][rawValue] }
    var selects: Bool { self == .select || self == .lasso }
    var draws: Bool { !selects && self != .eraser }

    var nib: Mark.Nib? { self == .fountain ? .fountain : (self == .marker ? .flat : nil) }

    var widths: [CGFloat] {
        switch self {
        case .shape: return [1, 1.6, 2.2, 3.6, 5.5]
        case .fine: return [0.6, 0.8, 1.0, 1.2, 1.6]
        case .fountain: return [3, 5, 7.5, 11, 15]
        case .marker: return [8, 14, 21, 28, 38]
        default: return [2.2, 3.6, 5.5, 8, 11]
        }
    }
}

// A slot has its own identity even when two slots contain the same RGB.
struct InkPalette {
    static let defaultInk = 0x2B2722
    static let limit = 6
    private(set) var slots: [Int?]
    private(set) var selected = 0
    var color: Int { slots[selected]! }

    init(tool: Tool, saved: Data? = nil) {
        slots = tool == .marker ? [0xFACC15, 0x22C55E, 0xEC4899] : [Self.defaultInk, 0x3B82F6, 0xEF4444]
        if let saved, let values = try? JSONDecoder().decode([Int?].self, from: saved),
           (3...Self.limit).contains(values.count), !values.prefix(3).contains(nil),
           values.compactMap({ $0 }).allSatisfy({ (0...0xFFFFFF).contains($0) }) {
            slots = values
        }
    }

    mutating func add() {
        guard slots.count < Self.limit else { return }
        slots.append(nil)
    }

    mutating func select(_ index: Int) {
        guard slots.indices.contains(index), slots[index] != nil else { return }
        selected = index
    }

    mutating func replace(_ index: Int, with rgb: Int) {
        guard slots.indices.contains(index), (0...0xFFFFFF).contains(rgb) else { return }
        slots[index] = rgb
        selected = index
    }

    mutating func remove(_ index: Int) {
        guard index >= 3, slots.indices.contains(index) else { return }
        slots.remove(at: index)
        if selected == index { selected = 0 }
        else if selected > index { selected -= 1 }
    }
}

enum Eraser: Int, CaseIterable {
    case stroke, small, medium, large
    var title: String { ["Tẩy cả nét", "Tẩy đoạn · Nhỏ", "Tẩy đoạn · Vừa", "Tẩy đoạn · Lớn"][rawValue] }
    var diameter: CGFloat { [10, 8, 18, 34][rawValue] }
}

extension NSColor {
    convenience init(rgb: Int, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                  blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }

    var rgb: Int {
        guard let c = usingColorSpace(.sRGB) else { return 0 }
        return Int((c.redComponent * 255).rounded()) << 16
            | Int((c.greenComponent * 255).rounded()) << 8
            | Int((c.blueComponent * 255).rounded())
    }
}

extension CGPoint {
    func distance(to p: CGPoint) -> CGFloat { hypot(x - p.x, y - p.y) }
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, s: CGFloat) -> CGPoint { CGPoint(x: a.x * s, y: a.y * s) }

    func distance(from a: CGPoint, to b: CGPoint) -> CGFloat {
        let v = b - a, d = self - a
        let length = v.x * v.x + v.y * v.y
        guard length > 0 else { return distance(to: a) }
        let t = min(1, max(0, (d.x * v.x + d.y * v.y) / length))
        return distance(to: a + v * t)
    }
}

// Retain CGPoint's [[x,y], ...] representation. Nested containers avoid a
// separate Codable dispatch for every point when restoring or saving a book.
@propertyWrapper
struct InkPoints: Codable, Equatable {
    var wrappedValue: [CGPoint]

    init(wrappedValue: [CGPoint]) { self.wrappedValue = wrappedValue }

    init(from decoder: Decoder) throws {
        var points = try decoder.unkeyedContainer()
        var result = [CGPoint]()
        result.reserveCapacity(points.count ?? 0)
        while !points.isAtEnd {
            var pair = try points.nestedUnkeyedContainer()
            let x = try pair.decode(Double.self)
            let y = try pair.decode(Double.self)
            result.append(CGPoint(x: x, y: y))
        }
        wrappedValue = result
    }

    func encode(to encoder: Encoder) throws {
        var points = encoder.unkeyedContainer()
        for point in wrappedValue {
            var pair = points.nestedUnkeyedContainer()
            try pair.encode(Double(point.x))
            try pair.encode(Double(point.y))
        }
    }
}

struct Mark: Codable, Equatable {
    @InkPoints var points: [CGPoint]
    var width: CGFloat
    var color: Int
    var highlight: Bool
    // Optional so old notes keep their original round pens and highlighters.
    enum Nib: String, Codable {
        case fountain, flat
        static let fountainTransform = CGAffineTransform(rotationAngle: -.pi / 6).scaledBy(x: 1, y: 0.32)
    }
    var nib: Nib?
    var linear: Bool?
    enum Dash: String, Codable {
        case dashed, dotted, dashDot
        func lengths(width: CGFloat) -> [CGFloat] {
            let units: [CGFloat]
            switch self {
            case .dashed: units = [4, 3]
            case .dotted: units = [0.01, 2.6]
            case .dashDot: units = [4, 2.5, 0.01, 2.5]
            }
            return units.map { $0 * width }
        }
    }
    var dash: Dash?
    var dashPhase: CGFloat?
    var bounds: CGRect

    init(at point: CGPoint, width: CGFloat, color: Int, highlight: Bool, nib: Nib? = nil) {
        self.nib = nib
        self.points = [point]
        self.width = width
        self.color = color
        self.highlight = highlight
        bounds = CGRect(origin: point, size: .zero).insetBy(dx: -width/2, dy: -width/2)
    }

    mutating func append(_ p: CGPoint) {
        points.append(p)
        bounds = bounds.union(CGRect(origin: p, size: .zero).insetBy(dx: -width/2, dy: -width/2))
    }

    func contains(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        guard bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(p) else { return false }
        let radius = width / 2 + tolerance
        if points.count == 1 { return points[0].distance(to: p) <= radius }
        let line = centerline
        return zip(line, line.dropFirst()).contains { p.distance(from: $0, to: $1) <= radius }
    }
}

struct Photo: Codable, Equatable {
    let id: UUID
    let data: Data
    var frame: CGRect
    // All edits reference the original bitmap. Missing keys describe old notes.
    var rotation: CGFloat?
    var crop: CGRect?
    var locked: Bool?
}

enum Item: Codable, Equatable {
    case ink(Mark)
    case image(Photo)

    var bounds: CGRect {
        switch self {
        case .ink(let s): return s.bounds
        case .image(let i): return i.bounds
        }
    }

    func contains(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        switch self {
        case .ink(let s): return s.contains(p, tolerance: tolerance)
        case .image(let i): return i.frame.contains(i.unrotate(p))
        }
    }

    func moved(by delta: CGPoint) -> Item {
        transformed(origin: .zero, scale: 1, delta: bounds.limited(delta))
    }
}

struct PDFBackground: Codable, Equatable {
    let number: Int
    let size: CGSize
}

struct Ruling: Codable, Equatable {
    static let range: ClosedRange<CGFloat> = 1...50
    static let thicknessRange: ClosedRange<CGFloat> = 0.05...1
    static let fadeRange: ClosedRange<CGFloat> = 0...100
    var thicknessMM: CGFloat?
    var fadePercent: CGFloat?
    var millimeters: CGFloat = 9
    var color: Int?
    var step: CGFloat { min(50, max(1, millimeters)) * 4 }
}

enum PaperFormat: String, Codable, CaseIterable {
    case a4 = "A4", b4 = "B4", a3 = "A3", screen = "16:9"

    func millimeters(landscape: Bool) -> CGSize {
        let portrait: CGSize
        switch self {
        case .a4: portrait = CGSize(width: 210, height: 297)
        case .b4: portrait = CGSize(width: 250, height: 353)
        case .a3: portrait = CGSize(width: 297, height: 420)
        // Four document units per mm, so this is a 1920 × 1080 canvas at 100%.
        case .screen: return CGSize(width: 480, height: 270)
        }
        return landscape ? CGSize(width: portrait.height, height: portrait.width) : portrait
    }

    func title(landscape: Bool) -> String {
        if self == .screen { return "16:9 · 1920 × 1080" }
        let mm = millimeters(landscape: landscape)
        return "\(rawValue) · \(Int(mm.width)) × \(Int(mm.height)) mm"
    }
}

// A decoded multi-page notebook can hold the validated point bytes until a
// sheet is actually used. A writer and the canvas may request the same sheet.
@propertyWrapper
struct PageItems: Codable, Equatable {
    final class Deferred {
        let count: Int
        let photos: [Photo]
        private let lock = NSLock()
        private var load: (() -> [Item])?
        private var items = [Item]()

        init(count: Int, photos: [Photo], load: @escaping () -> [Item]) {
            self.count = count
            self.photos = photos
            self.load = load
        }

        var isPending: Bool { lock.withLock { load != nil } }

        func get() -> [Item] {
            lock.withLock {
                if let load {
                    items = load()
                    self.load = nil
                }
                return items
            }
        }
    }

    private var values: [Item] = []
    var deferred: Deferred?
    var wrappedValue: [Item] {
        get { deferred?.get() ?? values }
        set { deferred = nil; values = newValue }
        _modify {
            if let deferred {
                values = deferred.get()
                self.deferred = nil
            }
            yield &values
        }
    }

    init(wrappedValue: [Item]) { values = wrappedValue }
    init(from decoder: Decoder) throws { values = try [Item](from: decoder) }
    func encode(to encoder: Encoder) throws { try wrappedValue.encode(to: encoder) }
    static func == (a: Self, b: Self) -> Bool {
        if let pending = a.deferred, pending === b.deferred { return true }
        return a.wrappedValue == b.wrappedValue
    }
}

struct Sheet: Codable, Equatable {
    // A single rectangular sheet in fixed drawing coordinates. Growing left/up
    // changes its extent only. Existing strokes and tile keys never move.
    static let freeDrawUnit = CGSize(width: 1920, height: 1055)
    var freeDrawBounds: CGRect?
    var isFreeDraw: Bool { freeDrawBounds != nil }
    var pageBounds: CGRect { freeDrawBounds ?? CGRect(origin: .zero, size: size) }

    mutating func expandFreeDraw(toInclude area: CGRect) {
        guard let old = freeDrawBounds, !area.isNull else { return }
        let padded = area.insetBy(dx: -16, dy: -16)
        guard !old.contains(padded) else { return }
        let w = Self.freeDrawUnit.width, h = Self.freeDrawUnit.height
        let left = floor(padded.minX / w) * w, top = floor(padded.minY / h) * h
        freeDrawBounds = old.union(CGRect(x: left, y: top,
            width: ceil(padded.maxX / w) * w - left, height: ceil(padded.maxY / h) * h - top))
    }

    // Missing layout keys are the original A4 portrait coordinate system.
    private(set) var format: PaperFormat?
    private(set) var landscape: Bool?
    var paperFormat: PaperFormat { format ?? .a4 }
    var isScreen: Bool { background == nil && paperFormat == .screen }
    var isLandscape: Bool { isScreen || landscape == true }
    private var dimensions: CGSize { paperFormat.millimeters(landscape: isLandscape) }

    mutating func setLayout(_ format: PaperFormat, landscape: Bool) {
        let landscape = format == .screen || landscape
        guard !isFreeDraw, background == nil, paperFormat != format || isLandscape != landscape else { return }
        self.format = format == .a4 ? nil : format
        self.landscape = landscape ? true : nil
        // Keep upright content in place whenever possible. If the new edge
        // would clip it, move the whole group and shrink only if necessary.
        guard !items.isEmpty else { return }
        let frame = items.reduce(CGRect.null) { $0.union($1.bounds) }
        let target = size
        guard !frame.isEmpty, !CGRect(origin: .zero, size: target).contains(frame) else { return }
        let ratio = min(1, target.width / frame.width, target.height / frame.height)
        let scaled = CGRect(origin: frame.origin, size: CGSize(width: frame.width * ratio, height: frame.height * ratio))
        let shift = CGPoint(x: max(-scaled.minX, min(0, target.width - scaled.maxX)),
                            y: max(-scaled.minY, min(0, target.height - scaled.maxY)))
        items = items.map { $0.transformed(origin: frame.origin, scale: ratio, delta: shift) }
    }

    var gridStyle: Ruling?
    var lineStyle: Ruling?
    var ruling: Ruling {
        get { (paper == .grid ? gridStyle : lineStyle) ?? Ruling() }
        set {
            let value = newValue == Ruling() ? nil : newValue
            if paper == .grid { gridStyle = value }
            if paper == .ruled { lineStyle = value }
        }
    }
    var ruleColor: NSColor {
        let color = baseRuleColor
        guard let fade = ruling.fadePercent else { return color }
        return color.withAlphaComponent(1 - min(100, max(0, fade)) / 100)
    }
    private var baseRuleColor: NSColor {
        if let color = ruling.color { return NSColor(rgb: color) }
        guard let paperColor, paperColor != Self.defaultColor else { return NSColor(rgb: 0xDAD2C4) }
        let base = NSColor(rgb: paperColor)
        let light = 0.299 * base.redComponent + 0.587 * base.greenComponent + 0.114 * base.blueComponent
        return light > 0.55 ? NSColor(rgb: 0x243C66, alpha: 0.16) : NSColor(rgb: 0xE2EDFF, alpha: 0.21)
    }

    var background: PDFBackground?
    var pdfSize: CGSize {
        if isFreeDraw {
            // Preserve the normal physical scale up to the PDF page-size limit.
            let ratio = min(72 / (4 * 25.4), 14400 / max(size.width, size.height))
            return CGSize(width: size.width * ratio, height: size.height * ratio)
        }
        if let background { return background.size }
        let mm = dimensions
        return CGSize(width: mm.width * 72 / 25.4, height: mm.height * 72 / 25.4)
    }
    var size: CGSize {
        if let freeDrawBounds { return freeDrawBounds.size }
        guard let pdf = background else {
            let mm = dimensions
            return CGSize(width: mm.width * 4, height: mm.height * 4)
        }
        return CGSize(width: Page.size.width, height: Page.size.width * pdf.size.height / pdf.size.width)
    }
    var label: String {
        if isFreeDraw { return "FREEDRAW · " + paper.label }
        return background.map { "PDF · Trang \($0.number)" } ?? paperFormat.rawValue + (isLandscape ? " ngang · " : " · ") + paper.label
    }
    static let defaultColor = 0xF6F2E9
    var paperColor: Int?
    var paperRGB: Int { paperColor ?? Self.defaultColor }
    var paper: Paper = .grid
    @PageItems var items: [Item] = []
    var deferredItems: PageItems.Deferred? {
        get { _items.deferred }
        set { _items = PageItems(wrappedValue: []); _items.deferred = newValue }
    }
}

struct Page: Codable {
    // Four canvas units per millimetre. Export uses physical PDF points.
    static let size = CGSize(width: 840, height: 1188)
    static let pdfSize = CGSize(width: 210 * 72.0 / 25.4, height: 297 * 72.0 / 25.4)
    var id: UUID
    var title: String
    var sheet: Sheet
    var modified = Date()

    init(title: String, paper: Paper = .grid, format: PaperFormat = .a4) {
        id = UUID()
        self.title = title
        sheet = Sheet(paper: paper)
        sheet.setLayout(format, landscape: false)
    }
}

// Appearance and dimensions are separate so changing the grid never
// moves ink on a page with a different size or orientation.
enum PaperChange {
    case style(Paper, color: Int?, ruling: Ruling)
    case layout(PaperFormat, landscape: Bool)

    func apply(to sheet: inout Sheet) {
        guard sheet.background == nil else { return }
        switch self {
        case let .style(paper, color, ruling):
            sheet.paper = paper
            sheet.paperColor = color
            if paper != .blank { sheet.ruling = ruling }
        case let .layout(format, landscape):
            sheet.setLayout(format, landscape: landscape)
        }
    }
}

struct History {
    // A pen lift appends exactly one mark. Keep that mark, not an entire
    // array of page items for each of the last 100 short strokes.
    private enum Step {
        case snapshot(Sheet, UUID?)
        case stroke(Mark, CGRect?, CGRect?)

        var batch: UUID? {
            if case .snapshot(_, let batch) = self { return batch }
            return nil
        }
    }
    private var past: [Step] = []
    private var future: [Step] = []
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    var undoBatch: UUID? { past.last?.batch }
    var redoBatch: UUID? { future.last?.batch }

    private mutating func push(_ step: Step) {
        past.append(step)
        if past.count > 100 { past.removeFirst() }
        future.removeAll()
    }

    mutating func record(_ previous: Sheet, batch: UUID? = nil) { push(.snapshot(previous, batch)) }
    mutating func recordStroke(_ mark: Mark, from old: CGRect?, to new: CGRect?) {
        push(.stroke(mark, old, new))
    }

    mutating func undo(_ current: Sheet) -> Sheet {
        guard let step = past.popLast() else { return current }
        switch step {
        case let .snapshot(old, batch):
            future.append(.snapshot(current, batch))
            return old
        case .stroke(let mark, let bounds, _):
            guard current.items.last == .ink(mark) else { return current }
            future.append(step)
            var old = current
            old.items.removeLast()
            old.freeDrawBounds = bounds
            return old
        }
    }

    mutating func redo(_ current: Sheet) -> Sheet {
        guard let step = future.popLast() else { return current }
        switch step {
        case let .snapshot(new, batch):
            past.append(.snapshot(current, batch))
            return new
        case .stroke(let mark, _, let bounds):
            past.append(step)
            var new = current
            new.items.append(.ink(mark))
            new.freeDrawBounds = bounds
            return new
        }
    }
}
