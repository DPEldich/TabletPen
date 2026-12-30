import AppKit
import ImageIO
import UniformTypeIdentifiers

extension Item {
    var isLockedPhoto: Bool {
        if case .image(let photo) = self { return photo.locked == true }
        return false
    }
}

enum PhotoHandle: Equatable {
    case move, rotate, edge(Int, Int)

    static let edges: [PhotoHandle] = [
        .edge(-1,-1), .edge(1,-1), .edge(1,1), .edge(-1,1),
        .edge(0,-1), .edge(1,0), .edge(0,1), .edge(-1,0)
    ]

    func position(in rect: CGRect) -> CGPoint {
        switch self {
        case .rotate: return CGPoint(x: rect.midX, y: rect.minY - 26)
        case .move: return CGPoint(x: rect.midX, y: rect.midY)
        case .edge(let x, let y):
            return CGPoint(x: rect.midX + CGFloat(x)*rect.width/2, y: rect.midY + CGFloat(y)*rect.height/2)
        }
    }
}

extension Photo {
    static let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
    var visible: CGRect { crop ?? Self.unit }
    var angle: CGFloat { rotation ?? 0 }
    var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
    var bounds: CGRect {
        guard angle != 0 else { return frame }
        return CGRect(x: -frame.width/2, y: -frame.height/2, width: frame.width, height: frame.height)
            .applying(CGAffineTransform(rotationAngle: angle)).offsetBy(dx: center.x, dy: center.y)
    }

    func unrotate(_ point: CGPoint) -> CGPoint {
        guard angle != 0 else { return point }
        return center + (point - center).applying(CGAffineTransform(rotationAngle: -angle))
    }

    func handle(at p: CGPoint, scale: CGFloat, cropping: Bool) -> PhotoHandle? {
        let point = (unrotate(p) - frame.origin) * scale
        let rect = CGRect(x: 0, y: 0, width: frame.width*scale, height: frame.height*scale)
        if locked != true {
            if !cropping, PhotoHandle.rotate.position(in: rect).distance(to: point) <= 12 { return .rotate }
            var best: PhotoHandle?
            var nearest: CGFloat = 10
            for handle in PhotoHandle.edges {
                let d = handle.position(in: rect).distance(to: point)
                if d < nearest { best = handle; nearest = d }
            }
            if let best { return best }
        }
        return rect.contains(point) ? .move : nil
    }

    // Compute from the original placement at every sample. This keeps the
    // opposite corner fixed and avoids cumulative drift when reversing a drag.
    func edited(_ handle: PhotoHandle, from start: CGPoint, to end: CGPoint, cropping: Bool,
                snap: Bool, page: CGSize?) -> Photo {
        guard locked != true, start != end else { return self }
        var result = self
        switch handle {
        case .move:
            let delta = end - start
            result.frame = frame.offsetBy(dx: delta.x, dy: delta.y)
        case .rotate:
            let a = start - center, b = end - center
            var value = angle + atan2(b.y,b.x) - atan2(a.y,a.x)
            if snap { value = (value / (.pi/12)).rounded() * (.pi/12) }
            result.rotation = value.remainder(dividingBy: 2 * .pi)
        case .edge(let x, let y):
            let delta = unrotate(end) - unrotate(start)
            let w = frame.width, h = frame.height
            let dx = CGFloat(x), dy = CGFloat(y)
            var width = w, height = h
            if cropping {
                let fullWidth = w / visible.width, fullHeight = h / visible.height
                let maxW = (x < 0 ? visible.maxX : 1 - visible.minX) * fullWidth
                let maxH = (y < 0 ? visible.maxY : 1 - visible.minY) * fullHeight
                width = min(maxW, max(min(w,4), w + dx*delta.x))
                height = min(maxH, max(min(h,4), h + dy*delta.y))
                let left = x < 0 ? visible.maxX - width/fullWidth : visible.minX
                let top = y < 0 ? visible.maxY - height/fullHeight : visible.minY
                result.crop = CGRect(x: left, y: top, width: width/fullWidth, height: height/fullHeight)
                    .intersection(Self.unit)
            } else {
                let vector = CGPoint(x: dx*w, y: dy*h)
                let projection = (delta.x*vector.x + delta.y*vector.y) / (vector.x*vector.x + vector.y*vector.y)
                let ratio = max(min(1, 4/max(w,h)), 1 + projection)
                width *= ratio
                height *= ratio
            }
            let shift = CGPoint(x: dx*(width-w)/2, y: dy*(height-h)/2)
            let pivot = center + shift.applying(CGAffineTransform(rotationAngle: angle))
            result.frame = CGRect(x: pivot.x-width/2, y: pivot.y-height/2, width: width, height: height)
        }
        if let page {
            let box = result.bounds
            let ratio = min(1, page.width/box.width, page.height/box.height)
            let w = result.frame.width*ratio, h = result.frame.height*ratio
            let x = min(page.width-box.width*ratio/2, max(box.width*ratio/2, box.midX))
            let y = min(page.height-box.height*ratio/2, max(box.height*ratio/2, box.midY))
            result.frame = CGRect(x: x-w/2, y: y-h/2, width: w, height: h)
        }
        return result
    }

    func draw(_ bitmap: CGImage, in ctx: CGContext, exporting: Bool = false) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)
        ctx.translateBy(x: -frame.width/2, y: -frame.height/2)
        let rect = CGRect(origin: .zero, size: frame.size)
        if exporting, let crop {
            // A clip alone would embed the entire original in the PDF.
            let area = crop.applying(CGAffineTransform(scaleX: CGFloat(bitmap.width), y: CGFloat(bitmap.height)))
            guard let cut = bitmap.cropping(to: area) else { return }
            ctx.translateBy(x: 0, y: rect.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(cut, in: rect)
            return
        }
        if crop != nil { ctx.clip(to: rect) }
        let w = frame.width/visible.width, h = frame.height/visible.height
        ctx.translateBy(x: -visible.minX*w, y: (1-visible.minY)*h)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(bitmap, in: CGRect(x: 0, y: 0, width: w, height: h))
    }

    func drawHandles(in ctx: CGContext, frame rect: CGRect, cropping: Bool) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.rotate(by: angle)
        ctx.translateBy(x: -rect.midX, y: -rect.midY)
        let tint = NSColor(rgb: 0x1178EE)
        ctx.setLineDash(phase: 0, lengths: [])
        ctx.setStrokeColor(tint.cgColor)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.stroke(rect)
        guard locked != true else { return }
        if cropping {
            ctx.saveGState()
            ctx.setLineWidth(1)
            ctx.setStrokeColor(tint.withAlphaComponent(0.65).cgColor)
            for i in 1...2 {
                let x = rect.minX + CGFloat(i)*rect.width/3, y = rect.minY + CGFloat(i)*rect.height/3
                ctx.move(to: CGPoint(x: x, y: rect.minY))
                ctx.addLine(to: CGPoint(x: x, y: rect.maxY))
                ctx.move(to: CGPoint(x: rect.minX, y: y))
                ctx.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
            ctx.strokePath()
            ctx.restoreGState()
        } else {
            let p = PhotoHandle.rotate.position(in: rect)
            ctx.move(to: p)
            ctx.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
            ctx.strokePath()
            ctx.addEllipse(in: CGRect(x: p.x-9, y: p.y-9, width: 18, height: 18))
            ctx.drawPath(using: .fillStroke)
            ctx.addArc(center: p, radius: 4, startAngle: 0, endAngle: 1.5 * .pi, clockwise: false)
            ctx.addLine(to: p + CGPoint(x: -2, y: -6))
            ctx.move(to: p + CGPoint(x: 0, y: -4))
            ctx.addLine(to: p + CGPoint(x: -2, y: -2))
            ctx.strokePath()
        }
        for handle in PhotoHandle.edges {
            let p = handle.position(in: rect)
            let knob = CGRect(x: p.x-5, y: p.y-5, width: 10, height: 10)
            if cropping { ctx.addRect(knob) } else { ctx.addEllipse(in: knob) }
            ctx.drawPath(using: .fillStroke)
        }
    }
}

struct PreparedPhoto {
    let data: Data
    let bitmap: CGImage
    let preview: CGImage?

    init(data: Data, bitmap: CGImage) {
        self.data = data
        self.bitmap = bitmap
        // Uploading a multi-megapixel texture at first contact can consume a
        // frame. Prepare a smaller interaction surface on the import queue.
        let factor = 1440 / CGFloat(max(bitmap.width, bitmap.height))
        if factor < 0.8, let ctx = CGContext(data: nil, width: max(1, Int(CGFloat(bitmap.width)*factor)),
            height: max(1, Int(CGFloat(bitmap.height)*factor)), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            ctx.interpolationQuality = .medium
            ctx.draw(bitmap, in: CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
            preview = ctx.makeImage()
        } else {
            preview = nil
        }
    }
}

enum PhotoInput {
    case file(URL), bytes(Data)

    static let types: [NSPasteboard.PasteboardType] = [.png, .tiff, .init(UTType.jpeg.identifier),
                                                        .init(UTType.heic.identifier), .fileURL]
    static func read(_ board: NSPasteboard) -> PhotoInput? {
        if let value = board.string(forType: .fileURL), let url = URL(string: value), url.isFileURL,
           UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true { return .file(url) }
        guard let type = board.availableType(from: types), type != .fileURL,
              let data = board.data(forType: type) else { return nil }
        return .bytes(data)
    }

    func prepare() throws -> PreparedPhoto {
        let data: Data
        switch self {
        case .bytes(let bytes): data = bytes
        case .file(let url): data = try Data(contentsOf: url)
        }
        guard let image = Self.decode(data) else { throw CocoaError(.fileReadCorruptFile) }
        return PreparedPhoto(data: data, bitmap: image)
    }

    // ImageIO decodes and orients once on the import queue. Bound the
    // working texture, retaining the original bytes for export and cropping.
    static func decode(_ data: Data, fullSize: Bool = false) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int, min(w,h) > 0 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: fullSize ? max(w,h) : min(3072, max(w,h))
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

// Supply a flattened PNG only if another application actually requests it.
// TabletPen uses the editable clipping and never pays for a second encode.
final class PhotoClipboard: NSObject, NSPasteboardItemDataProvider {
    private let photo: Photo
    init(_ photo: Photo) { self.photo = photo }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem,
                    provideDataForType type: NSPasteboard.PasteboardType) {
        guard type == .png else { return }
        if photo.crop == nil, photo.angle == 0, photo.data.starts(with: [137,80,78,71,13,10,26,10]) {
            item.setData(photo.data, forType: .png)
            return
        }
        guard let image = PhotoInput.decode(photo.data, fullSize: true) else { return }
        let box = photo.bounds
        let scale = min(CGFloat(image.width)*photo.visible.width/photo.frame.width,
                        CGFloat(image.height)*photo.visible.height/photo.frame.height,
                        8192/max(box.width, box.height))
        guard scale.isFinite, scale > 0,
              let ctx = CGContext(data: nil, width: Int(ceil(box.width*scale)), height: Int(ceil(box.height*scale)),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.translateBy(x: 0, y: CGFloat(ctx.height))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: -box.minX, y: -box.minY)
        photo.draw(image, in: ctx)
        let bytes = NSMutableData()
        guard let bitmap = ctx.makeImage(),
              let encoder = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(encoder, bitmap, nil)
        if CGImageDestinationFinalize(encoder) { item.setData(bytes as Data, forType: .png) }
    }
}

// While dragging, the page tiles exclude the active image. The compositor
// repositions the same texture without decoding, resampling or saving it.
final class PhotoPreview {
    let base: Sheet
    let layer = CALayer()
    var target: Photo

    init(sheet: Sheet, index: Int, photo: Photo, image: CGImage, host: CALayer) {
        var background = sheet
        background.items.remove(at: index)
        base = background
        target = photo
        layer.contents = image
        layer.borderColor = NSColor(rgb: 0x1178EE).cgColor
        layer.borderWidth = 1.5
        layer.minificationFilter = .trilinear
        host.addSublayer(layer)
    }

    func update(_ photo: Photo, frame: CGRect, flipped: Bool) {
        target = photo
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.position = CGPoint(x: frame.midX, y: frame.midY)
        layer.bounds = CGRect(origin: .zero, size: frame.size)
        layer.contentsRect = photo.visible
        layer.setAffineTransform(CGAffineTransform(rotationAngle: flipped ? photo.angle : -photo.angle))
        CATransaction.commit()
    }

    deinit { layer.removeFromSuperlayer() }
}
