import AppKit

extension AppDelegate {
    func showFiles() {
        cancelRead(switchOnly: true)
        deferUntilLibraryLoaded()
        showBrowser(files: true)
    }

    func refreshLibraryBrowser() {
        guard browser?.isShown == true else { return }
        (browser?.contentViewController as? BrowserController)?.updateCatalog()
    }
    func showPages() { if !current.isFreeDraw { showBrowser(files: false) } }

    private func showBrowser(files: Bool) {
        if browser?.isShown == true { browser?.performClose(nil); return }
        if desk.hiddenControls { desk.hiddenControls = false }
        let popover: NSPopover
        if files, let existing = fileBrowser,
           let controller = existing.contentViewController as? BrowserController,
           controller.preferredContentSize.height == controller.preferredHeight {
            popover = existing
            controller.reopen()
        } else {
            popover = NSPopover()
            popover.behavior = .transient
            popover.animates = false
            popover.contentViewController = BrowserController(owner: self, files: files)
            if files { fileBrowser = popover }
        }
        popover.appearance = window.appearance
        let anchor = files ? libraryButton! : pageButton!
        browser = popover
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: files ? .maxY : .minY)
    }

    func closeBrowser() {
        browser?.performClose(nil)
        browser = nil
        window.makeFirstResponder(canvas)
    }
}

private final class PageThumbnail: NSImageView {
    var request: Operation?
    deinit { request?.cancel() }
}

private final class BrowserController: NSViewController, NSTableViewDelegate, NSTableViewDataSource, NSSearchFieldDelegate {
    private unowned let owner: AppDelegate
    private let files: Bool
    private let table = NSTableView()
    private let search = NSSearchField()
    private let folders = NSPopUpButton()
    private let empty = NSTextField(labelWithString: "Không tìm thấy tệp")
    private var rows: [Int] = []
    private var groups: [String] = []
    private var sortedRows: [Int] = []
    private let heading = NSTextField(labelWithString: "")

    init(owner: AppDelegate, files: Bool) {
        self.owner = owner
        self.files = files
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    var preferredHeight: CGFloat {
        let count = files ? (owner.catalogPending ? 5 : owner.books.count) : owner.current.pages.count
        let contentHeight = CGFloat(82 * min(count, 5)) + (files ? 120 : 80)
        return min(530, owner.desk.bounds.height - 108, contentHeight)
    }

    func reopen() {
        search.stringValue = ""
        updateCatalog()
    }

    override func loadView() {
        let width: CGFloat = files ? 394 : 314
        let height = preferredHeight
        view = NSView(frame: CGRect(x: 0, y: 0, width: width, height: height))
        view.wantsLayer = true
        preferredContentSize = view.frame.size
        let header = heading
        header.stringValue = files ? "Tệp ghi chú" : "Các trang"
        header.font = .systemFont(ofSize: 19, weight: .semibold)
        header.frame = CGRect(x: 20, y: height-46, width: 146, height: 27)
        view.addSubview(header)

        func button(_ title: String, x: CGFloat, width: CGFloat, action: Selector) {
            let button = NSButton(title: title, target: self, action: action)
            button.bezelStyle = .rounded
            button.frame = CGRect(x: x, y: height-49, width: width, height: 32)
            view.addSubview(button)
        }
        button(files ? "+ Tệp mới" : "+ Thêm trang", x: width-130, width: 114, action: #selector(add))
        if files {
            button("Nhập PDF", x: width-234, width: 100, action: #selector(importFile))
            search.frame = CGRect(x: 18, y: height-91, width: 202, height: 28)
            search.placeholderString = "Tìm theo tên"
            search.delegate = self
            view.addSubview(search)
            folders.frame = CGRect(x: 226, y: height-92, width: 152, height: 29)
            folders.target = self
            folders.action = #selector(reload)
            view.addSubview(folders)
        }

        let scroll = NSScrollView(frame: CGRect(x: 10, y: 12, width: width-20, height: height-(files ? 116 : 75)))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        table.headerView = nil
        table.backgroundColor = .clear
        table.style = .plain
        table.rowHeight = 78
        table.intercellSpacing = NSSize(width: 0, height: 4)
        table.selectionHighlightStyle = .none
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("entry"))
        col.width = scroll.bounds.width
        col.resizingMask = .autoresizingMask
        table.addTableColumn(col)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.autoresizingMask = [.width]
        table.delegate = self
        table.dataSource = self
        scroll.documentView = table
        view.addSubview(scroll)
        empty.frame = CGRect(x: 18, y: scroll.frame.midY, width: width-36, height: 24)
        empty.textColor = .secondaryLabelColor
        empty.alignment = .center
        view.addSubview(empty)
        if files { updateCatalog() } else { reload() }
    }

    func updateCatalog() {
        guard files, isViewLoaded else { return }
        heading.stringValue = owner.catalogPending ? "Đang tải tệp…" : "Tệp ghi chú"
        groups = Array(Set(owner.books.compactMap(\.folder))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        folders.removeAllItems()
        folders.addItems(withTitles: ["Tất cả thư mục", "Chưa phân loại"] + groups)
        sortedRows = owner.books.indices.sorted { owner.books[$0].modified > owner.books[$1].modified }
        reload()
        if let row = rows.firstIndex(of: owner.bookIndex) { table.scrollRowToVisible(row) }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if files { view.window?.makeFirstResponder(search) }
        if let row = rows.firstIndex(of: files ? owner.bookIndex : owner.index) { table.scrollRowToVisible(row) }
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        owner.thumbnailQueue.cancelAllOperations()
    }

    private func loadThumbnail(_ view: PageThumbnail, info: BookInfo, page: Page?) {
        view.request?.cancel()
        view.request = nil
        view.image = nil
        let key = "\(info.id):\(info.modified.timeIntervalSinceReferenceDate.bitPattern):\(page?.id.uuidString ?? "cover")" as NSString
        if let image = owner.thumbnails.object(forKey: key) {
            view.image = image
            return
        }
        let known = page ?? owner.cachedBook(info.id)?.pages.first
        let size = view.bounds.size
        let pixels = CGSize(width: size.width * 2, height: size.height * 2)
        let library = owner.library!
        let request = BlockOperation()
        view.request = request
        request.addExecutionBlock { [weak request, weak self, weak view] in
            guard let request, !request.isCancelled else { return }
            autoreleasepool {
                // Reuse the decode of a visible single-page note on selection.
                // Long documents need only their first page for the preview.
                let loaded = known == nil && info.pageCount == 1 && !info.hasPDF ? try? library.read(info) : nil
                guard !request.isCancelled,
                      let cover = known ?? loaded?.pages.first ?? (try? library.cover(info)) else { return }
                let renderer = Renderer()
                if cover.sheet.background != nil {
                    renderer.source = CGPDFDocument(info.url.appendingPathComponent("source.pdf") as CFURL)
                }
                guard !request.isCancelled, let bitmap = renderer.thumbnail(cover.sheet, in: pixels) else { return }
                DispatchQueue.main.async { [weak self, weak view] in
                    guard let self, let view, view.request === request, !request.isCancelled else { return }
                    view.request = nil
                    if let loaded { self.owner.rememberPreview(loaded, for: info) }
                    let image = NSImage(cgImage: bitmap, size: CGSize(width: CGFloat(bitmap.width)/2,
                                                                      height: CGFloat(bitmap.height)/2))
                    self.owner.thumbnails.setObject(image, forKey: key, cost: bitmap.bytesPerRow * bitmap.height)
                    view.image = image
                }
            }
        }
        owner.thumbnailQueue.addOperation(request)
    }

    @objc private func add() {
        let app = owner
        app.closeBrowser()
        if files { app.newBook() } else { app.newPage() }
    }

    @objc private func importFile() {
        let app = owner
        app.closeBrowser()
        app.importPDF()
    }

    func controlTextDidChange(_ obj: Notification) { reload() }
    @objc private func reload() {
        if files {
            let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let filter = folders.indexOfSelectedItem
            rows = sortedRows.filter { i in
                let book = owner.books[i]
                if filter == 1 && book.folder != nil { return false }
                if filter > 1 && book.folder != groups[filter-2] { return false }
                return query.isEmpty || book.title.localizedStandardContains(query)
            }
        } else { rows = Array(owner.current.pages.indices) }
        empty.isHidden = !rows.isEmpty
        table.reloadData()
        table.scrollToBeginningOfDocument(nil)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let i = rows[row]
        let info = owner.books[files ? i : owner.bookIndex]
        let page = files ? nil : owner.current.pages[i]
        let active = i == (files ? owner.bookIndex : owner.index)
        let cell = tableView.makeView(withIdentifier: BrowserCell.key, owner: self) as? BrowserCell
            ?? BrowserCell(width: tableView.bounds.width, target: self, open: #selector(openRow(_:)), more: #selector(actions(_:)))
        cell.layer?.backgroundColor = (active ? NSColor.systemBlue.withAlphaComponent(0.22) : NSColor.labelColor.withAlphaComponent(0.045)).cgColor
        loadThumbnail(cell.thumb, info: info, page: page)
        let title = files ? info.title : "Trang \(i+1)"
        cell.nameLabel.stringValue = title
        cell.detail.stringValue = page?.sheet.label ?? [info.folder, info.isFreeDraw ? "FREEDRAW" : info.hasPDF ? "PDF" : nil,
            "\(info.pageCount) trang", info.modified.formatted(.dateTime.day().month().year())].compactMap { $0 }.joined(separator: " · ")
        cell.open.tag = i
        cell.more.tag = i
        cell.open.setAccessibilityLabel("Mở " + title)
        cell.more.setAccessibilityLabel("Tùy chọn " + title)
        return cell
    }

    @objc private func openRow(_ sender: NSButton) {
        let i = sender.tag
        let app = owner
        app.closeBrowser()
        if files { app.openBook(i) } else { app.openPage(i) }
    }

    @objc private func actions(_ sender: NSButton) {
        let i = sender.tag, app = owner
        let menu = NSMenu()
        var operation: (() -> Void)?
        func action(_ title: String, in parent: NSMenu, perform: @escaping () -> Void) {
            parent.command(title) { operation = perform }
        }
        if files {
            action("Đổi tên…", in: menu) { app.rename(i) }
            action("Nhân đôi tệp", in: menu) { app.duplicateBook(i) }
            let move = menu.section("Chuyển đến thư mục")
            action("Thư mục mới…", in: move) { app.makeFolder(i) }
            action("Chưa phân loại", in: move) { app.moveBook(i, folder: nil) }
            for folder in groups { action(folder, in: move) { app.moveBook(i, folder: folder) } }
            action("Xuất PDF…", in: menu) { app.exportBook(i) }
            menu.divider()
            action("Chuyển vào Thùng rác…", in: menu) { app.trashBook(i) }
        } else {
            action("Chèn trang phía sau", in: menu) { app.insertPage(after: i) }
            action("Nhân đôi trang", in: menu) { app.insertPage(after: i, copy: true) }
            if i > 0 { action("Đưa lên trước", in: menu) { app.movePage(i, by: -1) } }
            if i+1 < app.current.pages.count { action("Đưa ra sau", in: menu) { app.movePage(i, by: 1) } }
            if app.current.pages.count > 1 {
                menu.divider()
                action("Xóa trang…", in: menu) { app.deletePage(i) }
            }
        }
        menu.popUp(positioning: nil, at: CGPoint(x: 0, y: sender.bounds.maxY), in: sender)
        if let operation {
            app.closeBrowser()
            operation()
        }
    }
}

private final class BrowserCell: NSTableCellView {
    static let key = NSUserInterfaceItemIdentifier("NotebookRow")
    let thumb = PageThumbnail(frame: CGRect(x: 12, y: 8, width: 48, height: 62))
    let nameLabel = NSTextField(labelWithString: "")
    let detail = NSTextField(labelWithString: "")
    let open = NSButton()
    let more = NSButton()

    init(width: CGFloat, target: AnyObject, open action: Selector, more menuAction: Selector) {
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: 78))
        identifier = Self.key
        wantsLayer = true
        layer?.cornerRadius = 11
        addSubview(thumb)
        nameLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        nameLabel.frame = CGRect(x: 73, y: 40, width: width-122, height: 20)
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .secondaryLabelColor
        detail.frame = CGRect(x: 73, y: 18, width: width-119, height: 18)
        for field in [nameLabel, detail] {
            field.lineBreakMode = .byTruncatingTail
            field.autoresizingMask = .width
            addSubview(field)
        }
        open.action = action
        open.autoresizingMask = [.width, .height]
        open.frame = CGRect(x: 0, y: 0, width: width-44, height: 78)
        more.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: nil)
        more.imagePosition = .imageOnly
        more.action = menuAction
        more.frame = CGRect(x: width-43, y: 21, width: 36, height: 36)
        more.autoresizingMask = .minXMargin
        for button in [open, more] {
            button.title = ""
            button.isBordered = false
            button.target = target
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        thumb.request?.cancel()
        thumb.request = nil
        thumb.image = nil
    }
}
