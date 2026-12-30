import AppKit

struct Clipping: Codable {
    static let type = NSPasteboard.PasteboardType("local.tabletpen.selection.v1")
    var origin: UUID
    var items: [Item]

    func write(to board: NSPasteboard) -> Bool {
        guard !items.isEmpty, let data = try? JSONEncoder().encode(self) else { return false }
        board.clearContents()
        let item = NSPasteboardItem()
        item.setData(data, forType: Self.type)
        if items.count == 1, case .image(let photo) = items[0] {
            item.setDataProvider(PhotoClipboard(photo), forTypes: [.png])
        }
        return board.writeObjects([item])
    }

    static func read(from board: NSPasteboard) -> Clipping? {
        guard let data = board.data(forType: type),
              let clip = try? JSONDecoder().decode(Clipping.self, from: data), !clip.items.isEmpty else { return nil }
        for item in clip.items {
            let frame = item.bounds
            guard !frame.isEmpty, !frame.isInfinite, frame.width.isFinite, frame.height.isFinite else { return nil }
            switch item {
            case .ink(let mark):
                guard !mark.points.isEmpty, mark.width > 0,
                      mark.points.allSatisfy({ frame.insetBy(dx: -1, dy: -1).contains($0) }) else { return nil }
            case .image(let photo):
                guard !photo.visible.isEmpty, Photo.unit.contains(photo.visible),
                      !photo.frame.isEmpty, CGImageSourceCreateWithData(photo.data as CFData, nil) != nil else { return nil }
            }
        }
        return clip
    }

    func placed(on page: UUID, size: CGSize, visible: CGRect, step: CGFloat, unbounded: Bool = false) -> [Item] {
        let frame = items.reduce(CGRect.null) { $0.union($1.bounds) }
        let ratio: CGFloat = unbounded ? 1 : min(1, size.width / frame.width, size.height / frame.height)
        let scaled = CGRect(origin: frame.origin, size: CGSize(width: frame.width*ratio, height: frame.height*ratio))
        var delta = CGPoint.zero
        if !visible.contains(CGPoint(x: scaled.midX, y: scaled.midY)) {
            delta = CGPoint(x: visible.midX-scaled.midX, y: visible.midY-scaled.midY)
        } else if page == origin {
            delta = CGPoint(x: !unbounded && scaled.maxX+step > size.width ? -step : step,
                            y: !unbounded && scaled.maxY+step > size.height ? -step : step)
        }
        if !unbounded {
            delta.x = min(size.width-scaled.maxX, max(-scaled.minX, delta.x))
            delta.y = min(size.height-scaled.maxY, max(-scaled.minY, delta.y))
        }
        return items.map {
            let copy = $0.transformed(origin: frame.origin, scale: ratio, delta: delta)
            if case .image(let photo) = copy {
                return .image(Photo(id: UUID(), data: photo.data, frame: photo.frame,
                                    rotation: photo.rotation, crop: photo.crop))
            }
            return copy
        }
    }
}
