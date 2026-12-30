import AppKit

final class Renderer {
    var source: CGPDFDocument?
    private let images = NSCache<NSUUID, CGImage>()

    init() {
        images.countLimit = 32
        images.totalCostLimit = 64 * 1024 * 1024
    }

    func remember(_ bitmap: CGImage, for id: UUID) {
        images.setObject(bitmap, forKey: id as NSUUID, cost: bitmap.bytesPerRow * bitmap.height)
    }

    func bitmap(for photo: Photo) -> CGImage? {
        let key = photo.id as NSUUID
        if let cached = images.object(forKey: key) { return cached }
        guard let bitmap = PhotoInput.decode(photo.data) else { return nil }
        remember(bitmap, for: photo.id)
        return bitmap
    }

    func draw(_ sheet: Sheet, in ctx: CGContext, scale: CGFloat, area: CGRect, exporting: Bool = false) {
        // FREEDRAW paints complete tiles, including the portion just beyond
        // the current sheet. Crossing an edge only removes the screen tint.
        let page = sheet.isFreeDraw ? area : sheet.pageBounds
        ctx.saveGState()
        ctx.clip(to: page)
        let base = NSColor(rgb: sheet.paperRGB)
        ctx.setFillColor(base.cgColor)
        ctx.fill(page)
        if let background = sheet.background, let original = source?.page(at: background.number) {
            ctx.saveGState()
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fill(page)
            ctx.translateBy(x: 0, y: page.height)
            ctx.scaleBy(x: 1, y: -1)
            // Core Graphics centers small PDFs instead of enlarging them.
            // Resolve rotation and crop in PDF points, then scale to page units.
            let native = CGRect(origin: .zero, size: background.size)
            ctx.scaleBy(x: page.width / native.width, y: page.height / native.height)
            ctx.concatenate(original.getDrawingTransform(.cropBox, rect: native, rotate: 0, preserveAspectRatio: true))
            ctx.drawPDFPage(original)
            ctx.restoreGState()
        } else if sheet.paper != .blank {
            ctx.setStrokeColor(sheet.ruleColor.cgColor)
            // Explicit widths have a physical size. Retain adaptive hairlines for old pages.
            let width = sheet.ruling.thicknessMM.map { min(1, max(0.05, $0)) * 4 }
            let thickness = width ?? max(0.75, 0.8 / scale)
            ctx.setLineWidth(thickness)
            let fringe = sheet.isFreeDraw ? thickness / 2 : 0
            let step = sheet.ruling.step
            // Keep the grid anchored to the initial rectangle at every zoom.
            let center = sheet.isFreeDraw ? Sheet.freeDrawUnit.width / 2 : page.midX
            func first(_ edge: CGFloat, _ anchor: CGFloat) -> CGFloat {
                anchor + ceil((edge - anchor) / step) * step
            }
            if !sheet.isFreeDraw || step * scale >= 3 {
                for y in stride(from: first(page.minY - fringe, step / 2), through: page.maxY + fringe, by: step) {
                    ctx.move(to: CGPoint(x: page.minX, y: y))
                    ctx.addLine(to: CGPoint(x: page.maxX, y: y))
                }
                if sheet.paper == .grid {
                    for x in stride(from: first(page.minX - fringe, center), through: page.maxX + fringe, by: step) {
                        ctx.move(to: CGPoint(x: x, y: page.minY))
                        ctx.addLine(to: CGPoint(x: x, y: page.maxY))
                    }
                }
            }
            ctx.strokePath()
        }

        drawItems(sheet.items, in: ctx, area: area, exporting: exporting)
        ctx.restoreGState()
    }

    func drawItems(_ items: [Item], in ctx: CGContext, area: CGRect, exporting: Bool = false) {
        for item in items where area.intersects(item.bounds) {
            switch item {
            case .image(let photo):
                let bitmap = exporting ? PhotoInput.decode(photo.data, fullSize: true) : bitmap(for: photo)
                if let bitmap { photo.draw(bitmap, in: ctx, exporting: exporting) }
            case .ink(let stroke): draw(stroke, in: ctx)
            }
        }
    }

    func draw(_ s: Mark, in ctx: CGContext, liveArea: CGRect? = nil) {
        guard let start = s.points.first else { return }
        ctx.saveGState()
        let color = CGColor(srgbRed: CGFloat(s.color >> 16 & 255) / 255,
                            green: CGFloat(s.color >> 8 & 255) / 255,
                            blue: CGFloat(s.color & 255) / 255, alpha: s.highlight ? 0.38 : 1)
        if s.highlight { ctx.setBlendMode(.multiply) }
        // A slanted elliptical nib gives broad downstrokes and fine upstrokes.
        // Inverse-map the centerline so nib shape never changes its position.
        let nib: CGAffineTransform = s.nib == .fountain
            ? Mark.Nib.fountainTransform
            : .identity
        let inverse = nib.inverted()
        ctx.translateBy(x: start.x, y: start.y)
        ctx.concatenate(nib)
        func local(_ p: CGPoint) -> CGPoint { (p - start).applying(inverse) }
        if s.points.count == 1 {
            ctx.setFillColor(color)
            let tip = CGRect(origin: .zero, size: .zero).insetBy(dx: -s.width/2, dy: -s.width/2)
            if s.nib == .flat { ctx.fill(tip) } else { ctx.fillEllipse(in: tip) }
        } else {
            ctx.setStrokeColor(color)
            ctx.setLineWidth(s.width)
            if let dash = s.dash {
                ctx.setLineDash(phase: s.dashPhase ?? 0, lengths: dash.lengths(width: s.width))
            }
            ctx.setLineCap(s.nib == .flat ? .butt : .round)
            ctx.setLineJoin(.round)
            ctx.move(to: .zero)
            if s.linear == true {
                for p in s.points.dropFirst() { ctx.addLine(to: local(p)) }
            } else if let area = liveArea, s.points.count > 64 {
                // A quadratic stays inside the hull of its three points. Skip
                // off-clip runs, retaining crossings and a single alpha blend.
                var a = start
                var connected = true
                let x0 = area.minX, x1 = area.maxX, y0 = area.minY, y1 = area.maxY
                for i in 1..<(s.points.count - 1) {
                    let p = s.points[i], b = (p + s.points[i+1]) * 0.5
                    if max(a.x, p.x, b.x) < x0 || min(a.x, p.x, b.x) > x1 ||
                       max(a.y, p.y, b.y) < y0 || min(a.y, p.y, b.y) > y1 {
                        connected = false
                    } else {
                        if !connected { ctx.move(to: local(a)) }
                        ctx.addQuadCurve(to: local(b), control: local(p))
                        connected = true
                    }
                    a = b
                }
                if !connected { ctx.move(to: local(a)) }
                ctx.addLine(to: local(s.points.last!))
            } else {
                for i in 1..<(s.points.count - 1) {
                    let p = s.points[i], q = s.points[i + 1]
                    ctx.addQuadCurve(to: local((p + q) * 0.5), control: local(p))
                }
                ctx.addLine(to: local(s.points.last!))
            }
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    // Produce real pixels on the thumbnail queue. A lazy NSImage drawing
    // handler would replay the whole page on the main thread during scroll.
    func thumbnail(_ sheet: Sheet, in pixels: CGSize) -> CGImage? {
        let size = sheet.size
        let scale = min(pixels.width / size.width, pixels.height / size.height)
        guard scale.isFinite, scale > 0 else { return nil }
        let w = Int(ceil(size.width * scale)), h = Int(ceil(size.height * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: -sheet.pageBounds.minX, y: -sheet.pageBounds.minY)
        draw(sheet, in: ctx, scale: sheet.isFreeDraw ? scale : max(0.4, scale), area: sheet.pageBounds)
        return ctx.makeImage()
    }

    func export(_ sheet: Sheet, to url: URL) throws {
        try export([sheet], to: url)
    }

    func export(_ sheets: [Sheet], to url: URL) throws {
        guard !sheets.isEmpty else { throw DocumentError.exportFailed }
        let bytes = NSMutableData()
        guard let consumer = CGDataConsumer(data: bytes), let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else {
            throw DocumentError.exportFailed
        }
        for sheet in sheets {
            if let background = sheet.background, source?.page(at: background.number) == nil {
                throw DocumentError.missingSource
            }
            var box = CGRect(origin: .zero, size: sheet.pdfSize)
            let data = Data(bytes: &box, count: MemoryLayout<CGRect>.size)
            ctx.beginPDFPage([kCGPDFContextMediaBox: data] as CFDictionary)
            let scale = box.width / sheet.size.width
            ctx.translateBy(x: 0, y: box.height)
            ctx.scaleBy(x: scale, y: -scale)
            ctx.translateBy(x: -sheet.pageBounds.minX, y: -sheet.pageBounds.minY)
            draw(sheet, in: ctx, scale: 1, area: sheet.pageBounds, exporting: true)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        guard let data = CGDataProvider(data: bytes), CGPDFDocument(data)?.numberOfPages == sheets.count else {
            throw DocumentError.exportFailed
        }
        try (bytes as Data).write(to: url, options: .atomic)
    }
}

// Screen only. Store committed content in page coordinates so scrolling reuses
// pixels. Selection handles, eraser and the live pen stay outside the cache.
final class PageTiles {
    // Keep the bitmap's page transform. Appending an ink stroke then costs
    // one path, even over a complex PDF. Edits repair the affected pixels.
    private final class Tile {
        let bitmap: CGContext
        private var snapshot: CGImage?
        private(set) var pdf: CGImage?
        var dirty = CGRect.null
        init(_ bitmap: CGContext) { self.bitmap = bitmap }
        func image() -> CGImage? {
            if snapshot == nil { snapshot = bitmap.makeImage() }
            return snapshot
        }
        func append(_ stroke: Mark, renderer: Renderer) {
            snapshot = nil
            if stroke.points.count > 64 {
                let pad = stroke.width/2 + 3/abs(bitmap.ctm.a)
                renderer.draw(stroke, in: bitmap, liveArea: bitmap.boundingBoxOfClipPath.insetBy(dx: -pad, dy: -pad))
            } else {
                renderer.draw(stroke, in: bitmap)
            }
        }

        // Store just this tile, not a crop retaining the entire PDF raster.
        func installPDF(_ image: CGImage, at origin: CGPoint) {
            copyPixels(image, at: origin)
            pdf = bitmap.makeImage()
        }

        private func copyPixels(_ image: CGImage, at origin: CGPoint) {
            bitmap.saveGState()
            bitmap.concatenate(bitmap.ctm.inverted())
            bitmap.setBlendMode(.copy)
            bitmap.interpolationQuality = .none
            bitmap.draw(image, in: CGRect(origin: origin, size: CGSize(width: image.width, height: image.height)))
            bitmap.restoreGState()
        }

        func repair(_ sheet: Sheet, renderer: Renderer, scale: CGFloat, pixels: CGFloat) {
            guard !dirty.isNull else { return }
            // Align the clip with pixel edges, including the antialiased fringe.
            // Repaint the paper and all remaining objects within that clip once.
            let padded = dirty.insetBy(dx: -2/pixels, dy: -2/pixels)
            dirty = .null
            let device = bitmap.convertToDeviceSpace(padded).integral
            let area = bitmap.convertToUserSpace(device).intersection(bitmap.boundingBoxOfClipPath)
            guard !area.isEmpty else { return }
            snapshot = nil
            bitmap.saveGState()
            bitmap.clip(to: area)
            let paddedArea = area.insetBy(dx: -1/pixels, dy: -1/pixels)
            if let pdf {
                copyPixels(pdf, at: .zero)
                bitmap.clip(to: sheet.pageBounds)
                renderer.drawItems(sheet.items, in: bitmap, area: paddedArea)
            } else {
                renderer.draw(sheet, in: bitmap, scale: scale, area: paddedArea)
            }
            bitmap.restoreGState()
        }
    }
    private let cache: NSCache<NSString, Tile>
    // Fit and Fill share one memory budget. Keep the preceding resolution
    // addressable, and retire its keys when switching to a third resolution.
    private struct Level {
        let pixels: CGFloat
        let scale: CGFloat
        let id: UInt64
        let edge: Int
        func key(_ page: Int, _ x: Int, _ y: Int) -> NSString {
            "\(id):\(page):\(x):\(y)" as NSString
        }
    }
    private var current = Level(pixels: 0, scale: 0, id: 0, edge: 512)
    private var previous: Level?
    private var generation: UInt64 = 0
    private let space = CGColorSpace(name: CGColorSpace.sRGB)!

    private let inkOnly: Bool
    init(inkOnly: Bool = false, budgetMB: Int = 80) {
        self.inkOnly = inkOnly
        cache = NSCache<NSString, Tile>()
        cache.totalCostLimit = budgetMB * 1024 * 1024
    }

    private init(shared: NSCache<NSString, Tile>, generation: UInt64) {
        cache = shared
        inkOnly = false
        self.generation = generation
    }

    // Reserve one generation on the UI thread. A worker owns its own level
    // state, contexts and renderer, sharing only the thread-safe cache.
    func preparation(for id: UUID?) -> PageTiles? {
        if let id, parked[id] != nil { return nil }
        let worker = PageTiles(shared: cache, generation: generation)
        generation &+= 1
        return worker
    }

    func install(_ worker: PageTiles, for id: UUID) {
        if worker.current.pixels > 0 { parked[id] = (worker.current, nil) }
    }

    // Each resolution already has a unique generation key. Retain only
    // the keys of recent documents, sharing the same bounded bitmap cache.
    private var parked: [UUID: (Level, Level?)] = [:]
    func switchBook(from old: UUID?, to new: UUID) {
        if let old, current.pixels > 0 {
            if parked.count >= 6, let victim = parked.keys.first(where: { $0 != new }) {
                parked.removeValue(forKey: victim)
            }
            parked[old] = (current, previous)
        }
        if let levels = parked.removeValue(forKey: new) {
            (current, previous) = levels
        } else {
            current = Level(pixels: 0, scale: 0, id: 0, edge: 512)
            previous = nil
        }
    }

    func reset() {
        cache.removeAllObjects()
        parked.removeAll()
        previous = nil
    }

    func append(_ stroke: Mark, page: Int, renderer: Renderer) {
        let longStroke = stroke.points.count >= 128
        var targets = [Tile]()
        visit(current, page, in: stroke.bounds) { id in
            guard let tile = cache.object(forKey: id) else { return }
            if longStroke { targets.append(tile) }
            else { tile.append(stroke, renderer: renderer) }
        }
        // A long gesture can touch an entire screen. Each cached tile owns
        // its bitmap. Complete the writes before the next input or paint.
        if targets.count > 1 {
            DispatchQueue.concurrentPerform(iterations: targets.count) { [targets] i in
                targets[i].append(stroke, renderer: renderer)
            }
        } else {
            targets.first?.append(stroke, renderer: renderer)
        }
        if let previous {
            visit(previous, page, in: stroke.bounds) { id in
                if let tile = cache.object(forKey: id) { tile.dirty = tile.dirty.union(stroke.bounds) }
            }
        }
    }

    // Coalesce edits until the next frame. Both resolutions must see them.
    func markDirty(_ page: Int, in rect: CGRect) {
        func mark(_ id: NSString) {
            if let tile = cache.object(forKey: id) { tile.dirty = tile.dirty.union(rect) }
        }
        visit(current, page, in: rect, mark)
        if let previous { visit(previous, page, in: rect, mark) }
    }

    private func visit(_ level: Level, _ page: Int, in rect: CGRect, _ action: (NSString) -> Void) {
        let resolution = level.pixels
        guard resolution > 0, !rect.isNull else { return }
        let padded = rect.insetBy(dx: -2 / resolution, dy: -2 / resolution)
        let unit = CGFloat(level.edge) / resolution
        guard padded.width < 100 * unit, padded.height < 100 * unit,
              abs(padded.minX) < 1e10, abs(padded.minY) < 1e10 else { reset(); return }
        for y in Int(floor(padded.minY / unit))...Int(floor(padded.maxY / unit)) {
            for x in Int(floor(padded.minX / unit))...Int(floor(padded.maxX / unit)) {
                action(level.key(page, x, y))
            }
        }
    }

    private struct Job {
        let id: NSString
        let x, y: Int
        let area: CGRect
        let tile: Tile
    }

    // Rasterize a visible patch in one PDF traversal. Limit temporary storage
    // to 32 MiB per batch even for high-DPI screens or very large pages.
    private func preparePDF(_ sheet: Sheet, renderer: Renderer, jobs: ArraySlice<Job>) {
        guard let first = jobs.first else { return }
        let edge = current.edge
        var left = first.x, top = first.y, right = left + 1, bottom = top + 1
        for job in jobs.dropFirst() {
            left = min(left, job.x)
            top = min(top, job.y)
            right = max(right, job.x + 1)
            bottom = max(bottom, job.y + 1)
        }
        let w = (right - left) * edge, h = (bottom - top) * edge
        if w * h > 8 * 1024 * 1024, jobs.count > 1 {
            preparePDF(sheet, renderer: renderer, jobs: jobs.prefix(jobs.count / 2))
            preparePDF(sheet, renderer: renderer, jobs: jobs.dropFirst(jobs.count / 2))
            return
        }
        guard let patch = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        patch.translateBy(x: -CGFloat(left * edge), y: CGFloat(bottom * edge))
        patch.scaleBy(x: current.pixels, y: -current.pixels)
        var paper = sheet
        paper.items = []
        renderer.draw(paper, in: patch, scale: current.scale, area: patch.boundingBoxOfClipPath)
        guard let image = patch.makeImage() else { return }
        for job in jobs {
            let origin = CGPoint(x: (left - job.x) * edge, y: (job.y + 1 - bottom) * edge)
            job.tile.installPDF(image, at: origin)
        }
    }

    func paint(_ sheet: Sheet, page: Int, renderer: Renderer, in ctx: CGContext, scale: CGFloat, area: CGRect, preview: Bool = false) {
        render(sheet, page: page, renderer: renderer, in: ctx, scale: scale, area: area,
               preview: preview, target: abs(ctx.ctm.a))
    }

    // Prepare only the initial viewport. No window or AppKit drawing context
    // is touched here; the normal paint path consumes these same tiles.
    func prepare(_ sheet: Sheet, page: Int, renderer: Renderer, scale: CGFloat,
                 area: CGRect, backing: CGFloat) {
        render(sheet, page: page, renderer: renderer, in: nil, scale: scale, area: area,
               preview: false, target: scale * backing)
    }

    private func render(_ sheet: Sheet, page: Int, renderer: Renderer, in ctx: CGContext?,
                        scale: CGFloat, area: CGRect, preview: Bool, target: CGFloat) {
        guard target > 0, !area.isEmpty else { return }
        let canReuse = preview && target >= 0.65 * current.pixels && target <= 1.8 * current.pixels
        if !canReuse && (scale != current.scale || target != current.pixels) {
            let old = current
            if let previous, previous.pixels == target && previous.scale == scale {
                current = previous
            } else {
                generation &+= 1
                // A dense page at Fit can land in just two 512px tiles.
                // Smaller tiles distribute that work across more cores.
                let dense = sheet.items.count >= 1000 && (inkOnly || sheet.background == nil)
                let edge = dense ? (target < 1 ? 192 : 384) : 512
                current = Level(pixels: target, scale: scale, id: generation, edge: edge)
            }
            previous = old.pixels > 0 ? old : nil
        }
        let pixels = current.pixels, edge = current.edge
        let unit = CGFloat(edge) / pixels
        let visible = sheet.isFreeDraw ? area : area.intersection(sheet.pageBounds)
        guard !visible.isEmpty else { return }
        ctx?.saveGState()
        defer { ctx?.restoreGState() }
        ctx?.interpolationQuality = .none
        ctx?.setShouldAntialias(false)
        var visibleTiles: [(rect: CGRect, tile: Tile)] = []
        var missing: [Job] = []
        var repairs: [Tile] = []
        for y in Int(floor(visible.minY / unit))..<Int(ceil(visible.maxY / unit)) {
            for x in Int(floor(visible.minX / unit))..<Int(ceil(visible.maxX / unit)) {
                let rect = CGRect(x: CGFloat(x)*unit, y: CGFloat(y)*unit, width: unit, height: unit)
                let id = current.key(page, x, y)
                if let tile = cache.object(forKey: id) {
                    if !tile.dirty.isNull { repairs.append(tile) }
                    visibleTiles.append((rect, tile))
                } else {
                    guard let bitmap = CGContext(data: nil, width: edge, height: edge, bitsPerComponent: 8,
                                                 bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                    else {
                        guard let ctx else { return }
                        ctx.setShouldAntialias(true)
                        if inkOnly { renderer.drawItems(sheet.items, in: ctx, area: visible) }
                        else { renderer.draw(sheet, in: ctx, scale: scale, area: visible) }
                        return
                    }
                    bitmap.translateBy(x: -CGFloat(x * edge), y: CGFloat((y+1) * edge))
                    bitmap.scaleBy(x: pixels, y: -pixels)
                    let tile = Tile(bitmap)
                    missing.append(Job(id: id, x: x, y: y, area: rect.insetBy(dx: -1/pixels, dy: -1/pixels), tile: tile))
                    visibleTiles.append((rect, tile))
                }
            }
        }
        if sheet.background != nil && !inkOnly {
            preparePDF(sheet, renderer: renderer, jobs: missing[...])
        }
        // Each job owns its destination. Warm visible, immutable CGImages
        // once before dispatch so neighboring tiles never race to decode.
        let levelScale = current.scale
        let count = missing.count + repairs.count
        func render(_ i: Int) {
            if i < repairs.count {
                repairs[i].repair(sheet, renderer: renderer, scale: levelScale, pixels: pixels)
                return
            }
            let job = missing[i - repairs.count]
            if inkOnly || job.tile.pdf != nil {
                let bitmap = job.tile.bitmap
                bitmap.saveGState()
                bitmap.clip(to: sheet.pageBounds)
                renderer.drawItems(sheet.items, in: bitmap, area: job.area)
                bitmap.restoreGState()
            } else {
                renderer.draw(sheet, in: job.tile.bitmap, scale: levelScale, area: job.area)
            }
        }
        if count > 1, sheet.items.count >= 128, inkOnly || sheet.background == nil {
            for case .image(let photo) in sheet.items where visible.intersects(photo.bounds) {
                _ = renderer.bitmap(for: photo)
            }
            DispatchQueue.concurrentPerform(iterations: count, execute: render)
        } else {
            for i in 0..<count { render(i) }
        }
        for job in missing {
            let bitmap = job.tile.bitmap
            let bytes = bitmap.bytesPerRow * bitmap.height
            cache.setObject(job.tile, forKey: job.id, cost: job.tile.pdf == nil ? bytes : 2 * bytes)
        }
        guard let ctx else {
            for (_, tile) in visibleTiles { _ = tile.image() }
            return
        }
        for (rect, tile) in visibleTiles {
            guard let image = tile.image() else {
                ctx.saveGState()
                ctx.clip(to: rect)
                ctx.setShouldAntialias(true)
                if inkOnly { renderer.drawItems(sheet.items, in: ctx, area: rect) }
                else { renderer.draw(sheet, in: ctx, scale: scale, area: rect) }
                ctx.restoreGState()
                continue
            }
            ctx.saveGState()
            ctx.translateBy(x: rect.minX, y: rect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
            ctx.restoreGState()
        }
    }
}
