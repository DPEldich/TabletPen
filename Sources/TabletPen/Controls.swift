import AppKit

enum Face: Equatable {
    case symbol(String)
    case shape(InkShape)
    case pen(String)
    case swatch(Int)
    case emptySwatch
    case weight(Int)
    case label(String)
    case option(String)
}

final class Control: NSButton {
    var face: Face { didSet { if face != oldValue { needsDisplay = true } } }
    var active = false {
        didSet {
            if active != oldValue {
                needsDisplay = true
                setAccessibilityValue(active ? 1 : 0)
            }
        }
    }
    var alternate: (() -> Void)?
    var doubleClicked: (() -> Void)?
    private let clicked: () -> Void
    private var hovering = false
    private let magnifies: Bool
    var iconScale: CGFloat { magnifies && hovering ? 1.04 : 1 }

    init(_ face: Face, hint: String, frame: CGRect, magnifies: Bool = false, clicked: @escaping () -> Void) {
        self.face = face
        self.clicked = clicked
        self.magnifies = magnifies
        super.init(frame: frame)
        if magnifies { wantsLayer = true }
        isBordered = false
        title = ""
        toolTip = hint
        setAccessibilityLabel(hint)
        target = self
        action = #selector(tapped)
        focusRingType = .none
        setButtonType(.momentaryChange)
        // AppKit keeps .inVisibleRect current when a group moves or resizes.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }
    @objc private func tapped() { clicked() }
    override var acceptsFirstResponder: Bool { false }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, let doubleClicked, isEnabled {
            doubleClicked()
            return
        }
        if case .pen = face, convert(event.locationInWindow, from: nil).x > bounds.width - 15,
           let alternate, isEnabled { alternate(); return }
        super.mouseDown(with: event)
    }
    override func rightMouseDown(with event: NSEvent) {
        if let alternate, isEnabled { alternate() } else { super.rightMouseDown(with: event) }
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func mouseEntered(with event: NSEvent) { setHovered(true) }
    override func mouseExited(with event: NSEvent) { setHovered(false) }
    override func viewDidHide() {
        super.viewDidHide()
        guard hovering else { return }
        hovering = false
        needsDisplay = true
        layer?.removeAnimation(forKey: "magnify")
    }

    // Draw the final size once. Animate the small difference in Core Animation
    // so the view frame, hit target and neighboring buttons never move.
    private func setHovered(_ value: Bool) {
        guard value != hovering else { return }
        var start = iconScale
        hovering = value
        needsDisplay = true
        guard magnifies, let layer, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        if layer.animation(forKey: "magnify") != nil, let current = layer.presentation() {
            start *= current.transform.m11 / layer.transform.m11
        }
        let ratio = start / iconScale
        let dx = (0.5 - layer.anchorPoint.x) * layer.bounds.width
        let dy = (0.5 - layer.anchorPoint.y) * layer.bounds.height
        var from = CATransform3DMakeScale(ratio, ratio, 1)
        from.m41 = dx * (1 - ratio)
        from.m42 = dy * (1 - ratio)
        let animation = CABasicAnimation(keyPath: "transform")
        animation.isAdditive = true
        animation.fromValue = from
        animation.toValue = CATransform3DIdentity
        animation.duration = value ? 0.14 : 0.17
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(animation, forKey: "magnify")
    }

    // The fountain pen has its own outline so it stays distinct from a pencil.
    private static let fountain = NSImage(size: NSSize(width: 18, height: 20), flipped: false) { _ in
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 9, y: 0))
        for (x,y): (CGFloat,CGFloat) in [(15.5,11),(13,16),(5,16),(2.5,11)] {
            path.line(to: NSPoint(x: x, y: y))
        }
        path.close()
        path.appendOval(in: CGRect(x: 7.4, y: 8.4, width: 3.2, height: 3.2))
        path.appendRect(CGRect(x: 8.4, y: 1.5, width: 1.2, height: 7))
        path.appendRoundedRect(CGRect(x: 4.5, y: 17, width: 9, height: 2), xRadius: 1, yRadius: 1)
        path.windingRule = .evenOdd
        NSColor.black.setFill()
        path.fill()
        return true
    }
    static func icon(_ name: String) -> NSImage? {
        if name == "nib" {
            if !fountain.isTemplate { fountain.isTemplate = true }
            return fountain
        }
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    override func draw(_ dirtyRect: NSRect) {
        let x = bounds.midX, y = bounds.midY
        if iconScale != 1, let ctx = NSGraphicsContext.current?.cgContext {
            ctx.translateBy(x: x, y: y)
            ctx.scaleBy(x: iconScale, y: iconScale)
            ctx.translateBy(x: -x, y: -y)
        }
        let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let opacity: CGFloat = (contrast || hovering || isHighlighted) ? 1 : (active ? 0.94 : 0.73)
        let tint = NSColor.labelColor.withAlphaComponent(opacity)
        let accent = NSColor.controlAccentColor.withAlphaComponent(contrast || hovering ? 1 : 0.87)
        func circle(_ d: CGFloat) -> NSBezierPath {
            NSBezierPath(ovalIn: CGRect(x: x-d/2, y: y-d/2, width: d, height: d))
        }
        func plate(_ selected: Bool, wide: Bool = false) {
            guard selected || ((hovering || isHighlighted) && isEnabled) else { return }
            let d = min(32, bounds.width - 2)
            let rect = wide ? bounds.insetBy(dx: 1, dy: 2) : CGRect(x: x-d/2, y: y-d/2, width: d, height: d)
            let color = selected ? accent : NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.19 : 0.09)
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 16, yRadius: 16).fill()
        }
        func glyph(_ name: String, center: CGFloat, size: CGFloat = 15, weight: NSFont.Weight = .medium) {
            let color = active ? NSColor.white.withAlphaComponent(opacity) : tint
            if name == "nib" {
                let image = Self.fountain
                let rect = CGRect(x: center-9, y: y-10, width: 18, height: 20)
                guard let ctx = NSGraphicsContext.current?.cgContext,
                      let mask = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
                ctx.saveGState()
                ctx.clip(to: rect, mask: mask)
                color.setFill()
                ctx.fill(rect)
                ctx.restoreGState()
                return
            }
            let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
                .applying(.init(paletteColors: [color]))
            guard let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
            let rect = CGRect(x: round(center-icon.size.width/2), y: round(y-icon.size.height/2),
                              width: icon.size.width, height: icon.size.height)
            icon.draw(in: rect, from: .zero, operation: .sourceOver, fraction: isEnabled ? 1 : 0.45, respectFlipped: true, hints: nil)
        }
        switch face {
        case .shape(let shape):
            if active || hovering || isHighlighted {
                let rect = bounds.insetBy(dx: 2, dy: 2)
                let background = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
                let blue = NSColor.systemBlue
                let fill = active ? blue.withAlphaComponent(hovering ? 0.23 : 0.15)
                                  : NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.16 : 0.08)
                fill.setFill()
                background.fill()
                if active {
                    blue.withAlphaComponent(contrast ? 1 : 0.65).setStroke()
                    background.stroke()
                }
            }
            if let ctx = NSGraphicsContext.current?.cgContext {
                shape.drawIcon(in: ctx, center: CGPoint(x: x, y: y))
            }
        case .symbol(let name):
            plate(active)
            glyph(name, center: x)
        case .pen(let name):
            plate(active, wide: true)
            glyph(name, center: x-5)
            glyph("chevron.down", center: x+12, size: 8, weight: .bold)
        case .swatch(let rgb):
            plate(false)
            NSColor(rgb: rgb).setFill()
            circle(19).fill()
            NSColor.labelColor.withAlphaComponent(0.22).setStroke()
            circle(19).stroke()
            if active {
                let ring = circle(25)
                ring.lineWidth = 1.8
                NSColor.labelColor.setStroke()
                ring.stroke()
            }
        case .emptySwatch:
            plate(false)
            let outline = circle(19)
            outline.lineWidth = 1.5
            outline.setLineDash([3, 3], count: 2, phase: 0)
            tint.setStroke()
            outline.stroke()
        case .weight(let index):
            plate(false)
            tint.setStroke()
            for i in 0..<3 {
                let line = NSBezierPath()
                let h = y + CGFloat(1-i)*5
                line.move(to: CGPoint(x: x-8, y: h))
                line.line(to: CGPoint(x: x+8, y: h))
                line.lineCapStyle = .round
                line.lineWidth = [1, 2, 3.5][i]
                if i == (index+1)/2 { tint.setStroke() } else { tint.withAlphaComponent(opacity * 0.65).setStroke() }
                line.stroke()
            }
        case .label(let text), .option(let text):
            plate(active, wide: true)
            let option: Bool
            if case .option = face { option = true } else { option = false }
            let font: NSFont = option ? .systemFont(ofSize: 12, weight: .medium) : .monospacedDigitSystemFont(ofSize: text.count > 9 ? 10 : 12, weight: .semibold)
            let s = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: active ? NSColor.white : (isEnabled ? tint : NSColor.secondaryLabelColor)])
            s.draw(at: CGPoint(x: round(x - s.size().width / 2), y: round(y - s.size().height / 2)))
        }
    }
}

final class ShapePicker: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    private var buttons = [Control]()
    private var index = 0
    private let columns = InkShape.groups[0].count

    init(selected: InkShape, choose: @escaping (InkShape) -> Void) {
        let cell: CGFloat = 40, padding: CGFloat = 10, gap: CGFloat = 8
        let width = 2 * padding + CGFloat(columns) * cell
        let height = 2 * padding + CGFloat(InkShape.groups.count) * (cell + gap) - gap
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: height))
        for (row, group) in InkShape.groups.enumerated() {
            let y = padding + CGFloat(row) * (cell + gap)
            if row > 0 {
                let line = NSBox(frame: CGRect(x: padding + 6, y: y - gap/2, width: width - 2*padding - 12, height: 1))
                line.boxType = .separator
                addSubview(line)
            }
            for (column, shape) in group.enumerated() {
                let frame = CGRect(x: padding + CGFloat(column) * cell, y: y, width: cell, height: cell)
                let button = Control(.shape(shape), hint: shape.label, frame: frame, magnifies: true) { choose(shape) }
                if shape == selected {
                    index = buttons.count
                    button.active = true
                }
                buttons.append(button)
                addSubview(button)
            }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func keyDown(with event: NSEvent) {
        let delta: Int
        switch event.keyCode {
        case 123: delta = -1
        case 124: delta = 1
        case 125: delta = columns
        case 126: delta = -columns
        case 36, 49, 76: buttons[index].performClick(nil); return
        default: super.keyDown(with: event); return
        }
        buttons[index].active = false
        index = (index + delta + buttons.count) % buttons.count
        buttons[index].active = true
    }
}

private final class DockContent: NSView {
    override var isFlipped: Bool { true }
}

final class Dock: NSView {
    private let content = DockContent()
    private let factor: CGFloat
    private let magnifies: Bool
    var acceptsPointer = true
    override var isFlipped: Bool { true }

    init(_ width: CGFloat, _ height: CGFloat, factor: CGFloat = 0.96, magnifies: Bool = false) {
        self.magnifies = magnifies
        self.factor = factor
        super.init(frame: CGRect(x: 0, y: 0, width: width * factor, height: height * factor))
        wantsLayer = true
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        // One glass surface per group. AppKit owns the refraction, vibrancy,
        // shadows and adaptation to the system transparency preference.
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: bounds)
            glass.autoresizingMask = [.width, .height]
            glass.style = .regular
            glass.cornerRadius = bounds.height / 2
            if #available(macOS 27.0, *) { glass.effectIsInteractive = true }
            glass.contentView = content
            addSubview(glass)
        } else {
            let material = NSVisualEffectView(frame: bounds)
            material.autoresizingMask = [.width, .height]
            material.blendingMode = .withinWindow
            material.material = .popover
            material.state = .active
            material.wantsLayer = true
            material.layer?.cornerRadius = bounds.height / 2
            material.layer?.masksToBounds = true
            material.addSubview(content)
            addSubview(material)
        }
    }

    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? {
        acceptsPointer ? super.hitTest(point) : nil
    }
    override func resetCursorRects() {
        if acceptsPointer { addCursorRect(bounds, cursor: .arrow) }
    }

    @discardableResult
    func button(_ face: Face, _ hint: String, _ x: CGFloat, _ width: CGFloat = 38,
                _ action: @escaping () -> Void) -> Control {
        let h = 36 * factor
        let frame = CGRect(x: x * factor, y: (bounds.height - h)/2, width: width * factor, height: h)
        let control = Control(face, hint: hint, frame: frame, magnifies: magnifies, clicked: action)
        // Keep symbol drawing and the pen disclosure hit area in design units.
        control.bounds.size = CGSize(width: width, height: 36)
        content.addSubview(control)
        return control
    }

    // Reuse the same six controls. The last visible position holds + until full.
    func layoutSwatches(_ buttons: [Control], count: Int) {
        let visible = min(count + 1, InkPalette.limit)
        let width = 279 + CGFloat(max(0, visible - 4)) * 18
        let pitch = (width - 141) / CGFloat(max(4, visible))
        if frame.width != width * factor {
            setFrameSize(CGSize(width: width * factor, height: frame.height))
            superview?.needsLayout = true
        }
        for (i, button) in buttons.enumerated() {
            let hidden = count == 0 || i >= visible
            if button.isHidden != hidden { button.isHidden = hidden }
            guard !hidden else { continue }
            let target = CGRect(x: (135 + CGFloat(i)*pitch) * factor, y: (bounds.height-36*factor)/2,
                                width: pitch * factor, height: 36 * factor)
            if button.frame != target {
                button.frame = target
                button.bounds.size = CGSize(width: pitch, height: 36)
            }
        }
    }

    func divider(_ x: CGFloat) {
        let h = 20 * factor
        let line = NSBox(frame: CGRect(x: x * factor, y: (bounds.height-h)/2, width: 1, height: h))
        line.boxType = .separator
        content.addSubview(line)
    }
}

final class Desk: NSView {
    let canvas = Canvas()
    private static let topScale: CGFloat = 0.96 * 0.98
    let files = Dock(86, 44, factor: topScale)
    let actions = Dock(86, 44, factor: topScale)
    let freeDraw = Dock(104, 44, factor: topScale)
    let images = Dock(124, 44, factor: topScale, magnifies: true)
    let photoTools = Dock(292, 44, factor: topScale, magnifies: true)
    private var photoButtons = [Control]()
    private var notice: Dock?
    let tools = Dock(279, 44, factor: topScale, magnifies: true)
    let editing = Dock(86, 44, factor: topScale, magnifies: true)
    let shapes = Dock(44, 44, factor: topScale, magnifies: true)
    let navigation = Dock(278, 40, factor: 0.94)

    // All capsules in a corner share a tracking area, including their gap.
    private final class Zone {
        let docks: [Dock]
        var area: NSTrackingArea?
        init(_ docks: Dock...) { self.docks = docks }
    }
    private lazy var left = Zone(files, actions, freeDraw, images)
    private lazy var right = Zone(editing, shapes)
    private lazy var bottom = Zone(navigation)
    private lazy var zones = [left, right, bottom]
    var showingShapes = false { didSet { syncDocks() } }
    private var darkPaper: Bool?
    override var isFlipped: Bool { true }
    var docks: [Dock] { [files, actions, freeDraw, tools, editing, shapes, navigation, images] }
    var hiddenControls = false {
        didSet {
            docks.forEach { $0.isHidden = hiddenControls }
            canvas.toolsHidden = hiddenControls
            positionPhotoTools()
            syncDocks()
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        canvas.wantsLayer = true
        canvas.layerContentsRedrawPolicy = .onSetNeedsDisplay
        addSubview(canvas)
        for dock in docks where dock !== tools {
            dock.alphaValue = 0
            dock.acceptsPointer = false
        }
        for dock in docks { addSubview(dock) }
        let bar = photoTools
        bar.isHidden = true
        addSubview(bar)
        photoButtons = [
            bar.button(.symbol("crop"), "Cắt ảnh · Kéo mép hoặc góc, nhấn Return để xong", 5) { [weak canvas] in canvas?.toggleCrop() },
            bar.button(.symbol("plus.square.on.square"), "Nhân đôi ảnh  ⌘D", 43) { [weak canvas] in canvas?.duplicateSelection() },
            bar.button(.symbol("doc.on.doc"), "Sao chép ảnh  ⌘C", 81) { [weak canvas] in canvas?.copy(nil) },
            bar.button(.symbol("square.3.layers.3d.top.filled"), "Đưa lên trên cùng", 127) { [weak canvas] in canvas?.reorderPhoto(front: true) },
            bar.button(.symbol("square.3.layers.3d.bottom.filled"), "Đưa xuống dưới cùng", 165) { [weak canvas] in canvas?.reorderPhoto(front: false) },
            bar.button(.symbol("lock.open"), "Khóa ảnh", 203) { [weak canvas] in canvas?.togglePhotoLock() },
            bar.button(.symbol("trash"), "Xóa ảnh  Delete", 249) { [weak canvas] in canvas?.deleteSelection() }
        ]
        bar.divider(123)
        bar.divider(245)
        canvas.photoToolsChanged = { [weak self] in self?.positionPhotoTools() }
        canvas.imageNotice = { [weak self] text in self?.showNotice(text) }
    }
    required init?(coder: NSCoder) { fatalError() }

    // The sheet can be bright even when the window is in Dark Mode.
    func matchPaper(_ rgb: Int) {
        let brightness = 299 * (rgb >> 16 & 255) + 587 * (rgb >> 8 & 255) + 114 * (rgb & 255)
        let dark = brightness < 145_000
        guard dark != darkPaper else { return }
        darkPaper = dark
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        for dock in docks { dock.appearance = appearance }
        photoTools.appearance = appearance
    }

    func showNotice(_ text: String, duration: TimeInterval = 1.25) {
        notice?.removeFromSuperview()
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.sizeToFit()
        let pill = Dock(label.frame.width + 28, 30, factor: 1)
        pill.appearance = tools.appearance
        pill.acceptsPointer = false
        pill.setFrameOrigin(CGPoint(x: round(bounds.midX - pill.frame.width/2), y: bounds.maxY - 48))
        pill.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        label.setFrameOrigin(CGPoint(x: 14, y: round(pill.bounds.midY - label.frame.height/2)))
        pill.addSubview(label)
        addSubview(pill)
        notice = pill
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self, weak pill] in
            guard let self, let pill, self.notice === pill else { return }
            pill.removeFromSuperview()
            self.notice = nil
        }
    }

    private func positionPhotoTools() {
        guard !hiddenControls, let rect = canvas.photoToolFrame, bounds.intersects(rect),
              let photo = canvas.selectedPhoto, let index = canvas.selected.first else {
            if !photoTools.isHidden { photoTools.isHidden = true }
            return
        }
        let locked = photo.locked == true
        let lock = photoButtons[5]
        if lock.active != locked {
            lock.active = locked
            lock.face = .symbol(locked ? "lock.fill" : "lock.open")
            lock.toolTip = locked ? "Mở khóa ảnh" : "Khóa ảnh"
            lock.setAccessibilityLabel(lock.toolTip)
        }
        photoButtons[0].active = canvas.cropping
        let enabled = [!locked, !locked, true, !locked && index < canvas.sheet.items.count-1,
                       !locked && index > 0, true, !locked]
        for (button, state) in zip(photoButtons, enabled) where button.isEnabled != state {
            button.isEnabled = state
        }
        let size = photoTools.frame.size
        let x = max(8, min(rect.midX - size.width/2, bounds.width - size.width - 8))
        let top = (x < images.frame.maxX + 8 ? images.frame.maxY : tools.frame.maxY) + 8
        let bottom = navigation.frame.minY - 8 - size.height
        let above = rect.minY - size.height - 46, below = rect.maxY + 46
        let y = above >= top ? above : (below <= bottom ? below : (rect.midY < bounds.midY ? bottom : top))
        let position = CGPoint(x: round(x), y: round(min(bottom, max(top,y))))
        if photoTools.frame.origin != position { photoTools.setFrameOrigin(position) }
        if photoTools.isHidden { photoTools.isHidden = false }
    }

    override func layout() {
        super.layout()
        // Keep the last frame during the system's full-screen exit animation.
        // A cancelled close schedules layout again at the restored window size.
        guard !canvas.closing else { return }
        if canvas.frame != bounds { canvas.frame = bounds }
        let gap: CGFloat = 8
        let leftWidth = files.frame.width + gap + actions.frame.width
        let rightWidth = editing.frame.width + gap + shapes.frame.width
        // Use the extra space on the right only when a wide palette would
        // otherwise cover Undo at the minimum window size.
        let spare = bounds.width - leftWidth - rightWidth - tools.frame.width
        let margin = min(14, max(8, spare / 2 - gap))
        files.setFrameOrigin(CGPoint(x: margin, y: 12))
        actions.setFrameOrigin(CGPoint(x: files.frame.maxX + gap, y: 12))
        shapes.setFrameOrigin(CGPoint(x: bounds.width - margin - shapes.frame.width, y: 12))
        editing.setFrameOrigin(CGPoint(x: shapes.frame.minX - gap - editing.frame.width, y: 12))
        let centered = round(bounds.midX - tools.frame.width/2)
        let x = min(max(centered, actions.frame.maxX + gap), editing.frame.minX - gap - tools.frame.width)
        tools.setFrameOrigin(CGPoint(x: x, y: 12))
        let fits = actions.frame.maxX + 2 * gap + freeDraw.frame.width <= tools.frame.minX
        freeDraw.setFrameOrigin(fits ? CGPoint(x: actions.frame.maxX + gap, y: 12)
                                    : CGPoint(x: margin, y: files.frame.maxY + gap))
        let room = freeDraw.frame.maxX + 2 * gap + images.frame.width <= tools.frame.minX
        images.setFrameOrigin(room ? CGPoint(x: freeDraw.frame.maxX + gap, y: freeDraw.frame.minY)
                                   : CGPoint(x: margin, y: freeDraw.frame.maxY + gap))
        navigation.setFrameOrigin(CGPoint(x: round(bounds.midX - navigation.frame.width/2),
                                          y: bounds.maxY - navigation.frame.height - 12))
        positionPhotoTools()
        trackDocks()
    }

    private func revealRect(for zone: Zone) -> CGRect {
        let frames = zone.docks.reduce(CGRect.null) { $0.union($1.frame) }
        var rect = frames.insetBy(dx: -44, dy: -36).intersection(bounds)
        if zone === left {
            rect.size.width = min(rect.maxX, tools.frame.minX - 4)
            rect.origin.x = 0
        } else if zone === right {
            rect.origin.x = max(rect.minX, tools.frame.maxX + 4)
            rect.size.width = bounds.maxX - rect.minX
        }
        return rect
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackDocks()
    }

    private func trackDocks() {
        guard bounds.width >= tools.frame.width, bounds.height > 0 else { return }
        var changed = false
        for zone in zones {
            let rect = revealRect(for: zone)
            guard !rect.isEmpty, rect != zone.area?.rect else { continue }
            if let area = zone.area { removeTrackingArea(area) }
            let area = NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .activeInKeyWindow],
                                      owner: self, userInfo: nil)
            zone.area = area
            addTrackingArea(area)
            changed = true
        }
        if changed { syncDocks() }
    }

    override func mouseEntered(with event: NSEvent) {
        if let zone = zones.first(where: { $0.area === event.trackingArea }) { reveal(zone, true) }
        else { super.mouseEntered(with: event) }
    }

    override func mouseExited(with event: NSEvent) {
        if let zone = zones.first(where: { $0.area === event.trackingArea }) { reveal(zone, false) }
        else { super.mouseExited(with: event) }
    }

    func syncDocks() {
        let pointer = window.flatMap { $0.isKeyWindow ? convert($0.mouseLocationOutsideOfEventStream, from: nil) : nil }
        updateProximity(at: pointer)
    }

    func updateProximity(at pointer: CGPoint?) {
        for zone in zones {
            reveal(zone, pointer.map { zone.area?.rect.contains($0) == true } ?? false)
        }
    }

    private func reveal(_ zone: Zone, _ near: Bool) {
        let visible = !hiddenControls && (near || (zone === right && showingShapes))
        if zone === bottom { notice?.isHidden = visible }
        for dock in zone.docks { reveal(dock, visible) }
    }

    private func reveal(_ dock: Dock, _ visible: Bool) {
        guard dock.acceptsPointer != visible else { return }
        dock.acceptsPointer = visible
        window?.invalidateCursorRects(for: dock)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let duration = reduceMotion ? 0.10 : (visible ? 0.20 : 0.16)
        let curve = CAMediaTimingFunction(name: visible ? .easeOut : .easeInEaseOut)
        if !reduceMotion, let layer = dock.layer {
            let slide = CABasicAnimation(keyPath: "transform.translation.y")
            let down: CGFloat = layer.superlayer?.isGeometryFlipped == true ? 6 : -6
            let distance = dock === navigation ? down : -down
            let continuing = layer.animation(forKey: "reveal") != nil
            slide.fromValue = continuing ? layer.presentation()?.transform.m42 : (visible ? distance : 0)
            slide.toValue = visible ? 0 : distance
            slide.duration = duration
            slide.timingFunction = curve
            layer.add(slide, forKey: "reveal")
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = curve
            dock.animator().alphaValue = visible ? 1 : 0
        }
    }
}
