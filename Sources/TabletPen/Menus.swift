import AppKit

private final class Command: NSMenuItem {
    let handler: () -> Void
    init(_ title: String, key: String, run: @escaping () -> Void) {
        handler = run
        super.init(title: title, action: #selector(invoke), keyEquivalent: key)
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc func invoke() {
        guard (NSApp.delegate as? AppDelegate)?.isClosing != true else { return }
        handler()
    }
}

extension NSMenu {
    @discardableResult
    func command(_ title: String, _ key: String = "", run: @escaping () -> Void) -> NSMenuItem {
        let item = Command(title, key: key, run: run)
        addItem(item)
        return item
    }
    func section(_ title: String) -> NSMenu {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        item.submenu = menu
        addItem(item)
        return menu
    }
    func divider() { addItem(.separator()) }
}

extension AppDelegate {
    func installMenus() {
        let main = NSMenu()
        let app = main.section("TabletPen")
        app.command("Giới thiệu TabletPen") { NSApp.orderFrontStandardAboutPanel(nil) }
        app.divider()
        app.command("Ẩn TabletPen", "h") { NSApp.hide(nil) }
        app.command("Thoát TabletPen", "q", run: requestClose)

        let file = main.section("Tệp")
        file.command("Tệp mới", "n", run: newBook)
        file.command("FREEDRAW mới", run: newFreeDraw)
        file.command("Quản lý tệp…", "o", run: showFiles)
        file.command("Đổi tên tệp…", "r") { self.rename(self.bookIndex) }
        file.command("Nhân đôi tệp") { self.duplicateBook(self.bookIndex) }
        file.divider()
        file.command("Chụp vùng màn hình…", "S", run: captureImage)
        file.command("Chèn ảnh…", "i", run: addImage)
        file.command("Nhập PDF…", "I", run: importPDF)
        file.command("Xuất tệp thành PDF…", "p", run: export)
        file.divider()
        file.command("Đóng cửa sổ", "w") { self.window.performClose(nil) }

        let pages = main.section("Trang")
        pages.autoenablesItems = false
        pagesMenu = pages
        pages.command("Thêm trang sau trang này", "N", run: newPage)
        let auto = pages.command("Tự thêm trang khi viết gần cuối") { [weak pages] in
            self.automaticPages.toggle()
            pages?.item(withTag: 101)?.state = self.automaticPages ? .on : .off
        }
        auto.tag = 101
        auto.state = automaticPages ? .on : .off
        pages.command("Quản lý trang…", "O", run: showPages)
        pages.command("Trang trước", "[") { self.step(-1) }
        pages.command("Trang sau", "]") { self.step(1) }
        pages.divider()
        pages.command("Nhân đôi trang") { self.insertPage(after: self.index, copy: true) }
        pages.command("Đưa trang lên trước") { self.movePage(self.index, by: -1) }
        pages.command("Đưa trang ra sau") { self.movePage(self.index, by: 1) }
        pages.command("Xóa trang…") { self.deletePage(self.index) }

        let edit = main.section("Chỉnh sửa")
        edit.command("Hoàn tác", "z") { self.canvas.undo() }
        edit.command("Làm lại", "Z") { self.canvas.redo() }
        edit.divider()
        for (title, action, key) in [("Cắt", "cut:", "x"), ("Sao chép", "copy:", "c"),
                                    ("Dán", "paste:", "v"), ("Chọn tất cả", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        edit.divider()
        edit.command("Nhân đôi phần đã chọn", "d") { self.canvas.duplicateSelection() }
        edit.command("Xóa phần đã chọn") { self.canvas.deleteSelection() }
        edit.command("Xóa nội dung trang…", run: clearPage)

        let tools = main.section("Công cụ")
        for t in Tool.allCases {
            tools.command(t.label + "  (\(t.shortcut.uppercased()))") {
                self.choose(t)
                if t == .shape { self.shapeMenu() }
            }
        }
        tools.command("Chế độ tẩy…") { self.choose(.eraser); self.eraserMenu() }
        tools.divider()
        tools.command("Khổ và kiểu giấy…", "g", run: paperMenu)
        let view = main.section("Hiển thị")
        view.command("Phóng to", "=") { self.canvas.zoom(1.2) }
        view.command("Thu nhỏ", "-") { self.canvas.zoom(1/1.2) }
        addZoomPresets(to: view)
        view.divider()
        view.command("Ẩn hoặc hiện công cụ  (Tab)") { self.desk.hiddenControls.toggle() }
        view.command("Toàn màn hình", "f") { self.window.toggleFullScreen(nil) }.keyEquivalentModifierMask = [.command, .control]
        NSApp.mainMenu = main
    }

    private func show(_ menu: NSMenu, at control: Control, above: Bool = false) {
        if desk.hiddenControls { desk.hiddenControls = false }
        let y: CGFloat
        if control.isFlipped { y = above ? -menu.size.height - 9 : control.bounds.height + 9 }
        else { y = above ? control.bounds.height + menu.size.height + 9 : -9 }
        menu.appearance = window.appearance
        menu.popUp(positioning: nil, at: CGPoint(x: 0, y: y), in: control)
        desk.syncDocks()
        window.makeFirstResponder(canvas)
    }

    func eraserMenu() {
        let menu = NSMenu()
        for mode in Eraser.allCases {
            if mode == .small { menu.divider() }
            let item = menu.command(mode.title) { self.setEraser(mode) }
            item.state = canvas.eraser == mode ? .on : .off
            item.image = NSImage(systemSymbolName: mode == .stroke ? "eraser" : "eraser.line.dashed", accessibilityDescription: nil)
        }
        show(menu, at: eraserButton)
    }

    func penMenu() {
        let menu = NSMenu()
        for pen in [Tool.pen, .fine, .fountain] {
            let item = menu.command(pen.label + "  (" + pen.shortcut.uppercased() + ")") { self.choose(pen) }
            item.image = Control.icon(pen.icon)
            item.state = penTool == pen ? .on : .off
        }
        show(menu, at: penButton)
    }

    func weightMenu() {
        let menu = NSMenu()
        for (i, value) in canvas.tool.widths.enumerated() {
            let item = menu.command(Double(value / 4).formatted() + " mm") { self.setWidth(i) }
            item.state = value == canvas.width ? .on : .off
            let preview = NSImage(size: NSSize(width: 44, height: 16), flipped: false) { _ in
                let path = NSBezierPath()
                path.move(to: CGPoint(x: 6, y: 8))
                path.line(to: CGPoint(x: 38, y: 8))
                path.lineCapStyle = .round
                path.lineWidth = [1, 2, 3, 5, 8][i]
                NSColor.black.setStroke()
                path.stroke()
                return true
            }
            preview.isTemplate = true
            item.image = preview
        }
        show(menu, at: weightButton)
    }

    func paperMenu() { show(paperOptions(), at: moreButton) }

    @objc private func togglePaperScope(_ sender: NSButton) {
        canvas.applyPaperToAll = sender.state == .on
    }

    // A native checkbox lets the user set scope and pick a paper style
    // without dismissing and opening the submenu a second time.
    private func paperScopeItem() -> NSMenuItem {
        let toggle = NSButton(checkboxWithTitle: "Áp dụng cho tất cả các trang", target: self,
                              action: #selector(togglePaperScope(_:)))
        toggle.state = canvas.applyPaperToAll ? .on : .off
        toggle.toolTip = "Áp dụng thay đổi tiếp theo cho các trang ghi chú trong tệp này. Giữ nguyên nền PDF."
        toggle.sizeToFit()
        let row = NSView(frame: CGRect(x: 0, y: 0, width: toggle.frame.width + 28, height: toggle.frame.height + 10))
        row.autoresizingMask = .width
        toggle.setFrameOrigin(CGPoint(x: 14, y: 5))
        toggle.autoresizingMask = .width
        row.addSubview(toggle)
        let item = Command(toggle.title, key: "") { [weak toggle] in toggle?.performClick(nil) }
        item.view = row
        return item
    }

    private func paperOptions() -> NSMenu {
        let menu = NSMenu(title: "Kiểu giấy")
        if canvas.sheet.background != nil {
            menu.addItem(withTitle: "Nền PDF · Trang \(index+1)", action: nil, keyEquivalent: "")
            menu.command("Thêm trang A4", "N", run: newPage)
            return menu
        }
        if !canvas.sheet.isFreeDraw {
            menu.addItem(paperScopeItem())
            menu.divider()
            let sheet = canvas.sheet
            let formats = menu.section("Khổ giấy · " + sheet.paperFormat.rawValue)
            let horizontalPaper = sheet.isLandscape && !sheet.isScreen
            for format in PaperFormat.allCases {
                let item = formats.command(format.title(landscape: horizontalPaper)) {
                    self.canvas.changeLayout(format, landscape: horizontalPaper)
                }
                item.state = format == sheet.paperFormat ? .on : .off
            }
            let preferred = menu.section("Mặc định cho tệp mới · " + defaultPaperFormat.rawValue)
            for format in PaperFormat.allCases {
                let item = preferred.command(format.title(landscape: false)) {
                    self.defaultPaperFormat = format
                }
                item.state = format == defaultPaperFormat ? .on : .off
            }
            for horizontal in [false, true] where !sheet.isScreen {
                let item = menu.command(horizontal ? "Giấy ngang" : "Giấy dọc") {
                    self.canvas.changeLayout(self.canvas.sheet.paperFormat, landscape: horizontal)
                }
                item.image = NSImage(systemSymbolName: horizontal ? "rectangle" : "rectangle.portrait", accessibilityDescription: nil)
                item.state = sheet.isLandscape == horizontal ? .on : .off
            }
            menu.divider()
        }
        for p in Paper.allCases {
            let item = menu.command(p.label) { self.canvas.changePaper(p) }
            item.state = canvas.sheet.paper == p ? .on : .off
            item.image = NSImage(systemSymbolName: p.icon, accessibilityDescription: nil)
        }
        menu.divider()
        let colors = menu.section("Màu nền giấy")
        let presets = [
            ("Mặc định", Sheet.defaultColor), ("Trắng", 0xFFFFFF), ("Kem", 0xFFF2D9),
            ("Vàng nhạt", 0xFFF8BE), ("Xanh lá nhạt", 0xDFF3E4), ("Xanh da trời", 0xE1EFFF),
            ("Hồng nhạt", 0xFCE3EA), ("Tím nhạt", 0xEEE6FC), ("Xám", 0xDFE2E6),
            ("Xám đậm", 0x30343B), ("Đen", 0x000000)
        ]
        let current = canvas.sheet.paperRGB
        func swatch(_ rgb: Int) -> NSImage {
            NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
                let path = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4)
                NSColor(rgb: rgb).setFill()
                path.fill()
                NSColor.gray.withAlphaComponent(0.55).setStroke()
                path.stroke()
                return true
            }
        }
        menu.items.last?.image = swatch(current)
        for (name, rgb) in presets {
            let item = colors.command(name) { self.canvas.changePaperColor(rgb) }
            item.image = swatch(rgb)
            item.state = current == rgb ? .on : .off
        }
        colors.divider()
        let custom = colors.command("Màu tùy chỉnh…", run: choosePaperColor)
        if !presets.contains(where: { $0.1 == current }) {
            custom.image = swatch(current)
            custom.state = .on
        } else {
            custom.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)
        }
        if canvas.sheet.paper != .blank {
            menu.divider()
            let style = canvas.sheet.ruling
            let rules = menu.section("Màu đường kẻ")
            let auto = rules.command("Tự động theo nền giấy") { self.canvas.changeRuling { $0.color = nil } }
            auto.state = style.color == nil ? .on : .off
            rules.divider()
            let palette = [("Xanh nhạt", 0xA8C6E8), ("Xám", 0xB6BBC4), ("Xanh lá", 0x9ECBB4),
                           ("Hồng", 0xE5AABA), ("Tím", 0xBCACE1), ("Trắng", 0xFFFFFF), ("Đen", 0)]
            for (name, rgb) in palette {
                let item = rules.command(name) { self.canvas.changeRuling { $0.color = rgb } }
                item.image = swatch(rgb)
                item.state = style.color == rgb ? .on : .off
            }
            rules.divider()
            let picker = rules.command("Màu tùy chỉnh…", run: chooseRuleColor)
            if let rgb = style.color {
                menu.items.last?.image = swatch(rgb)
                if !palette.contains(where: { $0.1 == rgb }) {
                    picker.state = .on
                    picker.image = swatch(rgb)
                }
            }
            let title = canvas.sheet.paper == .grid ? "Kích thước ô caro" : "Khoảng cách dòng"
            func measurement(_ label: String, unit: String, value: CGFloat?, fallback: CGFloat,
                             range: ClosedRange<CGFloat>, options: [CGFloat],
                             apply: @escaping (CGFloat?) -> Void) {
                func display(_ n: CGFloat) -> String { Double(n).formatted() + " " + unit }
                let choices = menu.section(label + " · " + (value.map(display) ?? "Tự động"))
                if range != Ruling.range {
                    let auto = choices.command("Tự động") { apply(nil) }
                    auto.state = value == nil ? .on : .off
                    choices.divider()
                }
                for number in options {
                    var name = display(number)
                    if unit == "%" && number == 0 { name += " (rõ nhất)" }
                    if unit == "%" && number == 100 { name += " (ẩn đường kẻ)" }
                    if range == Ruling.range && number == 9 { name += " (mặc định)" }
                    let item = choices.command(name) { apply(number) }
                    item.state = number == value ? .on : .off
                }
                choices.divider()
                let input = choices.command("Nhập giá trị…") {
                    self.enterMeasurement(label, unit: unit, current: value ?? fallback, range: range) { apply($0) }
                }
                input.state = value.map { !options.contains($0) } == true ? .on : .off
            }
            measurement(title, unit: "mm", value: style.millimeters, fallback: 9, range: Ruling.range,
                        options: [2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 15, 20]) { n in
                self.canvas.changeRuling { $0.millimeters = n ?? 9 }
            }
            measurement("Độ dày đường kẻ", unit: "mm", value: style.thicknessMM, fallback: 0.2,
                        range: Ruling.thicknessRange, options: [0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.4, 0.5, 0.75, 1]) { n in
                self.canvas.changeRuling { $0.thicknessMM = n }
            }
            measurement("Độ mờ đường kẻ", unit: "%", value: style.fadePercent,
                        fallback: ((1 - canvas.sheet.ruleColor.alphaComponent) * 100).rounded(),
                        range: Ruling.fadeRange, options: [0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100]) { n in
                self.canvas.changeRuling { $0.fadePercent = n }
            }
        }
        return menu
    }

    func moreMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ icon: String, _ key: String = "", _ action: @escaping () -> Void) {
            let item = menu.command(title, key, run: action)
            item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        }
        add("Tệp mới", "doc.badge.plus", "n", newBook)
        add("FREEDRAW mới", "infinity", "", newFreeDraw)
        add("Chụp vùng màn hình…", "camera.viewfinder", "S", captureImage)
        add("Chèn ảnh…", "photo", "i", addImage)
        let paper = menu.addItem(withTitle: "Kiểu giấy", action: nil, keyEquivalent: "")
        paper.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)
        paper.submenu = paperOptions()
        menu.divider()
        add("Nhập PDF…", "square.and.arrow.down", "I", importPDF)
        add("Xuất PDF…", "square.and.arrow.up", "p", export)
        menu.divider()
        add("Ẩn công cụ  (Tab)", "eye.slash") { self.desk.hiddenControls = true }
        menu.divider()
        add("Xóa nội dung trang…", "trash", "", clearPage)
        menu.items.last?.isEnabled = !canvas.sheet.items.isEmpty
        show(menu, at: moreButton)
    }

    private func addZoomPresets(to menu: NSMenu, markCurrent: Bool = false) {
        let fit = menu.command("Fit · Vừa trang", "1") { self.canvas.fit(true) }
        let fill = menu.command("Fill · Lấp đầy", "2") { self.canvas.fill() }
        let width = menu.command("Vừa chiều rộng", "0") { self.canvas.fit() }
        fit.image = NSImage(systemSymbolName: "arrow.down.right.and.arrow.up.left", accessibilityDescription: nil)
        fill.image = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: nil)
        width.image = NSImage(systemSymbolName: "arrow.left.and.right", accessibilityDescription: nil)
        if markCurrent {
            fit.state = canvas.zoomMode == .fit ? .on : .off
            fill.state = canvas.zoomMode == .fill ? .on : .off
            width.state = canvas.zoomMode == .width ? .on : .off
        }
    }

    func zoomMenu() {
        let menu = NSMenu()
        menu.command("Phóng to", "=") { self.canvas.zoom(1.2) }
        menu.command("Thu nhỏ", "-") { self.canvas.zoom(1/1.2) }
        menu.divider()
        menu.command("100%") { self.canvas.zoom(1/self.canvas.scale) }
        menu.divider()
        addZoomPresets(to: menu, markCurrent: true)
        show(menu, at: zoomButton, above: true)
    }
}
