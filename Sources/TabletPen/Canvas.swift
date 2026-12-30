import AppKit

final class Canvas: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }
    let renderer = Renderer()
    private let tiles = PageTiles()
    private let deskGradient = NSGradient(colors: [NSColor(rgb: 0x414143), NSColor(rgb: 0x616160), NSColor(rgb: 0x505051)])
    private static let lightDeskColor = NSColor.white.cgColor
    private static let darkPaperShadow = NSColor.black.withAlphaComponent(0.25).cgColor
    private static let lightPaperShadow = NSColor.black.withAlphaComponent(0.12).cgColor
    private(set) var sheet = Sheet()
    private(set) var history = History()
    private(set) var isLocked = false

    func setLocked(_ value: Bool) {
        isLocked = value
        window?.invalidateCursorRects(for: self)
    }
    private(set) var selected = IndexSet() {
        didSet {
            if oldValue != selected { cropping = false }
            if selected.count < 32 { selectionTint.removeFromSuperlayer() }
            needsDisplay = true
            photoToolsChanged()
        }
    }
    private var photoHandle: PhotoHandle?
    private var photoPreview: PhotoPreview?
    private var lastTexture: (id: UUID, bitmap: CGImage)?
    private(set) var cropping = false
    var photoToolsChanged: () -> Void = {}
    var imageNotice: (String) -> Void = { _ in }
    var imageError: (Error) -> Void = { _ in NSSound.beep() }
    private let photoQueue = DispatchQueue(label: "TabletPen.photos", qos: .userInitiated)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes(PhotoInput.types)
    }

    required init?(coder: NSCoder) { fatalError() }
    var eraser = Eraser.stroke {
        didSet { if tool == .eraser && eraser != oldValue { invalidateTip() } }
    }
    private var tracing: [CGPoint] = []
    // Latch Shift at mouse-down. Later modifier changes only constrain drawing.
    private var quickBox = false { didSet { if quickBox != oldValue { invalidateTip() } } }
    private var tracingBox: Bool { quickBox || tool == .select }
    private var tracePreview: CAShapeLayer?
    private var priorSelection = IndexSet()
    private var moving = false
    private var straight = false
    var motionReceived: ((TimeInterval) -> Void)?
    var changed: (Mark?) -> Void = { _ in }
    var pageAt: (Int) -> Page? = { _ in nil }
    var historyFor: (UUID) -> History = { _ in History() }
    var applyPaperToAll = false
    var editPaperBatch: ((PaperBatch) -> Notebook?)?
    var pageFocused: (Int) -> Void = { _ in }
    private var stack = PageStack(pages: []) { didSet { invalidateTip() } }
    private var active = 0
    private var bookID: UUID?
    var zoomed: () -> Void = {}
    var pageStep: (Int) -> Void = { _ in }
    enum Shortcut: Equatable {
        case tool(Tool), toggleControls, color(Int), width(Int), eraser(Eraser)
    }
    var shortcut: (Shortcut) -> Void = { _ in }
    var dismissPalette: () -> Bool = { false }
    private(set) var penTool = Tool.pen
    var toolChanged: (Tool) -> Void = { _ in }
    private var controlErasing = false
    var tool = Tool.pen {
        didSet {
            guard oldValue != tool else { return }
            displayRecentInk()
            if before != nil || panning || rightDrag != nil || controlErasing { cancelGesture() }
            else { endTabletContact() }
            if tool == .pen || tool == .fine || tool == .fountain { penTool = tool }
            if !tool.selects && !selected.isEmpty { selected = [] }
            toolChanged(tool)
            invalidateTip()
        }
    }
    var shape = InkShape.rectangle
    private var shapePreview: CAShapeLayer?
    var color = InkPalette.defaultInk { didSet { if color != oldValue { invalidateTip() } } }
    var width: CGFloat = 2.2 { didSet { if width != oldValue { invalidateTip() } } }
    private var live: Mark?
    private var inkPreview: InkPreview?
    private var recentInk: [(preview: InkPreview, area: CGRect)] = []
    private var retireInk: DispatchWorkItem?
    private var before: Sheet?
    private var lastPoint = CGPoint.zero
    private var startPoint = CGPoint.zero
    private struct RightDrag {
        let page: Int
        var last: CGPoint
        var dragging = false
    }
    private var rightDrag: RightDrag?
    private var panning = false
    private var resizing = false
    private var space = false
    private var controlPoint: CGPoint?
    private var cachedTip: (key: TipCursor, cursor: NSCursor)?
    private func invalidateTip() { window?.invalidateCursorRects(for: self) }

    // Expose the current native cursor without creating an image per sample.
    var paperCursor: NSCursor {
        if space && !isLocked { return .openHand }
        if tool == .select { return .arrow }
        if tool == .shape || tool == .lasso || quickBox { return .crosshair }
        let key = TipCursor(tool: tool, width: width, eraser: eraser, color: color, scale: scale)
        if let cachedTip, cachedTip.key == key { return cachedTip.cursor }
        let cursor = key.makeCursor()
        cachedTip = (key, cursor)
        return cursor
    }

    private var tracker: NSTrackingArea?
    // Scroll the entire file. Switching the active page only changes the
    // coordinate system for editing, never the position of the document.
    private var origin = CGPoint.zero {
        didSet { if origin != oldValue { viewportChanged() } }
    }
    private func viewportChanged() {
        invalidateTip()
        if !selected.isEmpty { photoToolsChanged() }
    }
    enum ZoomMode { case width, fit, fill, manual }
    private(set) var zoomMode = ZoomMode.width
    var toolsHidden = false {
        didSet {
            if toolsHidden != oldValue && zoomMode == .fit { applyZoom(.fit) }
        }
    }
    private var zoomFinish: DispatchWorkItem?

    private func finishZoom() {
        guard let zoomFinish else { return }
        zoomFinish.cancel()
        self.zoomFinish = nil
        needsDisplay = true
    }
    private(set) var scale: CGFloat = 1 {
        didSet { if scale != oldValue { viewportChanged() } }
    }
    var offset: CGPoint {
        CGPoint(x: origin.x + stack.left(active, scale: scale),
                y: origin.y + stack.top(active, scale: scale))
    }
    private var paper: CGRect {
        screenRect(sheet.pageBounds)
    }

    private func screenRect(_ rect: CGRect) -> CGRect {
        CGRect(origin: offset + rect.origin * scale,
               size: CGSize(width: rect.width * scale, height: rect.height * scale))
    }

    // The adjacent paper is already in the tile cache. Only the exposed
    // strips lose their tint. Never refit or move the pen during expansion.
    private func expandFreeDraw(_ rect: CGRect, startingAt baseline: CGRect? = nil) {
        guard let old = sheet.freeDrawBounds else { return }
        // Reversible previews (shape, straight marker or drag) may retreat.
        // Commit only the extent required by the final placement.
        if let baseline { sheet.freeDrawBounds = baseline }
        sheet.expandFreeDraw(toInclude: rect)
        guard sheet.freeDrawBounds != old else { return }
        zoomMode = .manual
        updateFreeDrawMargins()
    }

    // Solid-color layers need no backing bitmap. Moving a boundary does not
    // invalidate the drawing surface, even at a corner or on Retina displays.
    private var freeDrawMargins: [CALayer] = []

    private func updateFreeDrawMargins() {
        guard sheet.isFreeDraw, let host = layer else {
            for strip in freeDrawMargins { strip.removeFromSuperlayer() }
            freeDrawMargins.removeAll()
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let rects = margins(outside: paper)
        while freeDrawMargins.count < rects.count {
            let strip = CALayer()
            strip.backgroundColor = NSColor.gray.withAlphaComponent(0.15).cgColor
            host.insertSublayer(strip, at: 0)
            freeDrawMargins.append(strip)
        }
        for (i, strip) in freeDrawMargins.enumerated() {
            let rect = i < rects.count ? convertToLayer(rects[i]) : .zero
            if strip.frame != rect { strip.frame = rect }
        }
    }

    private func local(_ p: CGPoint) -> CGPoint { (p - offset) * (1 / scale) }
    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    private func pageIndex(at p: CGPoint) -> Int? {
        guard stack.count > 0 else { return nil }
        if sheet.isFreeDraw { return bounds.contains(p) ? active : nil }
        let i = stack.nearest(to: p.y - origin.y, scale: scale)
        return stack.frame(i, origin: origin, scale: scale).contains(p) ? i : nil
    }

    private func activate(_ i: Int) {
        guard i != active, before == nil, let page = pageAt(i) else { return }
        displayRecentInk()
        active = i
        pageID = page.id
        sheet = page.sheet
        history = historyFor(page.id)
        selected = []
        priorSelection = []
        pageFocused(i)
    }

    private func constrain(followCenter: Bool = false) {
        if sheet.isFreeDraw { needsDisplay = true; return }
        origin = stack.constrained(origin, viewport: bounds.size, scale: scale,
                                   reserveBottomSpace: !screenFill)
        if followCenter && stack.count > 0 {
            activate(stack.nearest(to: bounds.midY-origin.y, scale: scale))
        }
        needsDisplay = true
    }

    // Work in AppKit points. On a 1920 × 1080 canvas Fit reserves 64 pt
    // above and below the page for the floating bars, leaving 952 pt of paper.
    private var screenFill: Bool { zoomMode == .fill && (sheet.isScreen || sheet.isFreeDraw) }

    private func presetScale(_ mode: ZoomMode) -> CGFloat {
        let size = sheet.size
        switch mode {
        case .width: return max(sheet.isFreeDraw ? 0.001 : 0.1, bounds.width * 0.9 / size.width)
        case .fit:
            let reserve: CGFloat = toolsHidden ? 32 : 128
            return max(0.001, min((bounds.width - 32) / size.width, (bounds.height - reserve) / size.height))
        case .fill:
            let x = bounds.width / size.width, y = bounds.height / size.height
            // A screen page must always be fully visible, including in windows
            // whose title bar leaves slightly less than 16:9 for the canvas.
            return max(0.001, sheet.isScreen || sheet.isFreeDraw ? min(x, y) : max(x, y))
        case .manual: return scale
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        if bounds.size != newSize {
            displayRecentInk()
            if let inkPreview {
                inkPreview.remove()
                self.inkPreview = nil
                needsDisplay = true
            }
        }
        let anchor = local(CGPoint(x: bounds.midX, y: 0))
        super.setFrameSize(newSize)
        if isLocked { needsDisplay = true; return }
        scale = presetScale(zoomMode)
        if zoomMode == .fit || screenFill || (sheet.isFreeDraw && zoomMode == .width) {
            alignPage()
        } else {
            origin.x = zoomMode == .manual
                ? bounds.midX - anchor.x * scale - stack.left(active, scale: scale)
                : (bounds.width - stack.widest * scale) / 2
            origin.y = -stack.top(active, scale: scale) - anchor.y * scale
            constrain(followCenter: true)
        }
        zoomed()
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        needsDisplay = true
    }

    private func alignPage() {
        if let rect = sheet.freeDrawBounds {
            origin = CGPoint(x: bounds.midX - rect.midX * scale,
                             y: max(0, (bounds.height - rect.height * scale) / 2) - rect.minY * scale)
            needsDisplay = true
            return
        }
        origin.x = (bounds.width - stack.widest * scale) / 2
        origin.y = max(0, (bounds.height - paper.height)/2) - stack.top(active, scale: scale)
        constrain()
    }

    func fit(_ whole: Bool = false) { applyZoom(whole ? .fit : .width) }
    func fill() { applyZoom(.fill) }

    private func applyZoom(_ mode: ZoomMode) {
        guard !isLocked, before == nil, rightDrag == nil else { return }
        displayRecentInk()
        finishZoom()
        zoomMode = mode
        scale = presetScale(mode)
        alignPage()
        zoomed()
    }

    func zoom(_ factor: CGFloat, at focus: CGPoint? = nil) {
        guard !isLocked, before == nil, rightDrag == nil else { return }
        displayRecentInk()
        let p = focus ?? CGPoint(x: bounds.midX, y: bounds.midY)
        let i = stack.nearest(to: p.y-origin.y, scale: scale)
        let anchor = CGPoint(x: p.x-origin.x, y: p.y-origin.y-stack.top(i, scale: scale)) * (1/scale)
        scale = max(sheet.isFreeDraw ? 0.001 : 0.2, min(8, scale * factor))
        // Reuse nearby resolutions throughout a pinch, then redraw once at
        // the exact backing scale. Pen-down also ends preview immediately.
        zoomFinish?.cancel()
        let finish = DispatchWorkItem { [weak self] in self?.finishZoom() }
        zoomFinish = finish
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.10, execute: finish)
        zoomMode = .manual
        origin = p - anchor * scale
        origin.y -= stack.top(i, scale: scale)
        constrain(followCenter: true)
        zoomed()
    }

    func scroll(by delta: CGPoint) {
        guard !isLocked, before == nil, rightDrag == nil else { return }
        if sheet.isFreeDraw {
            displayRecentInk()
            zoomMode = .manual
            origin = origin + delta
            needsDisplay = true
            return
        }
        if screenFill && stack.count == 1 && bounds.contains(paper) { return }
        let next = stack.constrained(origin + delta, viewport: bounds.size, scale: scale,
                                     reserveBottomSpace: !screenFill)
        guard next != origin else { return }
        displayRecentInk()
        origin = next
        activate(stack.nearest(to: bounds.midY-origin.y, scale: scale))
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) { zoom(1 + event.magnification, at: point(event)) }
    override func scrollWheel(with event: NSEvent) {
        let speed: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 14
        if event.modifierFlags.contains(.command) {
            zoom(exp(event.scrollingDeltaY * speed / 350), at: point(event))
        } else {
            scroll(by: CGPoint(x: event.scrollingDeltaX * speed, y: event.scrollingDeltaY * speed))
        }
    }

    // Render a large selection once. During a drag only the overlay's frame
    // changes. The original vectors are transformed exactly once on release.
    private final class SelectionPreview {
        let base: Sheet
        let original: CGRect
        var target: CGRect
        let overlay = CAShapeLayer()
        let knob = CALayer()

        init?(sheet: Sheet, ids: IndexSet, renderer: Renderer, pixels: CGFloat) {
            let frame = sheet.bounds(of: ids)
            guard !frame.isEmpty, frame.width.isFinite, frame.height.isFinite else { return nil }
            // Bound transient memory even at maximum zoom. The final image
            // always comes from full-resolution page tiles.
            // Cap only the moving texture for a dense selection. Drawing
            // several megapixels on first drag can stall a 60 Hz display.
            let edge: CGFloat = ids.count >= 512 ? 1080 : 2560
            let resolution = min(pixels, edge / max(frame.width, frame.height))
            let w = Int(ceil(frame.width * resolution)), h = Int(ceil(frame.height * resolution))
            guard let bitmap = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            bitmap.translateBy(x: 0, y: CGFloat(h))
            bitmap.scaleBy(x: CGFloat(w)/frame.width, y: -CGFloat(h)/frame.height)
            bitmap.translateBy(x: -frame.minX, y: -frame.minY)
            var ink = sheet
            var base = sheet
            if ids.count == sheet.items.count {
                base.items = []
            } else {
                ink.items = ids.map { sheet.items[$0] }
                base.items = sheet.items.indices.compactMap { ids.contains($0) ? nil : sheet.items[$0] }
            }
            PageTiles(inkOnly: true, budgetMB: 24).paint(ink, page: 0, renderer: renderer,
                in: bitmap, scale: resolution, area: frame)
            guard let image = bitmap.makeImage() else { return nil }
            self.base = base
            original = frame
            target = frame
            let blue = NSColor(rgb: 0x1178EE)
            overlay.contents = image
            overlay.fillColor = blue.withAlphaComponent(0.075).cgColor
            overlay.strokeColor = blue.cgColor
            overlay.lineWidth = 1.5
            overlay.lineDashPattern = [5, 5]
            knob.backgroundColor = blue.cgColor
            knob.borderColor = NSColor.white.cgColor
            knob.borderWidth = 2
            knob.cornerRadius = 7
            knob.bounds = CGRect(x: 0, y: 0, width: 14, height: 14)
            overlay.addSublayer(knob)
        }

        deinit { overlay.removeFromSuperlayer() }
    }
    private var selectionPreview: SelectionPreview?
    private let selectionTint = CALayer()

    // The translucent interior of a large selection is expensive to blend
    // into every paper pixel. Give it to the compositor and keep the border
    // and handle in the normal drawing pass. The drag preview has its own tint.
    override func viewWillDraw() {
        super.viewWillDraw()
        guard selected.count >= 32, selectionPreview == nil, let host = layer else {
            selectionTint.removeFromSuperlayer()
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let visible = selectionFrame.intersection(bounds)
        guard !visible.isEmpty else {
            selectionTint.removeFromSuperlayer()
            return
        }
        if selectionTint.superlayer !== host {
            selectionTint.name = "SelectionTint"
            selectionTint.backgroundColor = NSColor(rgb: 0x1178EE).withAlphaComponent(0.075).cgColor
            host.addSublayer(selectionTint)
        }
        selectionTint.frame = convertToLayer(visible)
    }

    private func positionPreview(_ preview: SelectionPreview) {
        guard let host = layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let box = selectionFrame
        let overlay = preview.overlay
        if overlay.superlayer == nil { host.addSublayer(overlay) }
        overlay.contentsScale = host.contentsScale
        let lastSize = overlay.bounds.size
        overlay.frame = convertToLayer(box.insetBy(dx: 5, dy: 5))
        if overlay.bounds.size != lastSize || overlay.path == nil {
            overlay.path = CGPath(rect: overlay.bounds.insetBy(dx: -5, dy: -5), transform: nil)
            preview.knob.position = convertToLayer(CGPoint(x: box.maxX, y: box.maxY)) - overlay.frame.origin
        }
    }

    private var selectionFrame: CGRect {
        guard !selected.isEmpty else { return .null }
        let r = selectionPreview?.target ?? sheet.bounds(of: selected)
        return CGRect(origin: offset + r.origin * scale,
                      size: CGSize(width: r.width * scale, height: r.height * scale)).insetBy(dx: -5, dy: -5)
    }

    private func handle(for rect: CGRect) -> CGRect {
        return CGRect(x: rect.maxX-5, y: rect.maxY-5, width: 10, height: 10)
    }

    private var region: CGPath {
        let path = CGMutablePath()
        guard let a = tracing.first, let b = tracing.last else { return path }
        if !tracingBox {
            path.addLines(between: tracing)
            path.closeSubpath()
        } else {
            path.addRect(CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(a.x-b.x), height: abs(a.y-b.y)))
        }
        return path
    }

    private func drawSelection(in ctx: CGContext) {
        guard !selected.isEmpty || !tracing.isEmpty else { return }
        ctx.saveGState()
        let blue = NSColor(rgb: 0x1178EE)
        ctx.setStrokeColor(blue.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setFillColor(blue.withAlphaComponent(0.075).cgColor)
        ctx.setLineDash(phase: 0, lengths: [5, 4])
        if let photo = selectedPhoto {
            photo.drawHandles(in: ctx, frame: screenRect(photo.frame), cropping: cropping)
        } else if !selected.isEmpty {
            let rect = selectionFrame
            if selectionTint.superlayer == nil || NSGraphicsContext.current?.isDrawingToScreen == false {
                ctx.fill(rect)
            }
            ctx.stroke(rect)
            let handle = handle(for: rect)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: handle.insetBy(dx: -2, dy: -2))
            ctx.setFillColor(blue.cgColor)
            ctx.fillEllipse(in: handle)
        }
        if tracing.count > 1 && tracePreview == nil {
            ctx.setFillColor(blue.withAlphaComponent(0.1).cgColor)
            var transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: offset.x, ty: offset.y)
            if let shape = region.copy(using: &transform) { ctx.addPath(shape) }
            ctx.drawPath(using: .eoFillStroke)
        }
        ctx.restoreGState()
    }

    private func margins(outside rect: CGRect) -> [CGRect] {
        let hole = rect.intersection(bounds)
        guard !hole.isEmpty else { return [bounds] }
        return [
            CGRect(x: 0, y: 0, width: hole.minX, height: bounds.height),
            CGRect(x: hole.maxX, y: 0, width: bounds.width-hole.maxX, height: bounds.height),
            CGRect(x: hole.minX, y: 0, width: hole.width, height: hole.minY),
            CGRect(x: hole.minX, y: hole.maxY, width: hole.width, height: bounds.height-hole.maxY)
        ]
    }

    private var isDarkAppearance: Bool {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private func drawDesk(in ctx: CGContext, dirty: CGRect, dark: Bool) {
        // Clip each exposed margin separately to avoid shading the full viewport.
        let exposed = margins(outside: paper.insetBy(dx: 1, dy: 1))
        if dark {
            for rect in exposed where !rect.isEmpty && rect.intersects(dirty) {
                ctx.saveGState()
                ctx.clip(to: rect)
                deskGradient?.draw(in: bounds, angle: 90)
                ctx.restoreGState()
            }
        } else {
            ctx.saveGState()
            ctx.setFillColor(Self.lightDeskColor)
            ctx.setShouldAntialias(false) // Avoid hairline seams where fractional margin rects meet.
            for rect in exposed where !rect.isEmpty && rect.intersects(dirty) {
                ctx.fill(rect.intersection(dirty))
            }
            ctx.restoreGState()
        }
    }

    // Screen-only guides. The saved note and exported PDF are continuous.
    private func drawFreeDrawGuides(in ctx: CGContext) {
        updateFreeDrawMargins()
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let w = Sheet.freeDrawUnit.width * scale, h = Sheet.freeDrawUnit.height * scale
        guard min(w, h) > 16 else { return }
        ctx.setStrokeColor(NSColor.gray.withAlphaComponent(0.48).cgColor)
        ctx.setLineWidth(1)
        ctx.setLineDash(phase: 0, lengths: [5, 5])
        for x in stride(from: offset.x.truncatingRemainder(dividingBy: w), through: bounds.maxX, by: w) {
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addLine(to: CGPoint(x: x, y: bounds.maxY))
        }
        for y in stride(from: offset.y.truncatingRemainder(dividingBy: h), through: bounds.maxY, by: h) {
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: bounds.maxX, y: y))
        }
        ctx.strokePath()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: dirtyRect)
        let interior = sheet.isFreeDraw || paper.insetBy(dx: 2, dy: 2).contains(dirtyRect)
        let dark = !interior && isDarkAppearance
        if !interior { drawDesk(in: ctx, dirty: dirtyRect, dark: dark) }
        let range = stack.visible(in: dirtyRect.insetBy(dx: -32, dy: -32), origin: origin, scale: scale)
        for i in range {
            let frame = sheet.isFreeDraw ? bounds : stack.frame(i, origin: origin, scale: scale)
            guard let content = i == active ? sheet : pageAt(i)?.sheet else { continue }
            if !interior {
                ctx.saveGState()
                ctx.setShadow(offset: .zero, blur: dark ? 15 : 12,
                              color: dark ? Self.darkPaperShadow : Self.lightPaperShadow)
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fill(frame)
                ctx.restoreGState()
            }
            guard dirtyRect.intersects(frame) else { continue }
            ctx.saveGState()
            ctx.clip(to: frame)
            let reference = sheet.isFreeDraw ? offset : frame.origin
            ctx.translateBy(x: reference.x, y: reference.y)
            ctx.scaleBy(x: scale, y: scale)
            let area = ctx.boundingBoxOfClipPath
            // Even during a drag, repair only the changed ink. In particular,
            // never replay a vector PDF for every mouse or tablet sample.
            let visible = i == active ? (photoPreview?.base ?? selectionPreview?.base ?? content) : content
            if i == active, selectionPreview != nil || photoPreview != nil, visible.background == nil, visible.items.isEmpty {
                // When everything is selected, draw plain paper once without
                // filling the cache with temporary empty bitmaps.
                renderer.draw(visible, in: ctx, scale: scale, area: area)
            } else {
                tiles.paint(visible, page: i, renderer: renderer, in: ctx, scale: scale,
                            area: area, preview: zoomFinish != nil || inLiveResize)
            }
            if i == active, shapePreview == nil, inkPreview == nil, let live {
                let pad = live.width / 2 + 3 / scale
                renderer.draw(live, in: ctx, liveArea: area.insetBy(dx: -pad, dy: -pad))
            }
            ctx.restoreGState()
        }
        if sheet.isFreeDraw { drawFreeDrawGuides(in: ctx) }
        if selectionPreview == nil && photoPreview == nil { drawSelection(in: ctx) }
    }

    override func resetCursorRects() {
        let rect = visibleRect
        if space && !isLocked {
            addCursorRect(rect, cursor: .openHand)
            return
        }
        guard !rect.isEmpty, stack.count > 0 else { return }
        let cursor = paperCursor
        if sheet.isFreeDraw { addCursorRect(rect, cursor: cursor); return }
        for page in stack.visible(in: rect, origin: origin, scale: scale) {
            let area = stack.frame(page, origin: origin, scale: scale).intersection(rect)
            if !area.isEmpty { addCursorRect(area, cursor: cursor) }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // AppKit keeps .inVisibleRect up to date through resizing and Spaces.
        guard tracker == nil else { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        tracker = area
        addTrackingArea(area)
    }
    override func mouseExited(with event: NSEvent) { controlPoint = nil }
    override func mouseMoved(with event: NSEvent) { _ = handleControlErase(event) }

    // Track contact locally. Leave AppKit's process-wide coalescing policy
    // alone, including across rapid lifts, focus changes and window teardown.
    private(set) var closing = false
    private var tabletContact = false
    private var rawStart: TimeInterval?
    private var waitForLift = false

    private func endTabletContact() {
        tabletContact = false
        rawStart = nil
    }

    override func tabletPoint(with event: NSEvent) {
        if closing {
            // A cancelled save must remember a lift during the write, but
            // no new point may become part of the frozen snapshot.
            if event.type == .tabletPoint && event.pressure == 0 && !event.buttonMask.contains(.penTip) {
                waitForLift = false
            }
            return
        }
        if handleControlErase(event) { return }
        guard event.type == .tabletPoint else { return }
        motionReceived?(event.timestamp)
        let pressed = event.buttonMask.contains(.penTip)
        if !pressed && event.pressure == 0 {
            waitForLift = false
            if tabletContact { finishGesture(at: lastPoint) }
            return
        }
        guard !waitForLift, tool.draws, tool != .shape else { return }
        let p = point(event)
        if live == nil {
            // Some drivers deliver tip contact before (or without) mouseDown.
            // Require explicit contact on the canvas, never mere proximity.
            guard pressed, event.pressure > 0, before == nil, rightDrag == nil,
                  !panning, !space, selected.isEmpty, controlPage(at: p) != nil,
                  event.modifierFlags.intersection([.control, .command, .shift]).isEmpty else { return }
            beginContact(event, tablet: true)
            if tabletContact { rawStart = event.timestamp }
            return
        }
        tabletContact = true
        if p != lastPoint { updateGesture(to: p, shift: event.modifierFlags.contains(.shift)) }
    }

    override func tabletProximity(with event: NSEvent) {
        if !event.isEnteringProximity {
            controlPoint = nil
            waitForLift = false
            // The T605 in Raw mode sends proximity-out on every high
            // lift. Seal at the last actual contact.
            if tabletContact { finishGesture(at: lastPoint) }
        }
        super.tabletProximity(with: event)
    }

    // A close click may arrive without a tip-up. Commit at the last canvas
    // sample, never at the title-bar coordinates or a later hover position.
    func prepareForClose() {
        guard !closing else { return }
        closing = true
        if tabletContact { waitForLift = true }
        finishControlErase()
        finishRightDrag()
        finishGesture(at: lastPoint)
        // Leave the last visible preview in place while the snapshot is
        // being written. Avoid rasterizing it or a new zoom level on exit.
        retireInk?.cancel()
        retireInk = nil
        zoomFinish?.cancel()
        zoomFinish = nil
        endTabletContact()
        panning = false
        space = false
        controlPoint = nil
    }

    func resumeAfterCancelledClose() {
        closing = false
        displayRecentInk()
        superview?.needsLayout = true
        needsDisplay = true
        invalidateTip()
    }

    func finishPenContact() {
        if live != nil, tool != .shape { finishGesture(at: lastPoint) }
        endTabletContact()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            finishPenContact()
            displayRecentInk()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    private(set) var pageID = UUID()

    func prepareSwitch(to id: UUID?) -> PageTiles? {
        tiles.preparation(for: id)
    }

    func installPreparedTiles(_ prepared: PageTiles, for id: UUID) {
        tiles.install(prepared, for: id)
    }

    func load(_ book: Notebook, at i: Int, reuseTiles: Bool = false) {
        finishControlErase()
        cancelGesture()
        finishZoom()
        let sameBook = book.id == bookID
        if !sameBook {
            applyPaperToAll = false
            lastTexture = nil
        }
        if reuseTiles && !sameBook { tiles.switchBook(from: bookID, to: book.id) }
        else { tiles.reset() }
        bookID = book.id
        stack = PageStack(pages: book.pages)
        active = i
        let page = book.pages[i]
        pageID = page.id
        setLocked(false)
        renderer.source = book.source
        history = historyFor(page.id)
        selected = []
        priorSelection = []
        sheet = page.sheet
        updateFreeDrawMargins()
        applyZoom(sameBook ? zoomMode : (sheet.isScreen || sheet.isFreeDraw ? .fill : .width))
    }

    // Navigation within the same, unmodified page order keeps rendered
    // neighbors, including expensive PDF backgrounds, available for reuse.
    func jump(to i: Int) {
        guard (0..<stack.count).contains(i) else { return }
        finishControlErase()
        cancelGesture()
        setLocked(false)
        if i == active {
            selected = []
            priorSelection = []
            pageFocused(i)
        } else {
            activate(i)
        }
        applyZoom(zoomMode)
    }

    func didAppendPage(_ page: Page) {
        let previousWidth = stack.widest
        stack.append(page.sheet.size)
        origin.x -= (stack.widest - previousWidth) * scale / 2
        // Keep the pen and the last line stationary. A short final page may
        // already be centered, so do not realign when it becomes an inner page.
        needsDisplay = true
    }

    private func commit(_ old: Sheet, stroke: Mark? = nil, invalidated: Bool = false) {
        guard old != sheet else { return }
        if let stroke {
            history.recordStroke(stroke, from: old.freeDrawBounds, to: sheet.freeDrawBounds)
            // Pending dirty rectangles now draw committed ink instead of the preview.
            tiles.append(stroke, page: active, renderer: renderer)
        } else {
            history.record(old)
            if !invalidated { repaintChanges(from: old) }
        }
        if stroke == nil && !selected.isEmpty { photoToolsChanged() }
        changed(stroke)
    }

    private func applyPaper(_ change: PaperChange) {
        displayRecentInk()
        guard sheet.background == nil, before == nil, rightDrag == nil, stack.count > 0 else { return }
        if applyPaperToAll, editPaperBatch != nil {
            performPaperBatch(.apply(change))
            return
        }
        let old = sheet
        change.apply(to: &sheet)
        if sheet.size != old.size {
            if sheet.isScreen && !isLocked { zoomMode = .fill }
            updateLayout(from: old.size)
        }
        commit(old)
    }

    private func performPaperBatch(_ action: PaperBatch) {
        guard let book = editPaperBatch?(action) else { return }
        let oldOffset = offset, oldSize = sheet.size
        sheet = book.pages[active].sheet
        history = historyFor(pageID)
        switch action {
        case .apply(.style): break
        case .apply(.layout), .undo, .redo:
            // Rebuild positions once instead of resizing the stack per page.
            stack = PageStack(pages: book.pages)
            if oldSize != sheet.size && !isLocked {
                if sheet.isScreen { zoomMode = .fill }
                applyZoom(zoomMode)
            } else {
                origin = oldOffset - CGPoint(x: stack.left(active, scale: scale), y: stack.top(active, scale: scale))
            }
        }
        tiles.reset()
        needsDisplay = true
        changed(nil)
    }

    func changeLayout(_ format: PaperFormat, landscape: Bool) {
        applyPaper(.layout(format, landscape: landscape))
    }

    private func updateLayout(from oldSize: CGSize) {
        guard oldSize != sheet.size else { return }
        let oldOffset = offset
        stack.resize(active, to: sheet.size)
        if isLocked {
            origin.x = oldOffset.x - stack.left(active, scale: scale)
        } else {
            applyZoom(zoomMode)
        }
    }

    func changePaper(_ paper: Paper) {
        var template = sheet
        template.paper = paper
        applyPaper(.style(paper, color: template.paperColor, ruling: template.ruling))
    }

    func changeRuling(_ update: (inout Ruling) -> Void) {
        guard sheet.paper != .blank else { return }
        var style = sheet.ruling
        update(&style)
        guard Ruling.range.contains(style.millimeters) else { return }
        if let width = style.thicknessMM, !Ruling.thicknessRange.contains(width) { return }
        if let fade = style.fadePercent, !Ruling.fadeRange.contains(fade) { return }
        applyPaper(.style(sheet.paper, color: sheet.paperColor, ruling: style))
    }

    func changePaperColor(_ rgb: Int) {
        applyPaper(.style(sheet.paper, color: rgb == Sheet.defaultColor ? nil : rgb, ruling: sheet.ruling))
    }

    func clear() {
        cancelGesture()
        let old = sheet
        selected = []
        sheet.items.removeAll()
        commit(old)
    }

    override func selectAll(_ sender: Any?) {
        displayRecentInk()
        guard before == nil else { return }
        if !tool.selects { shortcut(.tool(.select)) }
        selected = IndexSet(sheet.items.indices.filter { !sheet.items[$0].isLockedPhoto })
    }

    func deleteSelection() {
        guard before == nil, !selected.isEmpty, selectedPhoto?.locked != true else { return }
        let old = sheet
        for range in selected.rangeView.reversed() { sheet.items.removeSubrange(range) }
        selected = []
        commit(old)
    }

    private func copySelection() -> Bool {
        guard before == nil, !selected.isEmpty else { return false }
        let payload = Clipping(origin: pageID, items: selected.map { sheet.items[$0] })
        return payload.write(to: .general)
    }

    @objc func copy(_ sender: Any?) { _ = copySelection() }

    @objc func cut(_ sender: Any?) {
        if selectedPhoto?.locked != true, copySelection() { deleteSelection() }
    }

    @objc func paste(_ sender: Any?) {
        displayRecentInk()
        guard before == nil, !closing else { return }
        guard let payload = Clipping.read(from: .general) else {
            guard let input = PhotoInput.read(.general) else {
                imageNotice("Không có ảnh hoặc vùng chọn để dán")
                return
            }
            importImage(input)
            return
        }
        if !tool.selects { shortcut(.tool(.select)) }
        let old = sheet
        let view = sheet.isFreeDraw ? bounds : bounds.intersection(paper)
        let visible = CGRect(origin: local(view.origin), size: CGSize(width: view.width / scale, height: view.height / scale))
        let copies = payload.placed(on: pageID, size: sheet.size, visible: visible, step: 18 / scale, unbounded: sheet.isFreeDraw)
        sheet.items.append(contentsOf: copies)
        selected = IndexSet(old.items.count..<sheet.items.count)
        if sheet.isFreeDraw { expandFreeDraw(sheet.bounds(of: selected)) }
        commit(old)
        if selectedPhoto != nil { imageNotice("Đã thêm ảnh") }
    }

    func duplicateSelection() {
        guard before == nil, !selected.isEmpty, selectedPhoto?.locked != true else { return }
        let old = sheet
        let frame = sheet.bounds(of: selected)
        let step: CGFloat = 18 / scale
        var delta = CGPoint(x: step, y: step)
        if !sheet.isFreeDraw {
            if frame.maxX + step > sheet.size.width { delta.x = -step }
            if frame.maxY + step > sheet.size.height { delta.y = -step }
            delta = frame.limited(delta, to: sheet.size)
        }
        let copies = selected.map { old.items[$0].transformed(origin: .zero, scale: 1, delta: delta) }
        sheet.items.append(contentsOf: copies)
        selected = IndexSet(old.items.count..<sheet.items.count)
        if sheet.isFreeDraw { expandFreeDraw(sheet.bounds(of: selected)) }
        commit(old)
    }

    func insertImage(_ input: PreparedPhoto, at location: CGPoint? = nil) {
        cancelGesture()
        let size = CGSize(width: input.bitmap.width, height: input.bitmap.height)
        let view = sheet.isFreeDraw ? bounds : bounds.intersection(paper)
        let center = location ?? local(view.isEmpty ? CGPoint(x: bounds.midX, y: bounds.midY) :
                                      CGPoint(x: view.midX, y: view.midY))
        let target = sheet.isFreeDraw ? Sheet.freeDrawUnit : sheet.size
        let ratio = min(0.52 * target.width / size.width, 0.65 * target.height / size.height,
                        0.72 * bounds.width / scale / size.width, 0.6 * bounds.height / scale / size.height)
        let w = size.width * ratio, h = size.height * ratio
        let rect = CGRect(x: center.x - w/2, y: center.y - h/2, width: w, height: h)
        let old = sheet
        let shift = sheet.isFreeDraw ? CGPoint.zero : rect.limited(.zero, to: sheet.size)
        let placed = rect.offsetBy(dx: shift.x, dy: shift.y)
        let photo = Photo(id: UUID(), data: input.data, frame: placed)
        renderer.remember(input.bitmap, for: photo.id)
        lastTexture = input.preview.map { (photo.id, $0) }
        sheet.items.append(.image(photo))
        expandFreeDraw(rect)
        selected = [sheet.items.count - 1]
        commit(old)
    }

    // History snapshots share unchanged point arrays. A typical edit changes
    // just one item, so keep the rest of this page and neighboring pages hot.
    private func repaintChanges(from old: Sheet) {
        var oldPaper = old, newPaper = sheet
        oldPaper.items = []
        newPaper.items = []
        if sheet.isFreeDraw { oldPaper.freeDrawBounds = newPaper.freeDrawBounds }
        guard oldPaper == newPaper else {
            tiles.reset()
            needsDisplay = true
            return
        }
        let a = old.items, b = sheet.items
        var first = 0, endA = a.count, endB = b.count
        while first < min(endA, endB), a[first] == b[first] { first += 1 }
        while first < min(endA, endB), a[endA-1] == b[endB-1] {
            endA -= 1
            endB -= 1
        }
        var region = CGRect.null
        for item in a[first..<endA] { region = region.union(item.bounds) }
        for item in b[first..<endB] { region = region.union(item.bounds) }
        guard !region.isNull else { return }
        tiles.markDirty(active, in: region)
        invalidateInk(region)
    }

    private func restore(_ snapshot: Sheet) {
        let old = sheet
        if !selected.isEmpty { selected = [] }
        sheet = snapshot
        if sheet.isFreeDraw {
            if sheet.freeDrawBounds != old.freeDrawBounds { updateFreeDrawMargins() }
        } else {
            updateLayout(from: old.size)
        }
        repaintChanges(from: old)
        changed(nil)
    }

    func undo() {
        displayRecentInk()
        guard history.canUndo, before == nil else { return }
        if let batch = history.undoBatch, editPaperBatch != nil { performPaperBatch(.undo(batch)) }
        else { restore(history.undo(sheet)) }
    }

    func redo() {
        displayRecentInk()
        guard history.canRedo, before == nil else { return }
        if let batch = history.redoBatch, editPaperBatch != nil { performPaperBatch(.redo(batch)) }
        else { restore(history.redo(sheet)) }
    }

    private func removeShapePreview() {
        shapePreview?.removeFromSuperlayer()
        shapePreview = nil
    }

    private func previewShape(to end: CGPoint, constrained: Bool) {
        let next = shape.mark(from: startPoint, to: end, on: sheet.size, width: width,
                              color: color, constrained: constrained, scale: scale, unbounded: sheet.isFreeDraw)
        expandFreeDraw(next?.bounds ?? .null, startingAt: before?.freeDrawBounds)
        guard let host = layer else {
            if let live { invalidateInk(live.bounds) }
            live = next
            if let next { invalidateInk(next.bounds) }
            return
        }
        live = next
        guard let next else { removeShapePreview(); return }
        // Only the vector overlay changes during dragging. Neither the page
        // tiles nor the undo/autosave state are touched until mouse-up.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let preview = shapePreview ?? CAShapeLayer()
        if shapePreview == nil {
            preview.fillColor = nil
            preview.lineCap = .round
            preview.lineJoin = .round
            host.addSublayer(preview)
            shapePreview = preview
        }
        preview.contentsScale = host.contentsScale
        preview.frame = host.bounds
        preview.strokeColor = NSColor(rgb: next.color).cgColor
        preview.lineWidth = next.width * scale
        preview.lineDashPattern = next.dash?.lengths(width: preview.lineWidth).map { NSNumber(value: $0) }
        let transform = pageToLayer(host)
        let path = CGMutablePath()
        path.addLines(between: next.points, transform: transform)
        preview.path = path
    }

    private func pageToLayer(_ host: CALayer) -> CGAffineTransform {
        let origin = convertToLayer(offset)
        let axis = convertToLayer(offset + CGPoint(x: scale, y: scale)) - origin
        return CGAffineTransform(a: axis.x, b: 0, c: 0, d: axis.y,
                                 tx: origin.x-host.bounds.minX, ty: origin.y-host.bounds.minY)
    }

    private func clearTrace() {
        tracePreview?.removeFromSuperlayer()
        tracePreview = nil
        tracing.removeAll(keepingCapacity: true)
        quickBox = false
    }

    private func updateTrace(to end: CGPoint) {
        if tracingBox {
            if tracing.count == 1 { tracing.append(end) } else { tracing[1] = end }
        } else {
            guard let last = tracing.last, last.distance(to: end) * scale > 1 else { return }
            tracing.append(end)
        }
        // The moving outline is independent of page tiles and document history.
        guard let host = layer else { needsDisplay = true; return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let preview = tracePreview ?? CAShapeLayer()
        if tracePreview == nil {
            let blue = NSColor(rgb: 0x1178EE)
            preview.strokeColor = blue.cgColor
            preview.fillColor = blue.withAlphaComponent(0.1).cgColor
            preview.fillRule = .evenOdd
            preview.lineDashPattern = [5,4]
            preview.lineWidth = 1.5
            preview.contentsScale = host.contentsScale
            preview.frame = host.bounds
            host.addSublayer(preview)
            tracePreview = preview
        }
        var transform = pageToLayer(host)
        preview.path = region.copy(using: &transform)
    }

    private func cancelGesture() {
        displayRecentInk()
        inkPreview?.remove()
        inkPreview = nil
        if tabletContact { waitForLift = true }
        endTabletContact()
        controlPoint = nil
        controlErasing = false
        if let preview = selectionPreview {
            tiles.markDirty(active, in: preview.original)
            selectionPreview = nil
        }
        if photoPreview != nil {
            if let photo = selectedPhoto { tiles.markDirty(active, in: photo.bounds) }
            photoPreview = nil
        }
        photoHandle = nil
        rightDrag = nil
        removeShapePreview()
        panning = false
        if let before {
            if sheet != before { repaintChanges(from: before) }
            sheet = before
            selected = priorSelection
        }
        clearTrace()
        moving = false
        resizing = false
        live = nil
        before = nil
        needsDisplay = true
    }

    private func invalidateInk(_ rect: CGRect) {
        setNeedsDisplay(screenRect(rect).insetBy(dx: -3, dy: -3))
    }

    private func erase(_ a: CGPoint, _ b: CGPoint) {
        let changed = sheet.erase(from: a, to: b, radius: eraser.diameter/2, whole: eraser == .stroke)
        if !changed.isNull {
            tiles.markDirty(active, in: changed)
            invalidateInk(changed)
        }
    }

    // A held Control key acts as pen contact. Arming alone never changes ink.
    private func controlPage(at p: CGPoint) -> Int? {
        guard bounds.contains(p) else { return nil }
        if let parent = superview,
           parent.hitTest(convert(p, to: parent.superview)) !== self { return nil }
        return pageIndex(at: p)
    }

    private func usesControlEraser(_ event: NSEvent) -> Bool {
        event.modifierFlags.intersection([.control, .command, .option]) == .control
    }

    private func beginControlErase(at p: CGPoint) {
        guard !controlErasing, rightDrag == nil, !panning, !space,
              !quickBox, !moving, !resizing, tracing.isEmpty else { return }
        // Preserve an in-progress pen stroke before switching the tip.
        if live != nil { finishGesture(at: lastPoint) }
        guard before == nil || tool == .eraser else { return }
        finishZoom()
        tool = .eraser
        controlErasing = true
        controlPoint = controlPage(at: p) == nil ? nil : p
    }

    private func handleControlErase(_ event: NSEvent) -> Bool {
        guard controlErasing else { return false }
        guard usesControlEraser(event) else {
            finishControlErase()
            return false
        }
        let previous = controlPoint
        let current = point(event)
        guard let page = controlPage(at: current) else {
            controlPoint = nil // Do not bridge a toolbar, page gap or window exit.
            return true
        }
        if current == previous && (event.type == .mouseMoved || event.type == .tabletPoint) { return true }
        controlPoint = current
        if page != active {
            commitControlPage()
            activate(page)
            guard page == active else { return true }
        }
        if before == nil {
            before = sheet
            priorSelection = selected
            if !selected.isEmpty { selected = [] }
        }
        let start = previous.flatMap { pageIndex(at: $0) == page ? $0 : nil } ?? current
        erase(local(start), local(current))
        return true
    }

    private func commitControlPage() {
        guard let old = before else { return }
        before = nil
        commit(old, invalidated: true)
    }

    func finishControlErase() {
        guard controlErasing else { return }
        controlErasing = false
        controlPoint = nil
        commitControlPage()
        tool = penTool
    }

    private func hitItem(at point: CGPoint, on content: Sheet) -> Int? {
        content.items.lastIndex { $0.contains(point, tolerance: 4 / scale) }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard !closing else { return }
        displayRecentInk()
        if handleControlErase(event) { return }
        guard before == nil, !panning, rightDrag == nil else { return }
        let p = point(event)
        guard let page = pageIndex(at: p),
              let content = page == active ? sheet : pageAt(page)?.sheet else { return }
        finishZoom()
        window?.makeFirstResponder(self)
        rightDrag = RightDrag(page: page, last: p)
        let frame = stack.frame(page, origin: origin, scale: scale)
        let q = (p - frame.origin) * (1 / scale)
        if let index = hitItem(at: q, on: content), !content.items[index].isLockedPhoto {
            removeCrossed([index], on: page)
        }
    }

    private func removeCrossed(_ hits: IndexSet, on page: Int) {
        guard !hits.isEmpty else { return }
        if before == nil {
            activate(page)
            guard active == page else { return }
            before = sheet
            priorSelection = selected
        }
        var remaining = selected
        for range in hits.rangeView.reversed() {
            for i in range {
                let bounds = sheet.items[i].bounds
                tiles.markDirty(active, in: bounds)
                invalidateInk(bounds)
            }
            sheet.items.removeSubrange(range)
            if !remaining.isEmpty {
                remaining.remove(integersIn: range)
                remaining.shift(startingAt: range.upperBound, by: -range.count)
            }
        }
        if remaining != selected { selected = remaining }
    }

    private func sweepRight(to p: CGPoint) {
        guard let drag = rightDrag, p != drag.last else { return }
        // A slightly unsteady click should still remove only the topmost item.
        guard drag.dragging || p.distance(to: drag.last) >= 2 else { return }
        rightDrag?.dragging = true
        rightDrag?.last = p
        let frame = stack.frame(drag.page, origin: origin, scale: scale)
        let a = (drag.last - frame.origin) * (1 / scale)
        let b = (p - frame.origin) * (1 / scale)
        let hits = drag.page == active
            ? sheet.objectsCrossed(from: a, to: b, tolerance: 4 / scale)
            : pageAt(drag.page)?.sheet.objectsCrossed(from: a, to: b, tolerance: 4 / scale) ?? []
        removeCrossed(hits, on: drag.page)
    }

    override func rightMouseDragged(with event: NSEvent) {
        if handleControlErase(event) { return }
        sweepRight(to: point(event))
    }

    override func rightMouseUp(with event: NSEvent) {
        if handleControlErase(event) { return }
        guard rightDrag != nil else { return }
        let p = point(event)
        sweepRight(to: p)
        finishRightDrag()
    }

    func finishRightDrag() {
        guard rightDrag != nil else { return }
        rightDrag = nil
        guard let old = before else { return }
        before = nil
        commit(old, invalidated: true)
    }

    override func mouseDown(with event: NSEvent) {
        guard !closing else { return }
        if usesControlEraser(event) {
            beginControlErase(at: point(event))
        }
        if handleControlErase(event) { return }
        guard rightDrag == nil else { return }
        waitForLift = false
        if let rawStart, live != nil, abs(event.timestamp - rawStart) < 0.015,
           point(event).distance(to: offset + startPoint * scale) < 1.5 {
            self.rawStart = nil
            return
        }
        beginContact(event, tablet: event.subtype == .tabletPoint)
    }

    private func beginContact(_ event: NSEvent, tablet: Bool) {
        // Some drivers can send a new contact before a separate lift event.
        // Seal the preceding stroke at its last sample without joining them.
        if live != nil && tool != .shape { finishGesture(at: lastPoint) }
        if !tablet { endTabletContact() }
        finishZoom()
        if window?.firstResponder !== self { window?.makeFirstResponder(self) }
        let p = point(event)
        let shift = event.modifierFlags.contains(.shift)
        let option = event.modifierFlags.contains(.option)
        let photoHit = shift || option ? nil : selectedPhoto?.handle(at: local(p), scale: scale, cropping: cropping)
        let hitHandle = photoHit != nil || (!shift && !selected.isEmpty && selectedPhoto == nil &&
            handle(for: selectionFrame).insetBy(dx: -5, dy: -5).contains(p))
        let target = pageIndex(at: p)
        lastPoint = p
        panning = space || (target == nil && !hitHandle)
        if panning { return }
        if !hitHandle, let target { activate(target) }
        let q = local(p)
        startPoint = q
        before = sheet
        priorSelection = selected
        resizing = hitHandle && photoHit == nil
        moving = photoHit != nil
        photoHandle = photoHit
        if hitHandle { return }
        if shift {
            displayRecentInk()
            quickBox = true
            tracing = [q]
            return
        }
        // A temporary selection can be dragged and resized without switching
        // the active pen. Outside it the original tool resumes immediately.
        if !option && selectedPhoto == nil && selectionFrame.contains(p) {
            moving = true
            return
        }
        if !selected.isEmpty { selected = [] }
        switch tool {
        case .select, .lasso:
            if !option, let hit = hitItem(at: q, on: sheet) {
                selected = [hit]
                moving = true
                if selectedPhoto != nil { photoHandle = .move }
            } else {
                tracing = [q]
            }
        case .eraser:
            erase(q, q)
        case .shape:
            break
        case .marker, .pen, .fine, .fountain:
            if tablet { tabletContact = true }
            straight = tool == .marker && option
            live = Mark(at: q, width: width, color: color, highlight: tool == .marker, nib: tool.nib)
            if let live {
                expandFreeDraw(live.bounds)
                if let host = layer, !live.highlight {
                    let rect = convertToLayer(sheet.isFreeDraw ? bounds : paper.intersection(bounds)).offsetBy(dx: -host.bounds.minX, dy: -host.bounds.minY)
                    inkPreview = InkPreview(host: host, visible: rect, pageToLayer: pageToLayer(host), stroke: live)
                    if inkPreview != nil { retireInk?.cancel() }
                }
                if inkPreview == nil { invalidateInk(live.bounds) }
            }
        }
    }

    // Commit every lift immediately to the model, tiles, undo history and
    // autosave. Keep its visible path until the next quiet frame, grouping
    // short contacts into one backing-store update instead of one per tap.
    private func completePreview(_ preview: InkPreview, stroke: Mark) {
        inkPreview = nil
        let area = screenRect(stroke.bounds)
        recentInk.append((preview, area.insetBy(dx: -3, dy: -3)))
        retireInk?.cancel()
        // Bound the number of dirty rectangles per handoff. A single long
        // stroke has many pieces but only one rectangle, so it can wait for
        // idle unless it reaches the separate layer budget.
        if recentInk.count >= 8 || recentInk.reduce(0, { $0 + $1.preview.pieces }) >= 32 {
            displayRecentInk()
            return
        }
        let task = DispatchWorkItem { [weak self] in self?.displayRecentInk() }
        retireInk = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: task)
    }

    private func displayRecentInk() {
        guard !recentInk.isEmpty else { return }
        retireInk?.cancel()
        retireInk = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var damage = CGRect.null
        for (preview, area) in recentInk {
            preview.remove()
            let combined = damage.union(area)
            // Merge nearby handwriting, but keep distant taps separate.
            if !damage.isNull && combined.width * combined.height >
                3 * (damage.width * damage.height + area.width * area.height) {
                setNeedsDisplay(damage)
                damage = area
            } else {
                damage = combined
            }
        }
        setNeedsDisplay(damage)
        recentInk.removeAll(keepingCapacity: true)
        CATransaction.commit()
    }

    private func updateGesture(to p: CGPoint, shift: Bool) {
        defer { lastPoint = p }
        if panning {
            scroll(by: p - lastPoint)
            return
        }
        guard let before else { return }
        let q = local(p)
        if !tracing.isEmpty {
            updateTrace(to: q)
        } else if let photoHandle, let index = selected.first, case .image(let photo) = before.items[index] {
            guard photo.locked != true else { return }
            let target = photo.edited(photoHandle, from: startPoint, to: q, cropping: cropping,
                                      snap: shift, page: sheet.isFreeDraw ? nil : sheet.size)
            if photoPreview == nil, let host = layer,
               let bitmap = lastTexture?.id == photo.id ? lastTexture?.bitmap : renderer.bitmap(for: photo) {
                photoPreview = PhotoPreview(sheet: before, index: index, photo: photo, image: bitmap, host: host)
                tiles.markDirty(active, in: photo.bounds)
                setNeedsDisplay(screenRect(photo.bounds).insetBy(dx: -40, dy: -40))
                photoToolsChanged()
            }
            if let photoPreview {
                photoPreview.update(target, frame: convertToLayer(screenRect(target.frame)),
                                    flipped: convertToLayer(CGPoint(x: 0,y: 1)).y > convertToLayer(CGPoint.zero).y)
            } else {
                let previous = sheet.items[index].bounds
                sheet.items[index] = .image(target)
                tiles.markDirty(active, in: previous)
                tiles.markDirty(active, in: target.bounds)
                setNeedsDisplay(screenRect(previous.union(target.bounds)).insetBy(dx: -40, dy: -40))
            }
        } else if moving || resizing {
            if selectionPreview == nil, selected.count >= 32, let host = layer {
                selectionPreview = SelectionPreview(sheet: before, ids: selected, renderer: renderer,
                                                    pixels: scale * host.contentsScale)
                if let preview = selectionPreview { tiles.markDirty(active, in: preview.original) }
                setNeedsDisplay(selectionFrame.insetBy(dx: -10, dy: -10))
            }
            if let preview = selectionPreview {
                preview.target = before.selectionTarget(preview.original, delta: q - startPoint, resize: resizing)
                positionPreview(preview)
            } else {
                let previous = selectionFrame
                let original = sheet.bounds(of: selected)
                sheet.transform(selected, from: before, delta: q - startPoint, resize: resizing)
                let destination = sheet.bounds(of: selected)
                if original != destination {
                    tiles.markDirty(active, in: original)
                    tiles.markDirty(active, in: destination)
                    setNeedsDisplay(previous.union(selectionFrame).insetBy(dx: -10, dy: -10))
                }
            }
        } else if tool == .eraser {
            erase(local(lastPoint), q)
        } else if tool == .shape {
            previewShape(to: q, constrained: shift)
        } else if tool == .marker && (straight || shift) {
            straight = true
            if let live { invalidateInk(live.bounds) }
            live = Mark(at: startPoint, width: width, color: color, highlight: true, nib: .flat)
            live?.append(abs(q.x-startPoint.x) >= abs(q.y-startPoint.y)
                         ? CGPoint(x: q.x, y: startPoint.y) : CGPoint(x: startPoint.x, y: q.y))
            if let live { invalidateInk(live.bounds) }
        } else {
            appendInk(at: q)
        }
        if let baseline = before.freeDrawBounds {
            if moving || resizing {
                expandFreeDraw(photoPreview?.target.bounds ?? selectionPreview?.target ?? sheet.bounds(of: selected), startingAt: baseline)
            } else if let live, tool != .shape {
                expandFreeDraw(live.bounds, startingAt: straight ? baseline : nil)
            }
        }
    }

    private func appendInk(at q: CGPoint, final: Bool = false) {
        guard let prev = live?.points.last, prev != q else { return }
        // Reject subpixel jitter. Keep the exact lift point of a moving nib
        // so the end of the line never trails the cursor.
        let distance = prev.distance(to: q) * scale
        // Small shifts while touching down should leave a dot, not a hook.
        // Once moving, retain fine direction changes in handwritten accents.
        let threshold: CGFloat = tabletContact ? (live?.points.count == 1 ? 0.7 : 0.25) : 0.45
        guard distance > threshold || (final && (live?.points.count ?? 0) > 1) else { return }
        live?.append(q)
        if let inkPreview {
            inkPreview.append(q)
            return
        }
        let previous = live?.points.dropLast(2).last ?? prev
        let pad = (live?.width ?? width) / 2
        let tail = CGRect(origin: q, size: .zero).union(CGRect(origin: prev, size: .zero))
            .union(CGRect(origin: previous, size: .zero))
        invalidateInk(tail.insetBy(dx: -pad, dy: -pad))
    }

    override func mouseDragged(with event: NSEvent) {
        guard !closing else { return }
        motionReceived?(event.timestamp)
        if handleControlErase(event) { return }
        guard rightDrag == nil else { return }
        if event.subtype == .tabletPoint, live != nil, tool != .shape {
            tabletContact = true
            // A driver may send a final drag at the first hover position.
            // A later mouseUp or proximity-out will seal the last real point.
            if event.pressure == 0 && !event.buttonMask.contains(.penTip) { return }
            let p = point(event)
            if p == lastPoint && tool != .marker { return }
            updateGesture(to: p, shift: event.modifierFlags.contains(.shift))
            return
        }
        updateGesture(to: point(event), shift: event.modifierFlags.contains(.shift))
    }

    override func flagsChanged(with event: NSEvent) {
        guard !closing else { return }
        if usesControlEraser(event) {
            let location = window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) } ?? point(event)
            beginControlErase(at: location)
            if controlErasing { return }
        } else if controlErasing {
            finishControlErase()
            return
        }
        guard before != nil, rightDrag == nil, !quickBox, !moving, !resizing else {
            super.flagsChanged(with: event)
            return
        }
        let shift = event.modifierFlags.contains(.shift)
        if tool == .shape {
            previewShape(to: local(lastPoint), constrained: shift)
        } else if tool == .marker && shift && !straight {
            updateGesture(to: lastPoint, shift: true)
        } else {
            super.flagsChanged(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        waitForLift = false
        guard !closing else { return }
        if handleControlErase(event) { return }
        guard rightDrag == nil else { return }
        // On lift the stylus may already be hovering toward the next letter.
        // Zero-pressure coordinates must never extend the committed line.
        if tabletContact, event.pressure == 0 {
            finishGesture(at: lastPoint)
            return
        }
        let p = point(event)
        if p != lastPoint { updateGesture(to: p, shift: event.modifierFlags.contains(.shift)) }
        panning = false
        finishGesture(at: p)
    }

    private func finishGesture(at p: CGPoint) {
        defer { if tabletContact { endTabletContact() } }
        guard let old = before else { return }
        if !tracing.isEmpty {
            let path = region
            let box = path.boundingBoxOfPath
            if tracing.count > 1 && box.width * scale > 2 && box.height * scale > 2 {
                let hits = sheet.selection(in: path)
                selected = quickBox && tool.selects && selectedPhoto?.locked != true ? priorSelection.union(hits) : hits
            } else if quickBox && startPoint.distance(to: local(p)) * scale <= 3 {
                if let hit = hitItem(at: startPoint, on: sheet) {
                    if sheet.items[hit].isLockedPhoto || selectedPhoto?.locked == true { selected = [hit] }
                    else { selected.formSymmetricDifference([hit]) }
                }
                else { selected = [] }
            }
            if tracePreview == nil && tracing.count > 1 { needsDisplay = true }
            clearTrace()
            before = nil
            return
        }
        if live != nil, tool != .shape, !straight { appendInk(at: local(p), final: true) }
        let finished = live
        if tool == .shape {
            removeShapePreview()
            if let finished { invalidateInk(finished.bounds) }
        }
        if let finished {
            expandFreeDraw(finished.bounds)
            sheet.items.append(.ink(finished))
            if let inkPreview { completePreview(inkPreview, stroke: finished) }
        }
        live = nil
        before = nil
        let transformed = (moving || resizing) && !selected.isEmpty
        if let preview = photoPreview, let index = selected.first {
            sheet.items[index] = .image(preview.target)
            photoPreview = nil
            tiles.markDirty(active, in: preview.target.bounds)
            setNeedsDisplay(screenRect(preview.target.bounds).insetBy(dx: -40, dy: -40))
            photoToolsChanged()
        } else if selectionPreview != nil {
            selectionPreview = nil
            sheet.transform(selected, from: old, delta: local(p) - startPoint, resize: resizing)
            // The original area already shows the unselected background.
            // Restore the selected items even when the drag returned home.
            tiles.markDirty(active, in: sheet.bounds(of: selected))
            setNeedsDisplay(selectionFrame.insetBy(dx: -10, dy: -10))
        } else if !transformed && tool.selects {
            needsDisplay = true
        }
        moving = false
        resizing = false
        photoHandle = nil
        let usedEraser = tool == .eraser && !transformed
        commit(old, stroke: finished, invalidated: usedEraser || transformed)
        if usedEraser { tool = penTool }
    }

    override func keyDown(with event: NSEvent) {
        guard !closing else { return }
        switch event.keyCode {
        case 116: pageStep(-1)
        case 121: pageStep(1)
        case 49:
            space = true
            window?.invalidateCursorRects(for: self)
        case 51, 117: deleteSelection()
        case 36, 76: if cropping { toggleCrop() }
        case 53:
            if dismissPalette() { return }
            if controlErasing {
                cancelGesture()
                tool = penTool
            } else if before != nil || rightDrag != nil { cancelGesture() }
            else if cropping { toggleCrop() }
            else { selected = [] }
        default:
            guard !event.isARepeat, let key = event.charactersIgnoringModifiers?.lowercased() else { return }
            if let number = Int(key), (1...InkPalette.limit).contains(number) {
                let index = number - 1
                let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
                if modifiers.isEmpty {
                    if tool.draws { shortcut(.color(index)) }
                    else if tool == .eraser, let mode = Eraser(rawValue: index) { shortcut(.eraser(mode)) }
                } else if modifiers == .option, tool.draws, tool.widths.indices.contains(index) {
                    shortcut(.width(index))
                }
            } else if let tool = Tool.allCases.first(where: { $0.shortcut == key }) {
                shortcut(.tool(tool))
            } else if key == "\t" {
                shortcut(.toggleControls)
            }
        }
    }
    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { space = false; window?.invalidateCursorRects(for: self) }
    }
}

extension Canvas {
    var selectedPhoto: Photo? {
        guard selected.count == 1, let index = selected.first, sheet.items.indices.contains(index),
              case .image(let photo) = sheet.items[index] else { return nil }
        return photo
    }

    var photoToolFrame: CGRect? {
        guard photoPreview == nil, let photo = selectedPhoto else { return nil }
        return screenRect(photo.bounds)
    }

    func toggleCrop() {
        guard before == nil, let photo = selectedPhoto, photo.locked != true else { return }
        cropping.toggle()
        needsDisplay = true
        photoToolsChanged()
    }

    func togglePhotoLock() {
        guard before == nil, var photo = selectedPhoto, let index = selected.first else { return }
        let old = sheet
        cropping = false
        photo.locked = photo.locked == true ? nil : true
        sheet.items[index] = .image(photo)
        needsDisplay = true
        commit(old, invalidated: true)
    }

    func reorderPhoto(front: Bool) {
        guard before == nil, let photo = selectedPhoto, photo.locked != true, let index = selected.first else { return }
        let destination = front ? sheet.items.count - 1 : 0
        guard index != destination else { return }
        let old = sheet
        sheet.items.remove(at: index)
        sheet.items.insert(.image(photo), at: destination)
        selected = [destination]
        tiles.markDirty(active, in: photo.bounds)
        commit(old, invalidated: true)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !closing, before == nil, sender.draggingSourceOperationMask.contains(.copy),
              sender.draggingPasteboard.availableType(from: PhotoInput.types) != nil else { return [] }
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let point = convert(sender.draggingLocation, from: nil)
        guard !closing, before == nil, let page = pageIndex(at: point),
              let input = PhotoInput.read(sender.draggingPasteboard) else { return false }
        activate(page)
        importImage(input, at: local(point))
        return true
    }

    func importImage(_ input: PhotoInput, at point: CGPoint? = nil) {
        let page = pageID
        photoQueue.async { [weak self] in
            let result = Result { try input.prepare() }
            DispatchQueue.main.async {
                self?.finishImport(result, on: page, at: point)
            }
        }
    }

    private func finishImport(_ result: Result<PreparedPhoto, Error>, on page: UUID, at point: CGPoint?) {
        guard !closing else { return }
        guard page == pageID else {
            imageNotice("Trang đã đổi, chưa chèn ảnh")
            return
        }
        // Never interrupt a pen contact or turn a drag into an image edit.
        if before != nil || rightDrag != nil || panning {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.finishImport(result, on: page, at: point)
            }
            return
        }
        do {
            let input = try result.get()
            shortcut(.tool(.select))
            insertImage(input, at: point)
            imageNotice("Đã thêm ảnh")
        } catch { imageError(error) }
    }
}
