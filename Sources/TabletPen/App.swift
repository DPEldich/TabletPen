import AppKit
import OSLog
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    var window: NSWindow!
    private(set) lazy var desk = Desk(frame: .zero)
    var canvas: Canvas { desk.canvas }
    private(set) var books: [BookInfo] = []
    var bookIndex = 0
    var index = 0
    private(set) var current = Notebook(Page(title: ""))
    var defaultPaperFormat: PaperFormat {
        get { PaperFormat(rawValue: UserDefaults.standard.string(forKey: "defaultPaperFormat") ?? "") ?? .a4 }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "defaultPaperFormat") }
    }
    var automaticPages: Bool {
        get { UserDefaults.standard.object(forKey: "automaticPages") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "automaticPages") }
    }
    private var histories: [UUID: History] = [:]
    private var lastPage: [UUID: UUID] = [:]
    var browser: NSPopover?
    var fileBrowser: NSPopover?
    var moreButton: Control!
    var pageButton: Control!
    private(set) var freeDrawButton: Control!
    private var addPageButton: Control!
    private var extentButton: Control!
    weak var pagesMenu: NSMenu?
    private var lockButton: Control!
    private var previousButton: Control!
    private var nextButton: Control!
    private(set) var library: Library!
    private var saveTimer: Timer?
    private var capturing = false
    private let writer = NotebookWriter()
    // Dirty notes stay pinned until their exact revision is durable. Clean
    // notes and previews are evictable, independent of library size.
    private var dirty: [UUID: UUID] = [:]
    private var writing: [UUID: UUID] = [:]
    private var pending: [UUID: Notebook] = [:]
    private let recent = NSCache<NSUUID, CachedNotebook>()
    let thumbnails = NSCache<NSString, NSImage>()
    let thumbnailQueue = OperationQueue()
    private let reader = OperationQueue()
    private var readRequest: BlockOperation?
    private var readingForSwitch = false
    private var catalogAction: ((AppDelegate) -> Void)?
    private var palettes = [Tool: InkPalette]()
    private var sizes: [Tool: Int] = [.shape: 2, .pen: 0, .fine: 2, .marker: 2, .fountain: 2]
    var penTool: Tool { canvas.penTool }
    private var selectionTool = Tool.select
    var penButton: Control!
    var eraserButton: Control!
    var shapeButton: Control!
    private var markerButton: Control!
    private var selectionButton: Control!
    var weightButton: Control!
    private var quickColors = [Control]()
    private var eraserModes = [Control]()
    private var selectionModes = [Control]()
    private var palette: NSPopover?
    var libraryButton: Control!
    var zoomButton: Control!
    private var undoButton: Control!
    private var redoButton: Control!
    private let colors = [0xEF4444, 0xF97316, 0xFACC15, 0x22C55E, 0x06B6D4, 0x3B82F6, 0x8B5CF6,
                          0x000000, 0x6B7280, 0xFFFFFF, 0xFFE4BE, 0x964412, 0x14B8A6, 0xEC4899, InkPalette.defaultInk]
    private let names = ["Đỏ", "Cam", "Vàng", "Xanh lá", "Xanh ngọc", "Xanh dương", "Tím",
                         "Đen", "Xám", "Trắng", "Kem", "Nâu", "Ngọc bích", "Hồng", "Mực mặc định"]

    // Both the read and the viewport preparation run on this serial queue.
    // Only these two jobs access initialResult, in submission order.
    private let startup = DispatchQueue(label: "TabletPen.launch", qos: .userInitiated)
    private var initialResult: Result<(Library, Library.Opening), Error>?
    private let initialPageID = UserDefaults.standard.string(forKey: "currentPage").flatMap(UUID.init(uuidString:))
    private var remainingFiles: [URL] = []
    private var loadingFiles = false

    init(pagesDirectory: URL? = nil) {
        super.init()
        recent.countLimit = 5
        thumbnails.countLimit = 120
        thumbnails.totalCostLimit = 8 * 1024 * 1024
        reader.maxConcurrentOperationCount = 1
        reader.qualityOfService = .userInitiated
        thumbnailQueue.maxConcurrentOperationCount = 1
        thumbnailQueue.qualityOfService = .utility

        // Start the disk read before NSApplication initializes.
        let bookID = UserDefaults.standard.string(forKey: "currentBook").flatMap(UUID.init(uuidString:))
        let format = defaultPaperFormat
        startup.async { [self] in
            initialResult = Result {
                let directory = try pagesDirectory ?? FileManager.default.url(
                    for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
                ).appendingPathComponent("TabletPen/Pages")
                let library = try Library(directory: directory)
                return try (library, library.openLast(bookID: bookID, pageID: initialPageID, format: format))
            }
        }
    }

    // The worker owns a separate tile level and renderer. Only the bounded
    // cache is shared with the main canvas, as when switching notebooks.
    private func prepareOpening() {
        let viewport = window.contentRect(forFrameRect: window.frame).size
        let backing = window.backingScaleFactor
        let tiles = canvas.prepareSwitch(to: nil)
        startup.async { [self] in
            guard let result = initialResult else { return }
            initialResult = nil
            if let tiles, case .success((_, let opening)) = result, opening.book.needsPreparation(initialPageID) {
                opening.book.prepare(initialPageID, in: tiles, viewport: viewport, backing: backing)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isClosing else { return }
                do {
                    let (library, opening) = try result.get()
                    self.library = library
                    if let tiles { self.canvas.installPreparedTiles(tiles, for: opening.book.id) }
                    self.finishOpening(opening, pageID: self.initialPageID)
                } catch {
                    self.showError(error)
                    self.requestClose()
                }
            }
        }
    }

    private let diagnostics = SessionDiagnostics()

    func applicationDidFinishLaunching(_ notification: Notification) {
        diagnostics.start()
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: min(1500, screen.width * 0.91), height: min(940, screen.height * 0.9))
        window = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.contentMinSize = NSSize(width: 630, height: 450)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.center()
        window.setFrameAutosaveName("Desk")
        window.acceptsMouseMovedEvents = true
        prepareOpening()
        configureControls()
        canvas.pageAt = { [weak self] i in
            guard let self, self.current.pages.indices.contains(i) else { return nil }
            return self.current.pages[i]
        }
        canvas.historyFor = { [weak self] id in self?.histories[id] ?? History() }
        canvas.editPaperBatch = { [weak self] action in
            guard let self, self.current.editPaper(action, from: self.index,
                                                                 histories: &self.histories) else { return nil }
            return self.current
        }
        canvas.pageFocused = { [weak self] i in self?.trackPage(i) }
        canvas.motionReceived = { [weak self] time in self?.diagnostics.receivedMotion(at: time) }
        canvas.changed = { [weak self] stroke in self?.edited(stroke) }
        canvas.zoomed = { [weak self] in self?.updateZoom() }
        canvas.dismissPalette = { [weak self] in
            guard let palette = self?.palette, palette.isShown else { return false }
            palette.close()
            return true
        }
        canvas.toolChanged = { [weak self] tool in self?.updateToolControls(tool) }
        canvas.shortcut = { [weak self] action in
            guard let self else { return }
            switch action {
            case .tool(let tool): self.choose(tool)
            case .toggleControls:
                self.palette?.close()
                self.desk.hiddenControls.toggle()
            case .color(let index):
                // A number only selects ink. Leave empty slots and + for clicks.
                guard let ink = self.palettes[self.canvas.tool],
                      ink.slots.indices.contains(index), ink.slots[index] != nil else { return }
                self.tapSlot(index)
            case .width(let index): self.setWidth(index)
            case .eraser(let mode): self.setEraser(mode)
            }
        }
        canvas.pageStep = { [weak self] delta in self?.step(delta) }
        // Short opens go straight to the restored page. Slow disks and large
        // files get a closeable window without exposing an editable blank page.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, self.books.isEmpty, !self.isClosing else { return }
            let menu = NSMenu()
            menu.section("TabletPen").command("Thoát TabletPen", "q", run: self.requestClose)
            menu.section("Tệp").command("Đóng cửa sổ", "w") { self.window.performClose(nil) }
            NSApp.mainMenu = menu
            self.window.title = "Đang mở ghi chú…"
            let spinner = NSProgressIndicator()
            spinner.style = .spinning
            spinner.sizeToFit()
            if let view = self.window.contentView {
                spinner.setFrameOrigin(CGPoint(x: view.bounds.midX - spinner.frame.width/2,
                                               y: view.bounds.midY - spinner.frame.height/2))
                spinner.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
                view.addSubview(spinner)
                spinner.startAnimation(nil)
            }
            self.window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func finishOpening(_ opening: Library.Opening, pageID: UUID?) {
        current = opening.book
        books = [library.info(opening.book)]
        remainingFiles = opening.remaining
        index = current.initialPage(pageID)
        window.contentView = desk
        installMenus()
        desk.layoutSubtreeIfNeeded()
        choose(.pen)
        display(bookIndex, page: index)
        if !window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        reportUnreadable(opening.unreadable)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(driverLaunched(_:)),
            name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        checkDriverCount()
    }

    private let driverID = "com.clublu.tablet-driver"

    @objc private func driverLaunched(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == driverID else { return }
        // A driver restart can briefly overlap the old process.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.checkDriverCount() }
    }

    private func checkDriverCount() {
        guard !isClosing else { return }
        let count = NSRunningApplication.runningApplications(withBundleIdentifier: driverID)
            .filter { !$0.isTerminated }.count
        guard count > 1 else { return }
        closeLog.warning("Concurrent ClubluDriver processes: \(count)")
        desk.showNotice("Đang chạy \(count) bản ClubluDriver. Hãy thoát các bản thừa để tránh nhận trùng tín hiệu bút.", duration: 10)
    }

    private func reportUnreadable(_ files: [String]) {
        guard !files.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Không mở được một số tệp"
        alert.informativeText = "TabletPen giữ nguyên các tệp này trên máy.\n" + files.joined(separator: "\n")
        alert.beginSheetModal(for: window)
    }

    var catalogPending: Bool { !remainingFiles.isEmpty }

    // The browser opens immediately. A command needing the complete catalog
    // can join the same read without starting another scan.
    @discardableResult
    func deferUntilLibraryLoaded(_ action: ((AppDelegate) -> Void)? = nil) -> Bool {
        guard catalogPending else { return false }
        guard !isClosing, let library else { return true }
        if let action { catalogAction = action }
        guard !loadingFiles else { return true }
        loadingFiles = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self, remainingFiles] in
            var errors: [String] = []
            let list = library.catalog(remainingFiles) { errors.append($0.lastPathComponent) }
            let unreadable = errors
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.loadingFiles = false
                let action = self.catalogAction
                self.catalogAction = nil
                guard !self.isClosing else { return }
                self.books.append(contentsOf: list)
                self.remainingFiles.removeAll()
                self.refreshLibraryBrowser()
                action?(self)
                self.reportUnreadable(unreadable)
            }
        }
        return true
    }

    private enum ClosePhase { case open, saving, waitingForWindow, closingWindow, ready }
    private var closePhase = ClosePhase.open
    var isClosing: Bool { closePhase != .open }
    private var pendingTermination = false
    private var changingFullScreen = false
    private var closeTimeout: DispatchWorkItem?
    private var inputMonitor: Any?
    private let closeLog = Logger(subsystem: "local.tabletpen.editor", category: "Close")

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if closePhase == .ready || (window == nil && !isClosing) { return .terminateNow }
        pendingTermination = true
        requestClose()
        return .terminateLater
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        requestClose()
        return false
    }

    // Even a clean note must leave the title-bar mouse-up handler before
    // closing. A held pen can still turn a clean note dirty.
    func requestClose() {
        guard !isClosing else { return }
        cancelRead()
        thumbnailQueue.cancelAllOperations()
        catalogAction = nil
        closePhase = .saving
        diagnostics.record("close-request")
        closeLog.notice("Close requested. Full screen: \(self.window.styleMask.contains(.fullScreen))")
        if !books.isEmpty { canvas.prepareForClose() }
        saveTimer?.invalidate()
        saveTimer = nil
        // Keep the run loop processing window lifecycle events while blocking
        // edits from the toolbar, keyboard and tablet during the final save.
        inputMonitor = NSEvent.addLocalMonitorForEvents(matching: [
            .leftMouseDown, .leftMouseDragged, .rightMouseDown, .rightMouseDragged,
            .otherMouseDown, .tabletPoint, .keyDown, .flagsChanged, .scrollWheel, .magnify
        ]) { _ in nil }
        // Avoid flashing a progress label on normal, short saves.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            guard let self, self.closePhase == .saving else { return }
            self.window.subtitle = "Đang lưu ghi chú…"
        }
        if !dirty.isEmpty && writing.isEmpty {
            autosave()
        } else {
            // Defer the full-screen transition until click tracking finishes.
            DispatchQueue.main.async { [weak self] in self?.advanceClose() }
        }
    }

    private func advanceClose() {
        guard closePhase == .saving || closePhase == .waitingForWindow else { return }
        // An in-flight autosave calls back here. If the tip added another
        // revision during close, submit that snapshot before changing Spaces.
        guard writing.isEmpty else { return }
        if !dirty.isEmpty {
            closePhase = .saving
            closeLog.notice("Writing final revision")
            autosave()
            return
        }
        closePhase = .waitingForWindow
        if changingFullScreen || window.styleMask.contains(.fullScreen) {
            if closeTimeout == nil {
                let timeout = DispatchWorkItem { [weak self] in self?.fullScreenExitFailed() }
                closeTimeout = timeout
                DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timeout)
            }
            guard !changingFullScreen else { return }
            changingFullScreen = true
            closeLog.notice("Leaving full screen")
            window.toggleFullScreen(nil)
            return
        }
        closePhase = .closingWindow
        stopCloseMonitoring()

        // Let AppKit release the main window and its system gesture target
        // before WindowServer has to clean up the process connection.
        let isReleased = { [weak window] in window == nil }
        autoreleasepool {
            // The file browser can retain its private AppKit window even
            // after dismissal. Drop cached popovers before app termination.
            for case let popover? in [browser, fileBrowser, palette] where popover.isShown {
                popover.animates = false
                popover.close()
            }
            browser = nil
            fileBrowser = nil
            palette = nil
            window.animationBehavior = .none
            window.acceptsMouseMovedEvents = false
            window.close()
            window = nil
        }
        // AppKit may retain the window through the current event or a
        // termination loop. Never block the run loop or wait indefinitely.
        let deadline = DispatchTime.now() + 0.25
        func finish() {
            if !isReleased() && DispatchTime.now() < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: finish)
                return
            }
            self.closePhase = .ready
            self.diagnostics.record("window-closed")
            self.closeLog.notice("Window closed. Released before termination: \(isReleased())")
            if self.pendingTermination { NSApp.reply(toApplicationShouldTerminate: true) }
            else { NSApp.terminate(nil) }
        }
        // Leave click tracking and drain the current autorelease pool first.
        // Only pay the retry delay if AppKit still holds the window.
        DispatchQueue.main.async(execute: finish)
    }

    private func stopCloseMonitoring() {
        closeTimeout?.cancel()
        closeTimeout = nil
        if let inputMonitor { NSEvent.removeMonitor(inputMonitor) }
        inputMonitor = nil
    }

    private func cancelClose(_ alert: NSAlert) {
        stopCloseMonitoring()
        canvas.resumeAfterCancelledClose()
        closePhase = .open
        window.subtitle = ""
        refresh()
        if pendingTermination {
            pendingTermination = false
            NSApp.reply(toApplicationShouldTerminate: false)
        }
        alert.beginSheetModal(for: window)
    }

    func windowWillEnterFullScreen(_ notification: Notification) { changingFullScreen = true }
    func windowWillExitFullScreen(_ notification: Notification) { changingFullScreen = true }
    func windowDidEnterFullScreen(_ notification: Notification) { fullScreenChanged() }
    func windowDidExitFullScreen(_ notification: Notification) { fullScreenChanged() }
    func windowDidFailToEnterFullScreen(_ window: NSWindow) { fullScreenChanged() }
    func windowDidFailToExitFullScreen(_ window: NSWindow) { fullScreenExitFailed() }

    private func fullScreenChanged() {
        changingFullScreen = false
        guard closePhase == .waitingForWindow else { return }
        // Let AppKit finish restoring the window before closing or toggling.
        DispatchQueue.main.async { [weak self] in self?.advanceClose() }
    }

    private func fullScreenExitFailed() {
        changingFullScreen = false
        guard closePhase == .waitingForWindow else { return }
        closeLog.error("Full screen transition failed or timed out")
        let alert = NSAlert()
        alert.messageText = "Không thể thoát toàn màn hình"
        alert.informativeText = "Ghi chú đã được lưu. Hãy thoát toàn màn hình bằng ⌃⌘F rồi đóng lại."
        cancelClose(alert)
    }

    func windowWillClose(_ notification: Notification) {
        // Accessing .shared creates the complete system picker on first use.
        if coloringPage != nil || coloringSlot != nil { NSColorPanel.shared.orderOut(nil) }
    }
    func windowDidBecomeKey(_ notification: Notification) {
        if !isClosing { desk.syncDocks() }
    }
    private func finishEditing() {
        canvas.finishPenContact()
        canvas.finishControlErase()
        canvas.finishRightDrag()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard !isClosing else { return }
        finishEditing()
        desk.syncDocks()
    }

    func applicationDidResignActive(_ notification: Notification) {
        guard !isClosing else { return }
        finishEditing()
        saveTimer?.invalidate()
        saveTimer = nil
        autosave()
    }

    private func configureControls() {
        libraryButton = desk.files.button(.symbol("folder"), "Quản lý tệp  ⌘O", 5) { [weak self] in self?.showFiles() }
        moreButton = desk.files.button(.symbol("ellipsis"), "Tệp, kiểu giấy và tùy chọn khác", 43) { [weak self] in self?.moreMenu() }
        undoButton = desk.actions.button(.symbol("arrow.uturn.backward"), "Hoàn tác  ⌘Z", 5) { [weak self] in self?.canvas.undo() }
        redoButton = desk.actions.button(.symbol("arrow.uturn.forward"), "Làm lại  ⇧⌘Z", 43) { [weak self] in self?.canvas.redo() }

        freeDrawButton = desk.freeDraw.button(.label("FREEDRAW"), "FREEDRAW", 4, 96) { [weak self] in
            self?.toggleFreeDraw()
        }

        desk.images.button(.symbol("camera.viewfinder"), "Chụp vùng màn hình  ⇧⌘S", 5) { [weak self] in self?.captureImage() }
        desk.images.button(.symbol("photo.badge.plus"), "Chèn ảnh từ tệp  ⌘I", 43) { [weak self] in self?.addImage() }
        desk.images.button(.symbol("doc.on.clipboard"), "Dán từ bảng nhớ tạm  ⌘V", 81) { [weak self] in self?.canvas.paste(nil) }
        canvas.imageError = { [weak self] error in self?.showError(error) }

        let nav = desk.navigation
        zoomButton = nav.button(.label("100%"), "Thu phóng · Fit ⌘1 · Fill ⌘2", 4, 58) { [weak self] in self?.zoomMenu() }
        nav.divider(65)
        previousButton = nav.button(.symbol("chevron.left"), "Trang trước  ⌘[", 69, 32) { [weak self] in self?.step(-1) }
        pageButton = nav.button(.label("1 / 1"), "Quản lý trang", 101, 64) { [weak self] in self?.showPages() }
        nextButton = nav.button(.symbol("chevron.right"), "Trang sau  ⌘]", 165, 32) { [weak self] in self?.step(1) }
        addPageButton = nav.button(.symbol("plus"), "Thêm trang  ⇧⌘N", 197, 36) { [weak self] in self?.newPage() }
        extentButton = nav.button(.label(""), "Xem toàn bộ vùng FREEDRAW  ⌘1", 69, 164) { [weak self] in
            self?.canvas.fit(true)
        }
        nav.divider(235)
        lockButton = nav.button(.symbol("lock.open"), "Khóa vị trí và mức thu phóng", 238, 36) { [weak self] in self?.togglePageLock() }

        let bar = desk.tools
        penButton = bar.button(.pen("pencil.tip"), "Bút viết", 4, 46) { [weak self] in
            guard let self else { return }
            if self.canvas.tool == self.penTool { self.penMenu() } else { self.choose(self.penTool) }
        }
        penButton.alternate = { [weak self] in self?.penMenu() }
        markerButton = bar.button(.symbol("highlighter"), "Bút highlight  H", 50) { [weak self] in self?.choose(.marker) }
        eraserButton = desk.editing.button(.symbol("eraser"), "Tẩy  E", 5) { [weak self] in self?.choose(.eraser) }
        eraserButton.alternate = { [weak self] in self?.choose(.eraser); self?.eraserMenu() }
        selectionButton = desk.editing.button(.symbol("rectangle.dashed"), "Chọn vùng  V / L", 43) { [weak self] in
            guard let self else { return }
            self.choose(self.selectionTool)
        }
        shapeButton = desk.shapes.button(.symbol("square.on.circle"), "Hình dạng  S", 4, 36) { [weak self] in
            self?.choose(.shape); self?.shapeMenu()
        }
        bar.divider(91)
        weightButton = bar.button(.weight(0), "Độ dày nét  ⌥1–5", 96) { [weak self] in self?.weightMenu() }
        for tool in Tool.allCases where tool.draws {
            let data = UserDefaults.standard.data(forKey: paletteKey(tool))
            palettes[tool] = InkPalette(tool: tool, saved: data)
        }
        for i in 0..<InkPalette.limit {
            let button = bar.button(.emptySwatch, "Ô màu", 135 + CGFloat(i)*34, 34) { [weak self] in
                self?.tapSlot(i)
            }
            button.doubleClicked = { [weak self] in self?.showPalette(at: i) }
            button.alternate = button.doubleClicked
            quickColors.append(button)
        }
        for mode in Eraser.allCases {
            let i = mode.rawValue
            let label = ["Cả nét", "Nhỏ", "Vừa", "Lớn"][i]
            eraserModes.append(bar.button(.option(label), mode.title + "  " + String(i+1), [95,148,191,234][i], i == 0 ? 53 : 43) { [weak self] in self?.setEraser(mode) })
        }
        for (i, mode) in [Tool.select, .lasso].enumerated() {
            selectionModes.append(bar.button(.option(i == 0 ? "Theo khung" : "Tự do"), mode.label, 96 + CGFloat(i)*90, 90) { [weak self] in self?.choose(mode) })
        }
        let defaults = UserDefaults.standard
        setShape(InkShape(rawValue: defaults.string(forKey: "lastShape") ?? "") ?? .rectangle)
        setEraser(Eraser(rawValue: defaults.integer(forKey: "eraserMode")) ?? .stroke)
    }

    func choose(_ tool: Tool) {
        if palette?.isShown == true { palette?.close() }
        canvas.finishControlErase()
        if tool != canvas.tool { canvas.tool = tool }
        else { updateToolControls(tool) }
        window.makeFirstResponder(canvas)
    }

    private func updateToolControls(_ tool: Tool) {
        stopEditingInk()
        if tool == penTool {
            penButton.face = .pen(tool.icon)
            let name = tool.label + "  " + tool.shortcut.uppercased() + " · Chọn đầu bút"
            penButton.toolTip = name
            penButton.setAccessibilityLabel(name)
        }
        if tool.selects {
            selectionTool = tool
            selectionButton.face = .symbol(tool.icon)
        }
        penButton.active = tool == penTool
        markerButton.active = tool == .marker
        eraserButton.active = tool == .eraser
        selectionButton.active = tool.selects
        shapeButton.active = tool == .shape
        weightButton.isHidden = !tool.draws
        refreshSwatches()
        for button in eraserModes { button.isHidden = tool != .eraser }
        for (i, button) in selectionModes.enumerated() {
            button.isHidden = !tool.selects
            button.active = tool == (i == 0 ? .select : .lasso)
        }
        if tool.draws {
            setWidth(sizes[tool] ?? 0)
        }
    }

    func setShape(_ shape: InkShape) {
        canvas.shape = shape
        let description = "Hình dạng (S) · " + shape.label
        shapeButton.toolTip = description
        shapeButton.setAccessibilityLabel(description)
        UserDefaults.standard.set(shape.rawValue, forKey: "lastShape")
    }

    func setEraser(_ mode: Eraser) {
        canvas.eraser = mode
        eraserButton.toolTip = mode.title + "  E · Giữ Ctrl và rê để tẩy"
        eraserButton.setAccessibilityLabel(mode.title)
        for (i, button) in eraserModes.enumerated() { button.active = i == mode.rawValue }
        UserDefaults.standard.set(mode.rawValue, forKey: "eraserMode")
    }

    func setWidth(_ i: Int) {
        guard canvas.tool.draws else { return }
        sizes[canvas.tool] = i
        canvas.width = canvas.tool.widths[i]
        weightButton.face = .weight(i)
        let label = "Độ dày nét · " + Double(canvas.width / 4).formatted() + " mm  (⌥1–5)"
        weightButton.toolTip = label
        weightButton.setAccessibilityLabel(label)
    }

    private func paletteKey(_ tool: Tool) -> String { "inkSlots." + tool.shortcut }

    private func savePalette() {
        guard let ink = palettes[canvas.tool], let data = try? JSONEncoder().encode(ink.slots) else { return }
        UserDefaults.standard.set(data, forKey: paletteKey(canvas.tool))
    }

    private func refreshSwatches() {
        let ink = palettes[canvas.tool]
        desk.tools.layoutSwatches(quickColors, count: ink?.slots.count ?? 0)
        guard let ink else { return }
        canvas.color = ink.color
        for (i, button) in quickColors.enumerated() where !button.isHidden {
            refreshSlot(i, ink)
        }
    }

    private func refreshSlot(_ i: Int, _ ink: InkPalette) {
        let button = quickColors[i]
        let hint: String
        if i == ink.slots.count {
            button.face = .symbol("plus")
            hint = "Thêm ô màu"
        } else if let rgb = ink.slots[i] {
            button.face = .swatch(rgb)
            let name = colors.firstIndex(of: rgb).map { names[$0] } ?? String(format: "#%06X", rgb)
            hint = name + "  \(i + 1) · Nhấp đúp để đổi màu"
        } else {
            button.face = .emptySwatch
            hint = "Ô trống · Bấm để chọn màu"
        }
        if button.toolTip != hint {
            button.toolTip = hint
            button.setAccessibilityLabel(hint)
        }
        button.active = ink.selected == i
    }

    private func tapSlot(_ i: Int) {
        guard let ink = palettes[canvas.tool] else { return }
        stopEditingInk()
        if i == ink.slots.count && i < InkPalette.limit {
            palettes[canvas.tool]?.add()
            savePalette()
            refreshSwatches()
            // Recenter before positioning the popover over its new slot.
            desk.layoutSubtreeIfNeeded()
            showPalette(at: i)
        } else if ink.slots.indices.contains(i) {
            guard let rgb = ink.slots[i] else { showPalette(at: i); return }
            guard ink.selected != i else { return }
            palettes[canvas.tool]?.select(i)
            canvas.color = rgb
            quickColors[ink.selected].active = false
            quickColors[i].active = true
            window.makeFirstResponder(canvas)
        }
    }

    private func replaceSlot(_ i: Int, with rgb: Int) {
        guard var ink = palettes[canvas.tool], ink.slots.indices.contains(i),
              ink.selected != i || ink.slots[i] != rgb else { return }
        if ink.selected != i { quickColors[ink.selected].active = false }
        ink.replace(i, with: rgb)
        palettes[canvas.tool] = ink
        canvas.color = ink.color
        refreshSlot(i, ink)
        savePalette()
    }

    func shapeMenu() {
        if desk.hiddenControls { desk.hiddenControls = false }
        desk.layoutSubtreeIfNeeded()
        let popover = NSPopover()
        let picker = ShapePicker(selected: canvas.shape) { [weak self, weak popover] shape in
            guard let self else { return }
            self.setShape(shape)
            popover?.close()
            self.window.makeFirstResponder(self.canvas)
        }
        let controller = NSViewController()
        controller.view = picker
        controller.preferredContentSize = picker.bounds.size
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.appearance = desk.shapes.effectiveAppearance
        popover.delegate = self
        palette = popover
        desk.showingShapes = true
        popover.show(relativeTo: shapeButton.bounds, of: shapeButton, preferredEdge: .maxY)
        picker.window?.makeFirstResponder(picker)
    }

    func popoverWillClose(_ notification: Notification) {
        desk.showingShapes = false
    }

    private func showPalette(at index: Int) {
        guard let ink = palettes[canvas.tool], ink.slots.indices.contains(index) else { return }
        stopEditingInk()
        palette?.close()
        let popover = NSPopover()
        let controller = NSViewController()
        let panel = NSView(frame: CGRect(x: 0, y: 0, width: 258, height: 126))
        for (i, color) in colors.enumerated() {
            let rect = NSRect(x: 10+(i%7)*34, y: 82-(i/7)*35, width: 34, height: 34)
            let swatch = Control(.swatch(color), hint: names[i], frame: rect) { [weak self] in
                guard let self else { return }
                self.palette?.close()
                self.replaceSlot(index, with: color)
                self.window.makeFirstResponder(self.canvas)
            }
            swatch.active = color == ink.slots[index]
            panel.addSubview(swatch)
        }
        let custom = NSButton(title: "Màu tùy chỉnh…", target: self, action: #selector(customInk(_:)))
        custom.tag = index
        custom.bezelStyle = .rounded
        custom.frame = CGRect(x: 44, y: 8, width: index >= 3 ? 118 : 205, height: 32)
        panel.addSubview(custom)
        if index >= 3 {
            let remove = NSButton(title: "Xóa ô", target: self, action: #selector(removeSlot(_:)))
            remove.tag = index
            remove.bezelStyle = .rounded
            remove.frame = CGRect(x: 165, y: 8, width: 84, height: 32)
            panel.addSubview(remove)
        }
        controller.view = panel
        controller.preferredContentSize = panel.bounds.size
        popover.contentViewController = controller
        popover.behavior = .transient
        palette = popover
        let anchor = quickColors[index]
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
    }

    @objc private func removeSlot(_ sender: NSButton) {
        palette?.close()
        palettes[canvas.tool]?.remove(sender.tag)
        savePalette()
        refreshSwatches()
        window.makeFirstResponder(canvas)
    }

    private var coloringSlot: Int?

    private func stopEditingInk() {
        guard coloringSlot != nil else { return }
        coloringSlot = nil
        NSColorPanel.shared.orderOut(nil)
    }

    @objc private func customInk(_ sender: NSButton) {
        guard let ink = palettes[canvas.tool], ink.slots.indices.contains(sender.tag) else { return }
        palette?.close()
        window.makeFirstResponder(canvas)
        showColorPanel(title: "Màu bút", rgb: ink.slots[sender.tag] ?? ink.color, slot: sender.tag)
    }

    private var coloringPage: UUID?

    private var coloringRules: Paper?

    func choosePaperColor() {
        showColorPanel(title: "Màu nền giấy", rgb: canvas.sheet.paperRGB, page: canvas.pageID)
    }
    func chooseRuleColor() {
        let sheet = canvas.sheet
        let visible = sheet.ruleColor
        showColorPanel(title: "Màu đường kẻ", rgb: visible.rgb,
                       page: canvas.pageID, rules: sheet.paper)
    }

    private func showColorPanel(title: String, rgb: Int, page: UUID? = nil, rules: Paper? = nil, slot: Int? = nil) {
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        coloringSlot = slot
        coloringPage = page
        coloringRules = rules
        panel.title = title
        panel.isContinuous = page == nil
        panel.showsAlpha = false
        panel.color = NSColor(rgb: rgb)
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        panel.orderFront(nil)
    }
    @objc private func colorChanged(_ sender: NSColorPanel) {
        guard !isClosing else { return }
        if let coloringPage {
            guard coloringPage == canvas.pageID else { return }
            if let coloringRules {
                guard coloringRules == canvas.sheet.paper else { return }
                canvas.changeRuling { $0.color = sender.color.rgb }
            } else {
                canvas.changePaperColor(sender.color.rgb)
            }
        } else if let coloringSlot {
            replaceSlot(coloringSlot, with: sender.color.rgb)
        }
    }

    private func updateZoom() {
        let percent = canvas.scale * 100
        zoomButton.face = .label(percent < 1 ? String(format: "%.1f%%", percent) : "\(Int(percent.rounded()))%")
    }
    private func togglePageLock() {
        canvas.setLocked(!canvas.isLocked)
        refresh()
        window.makeFirstResponder(canvas)
    }

    private func refreshExtent() {
        guard let rect = canvas.sheet.freeDrawBounds else { return }
        let size = String(format: "%.0f × %.0f px", rect.width, rect.height)
        guard extentButton.face != .label(size) else { return }
        extentButton.face = .label(size)
        extentButton.setAccessibilityLabel("FREEDRAW · " + size + " · Xem toàn bộ")
    }

    private func refresh() {
        let free = current.isFreeDraw
        freeDrawButton.active = free
        let hint = free ? "FREEDRAW · Quay lại tệp thường" : "Mở FREEDRAW · Một trang tự mở rộng"
        freeDrawButton.toolTip = hint
        freeDrawButton.setAccessibilityLabel(hint)
        for control in [previousButton!, pageButton!, nextButton!, addPageButton!] { control.isHidden = free }
        extentButton.isHidden = !free
        extentButton.isEnabled = !canvas.isLocked
        pagesMenu?.items.forEach { $0.isEnabled = !free }
        refreshExtent()
        desk.matchPaper(canvas.sheet.paperRGB)
        let locked = canvas.isLocked
        lockButton.face = .symbol(locked ? "lock.fill" : "lock.open")
        lockButton.active = locked
        let action = locked ? "Mở khóa vị trí và mức thu phóng" : "Khóa vị trí và mức thu phóng"
        lockButton.toolTip = action
        lockButton.setAccessibilityLabel(action)
        refreshEditing()
        zoomButton.isEnabled = !locked
        previousButton.isEnabled = !locked && index > 0
        nextButton.isEnabled = !locked && index + 1 < current.pages.count
        let count = "\(index+1) / \(current.pages.count)"
        pageButton.face = .label(count)
        pageButton.setAccessibilityLabel("Quản lý trang " + count)
        window.title = current.title
    }

    private func refreshEditing() {
        if undoButton.isEnabled != canvas.history.canUndo { undoButton.isEnabled = canvas.history.canUndo }
        if redoButton.isEnabled != canvas.history.canRedo { redoButton.isEnabled = canvas.history.canRedo }
    }

    private func edited(_ stroke: Mark?) {
        let resized = current.pages[index].sheet.freeDrawBounds != canvas.sheet.freeDrawBounds
        current.pages[index].sheet = canvas.sheet
        if let stroke, automaticPages, current.continueWriting(after: index, stroke: stroke) {
            canvas.didAppendPage(current.pages[index+1])
            refresh()
        } else if stroke != nil {
            if resized { refreshExtent() }
            refreshEditing()
        } else {
            refresh()
        }
        histories[canvas.pageID] = canvas.history
        markModified()
    }

    private func markModified() {
        current.modified = Date()
        books[bookIndex] = BookInfo(current, url: books[bookIndex].url)
        dirty[current.id] = UUID()
        scheduleSave()
    }

    private func scheduleSave() {
        guard !isClosing, saveTimer == nil, writing[current.id] == nil else { return }
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.autosave()
        }
    }

    private func autosave() {
        saveTimer?.invalidate()
        saveTimer = nil
        for (id, revision) in dirty where writing[id] == nil {
            let book: Notebook = id == current.id ? current : pending[id]!
            writing[id] = revision
            writer.submit(book, to: library, revision: revision, final: isClosing) { [weak self] result in
                guard let self, self.writing[id] == revision else { return }
                self.writing[id] = nil
                if self.dirty[id] == revision {
                    switch result {
                    case .success:
                        self.dirty[id] = nil
                        if let saved = self.pending.removeValue(forKey: id) {
                            self.recent.setObject(CachedNotebook(saved), forKey: id as NSUUID)
                        }
                    case .failure(let error):
                        let alert = NSAlert(error: error)
                        if let info = self.books.first(where: { $0.id == id }) {
                            alert.messageText = "Không lưu được “" + info.title + "”"
                        }
                        if self.isClosing { self.cancelClose(alert) }
                        else { alert.beginSheetModal(for: self.window) }
                        return
                    }
                } else if self.dirty[id] != nil && !self.isClosing {
                    // Another stroke arrived during this write. Never drop
                    // the newer snapshot, even if its file is no longer active.
                    if id == self.current.id { self.scheduleSave() }
                    else { self.autosave() }
                }
                if self.isClosing { self.advanceClose() }
            }
        }
    }

    private func leaveCurrentBook() {
        finishEditing()
        let id = current.id
        if dirty[id] != nil {
            pending[id] = current
            autosave()
        } else {
            recent.setObject(CachedNotebook(current), forKey: id as NSUUID)
        }
    }

    func cachedBook(_ id: UUID) -> Notebook? {
        if id == current.id { return current }
        return pending[id] ?? recent.object(forKey: id as NSUUID)?.book
    }

    func rememberPreview(_ book: Notebook, for info: BookInfo) {
        guard book.id != current.id, pending[book.id] == nil, book.modified == info.modified,
              books.contains(where: { $0.id == info.id && $0.modified == info.modified }) else { return }
        recent.setObject(CachedNotebook(book), forKey: book.id as NSUUID)
    }

    func cancelRead(switchOnly: Bool = false) {
        guard let request = readRequest, !switchOnly || readingForSwitch else { return }
        request.cancel()
        readRequest = nil
        if !window.subtitle.isEmpty { window.subtitle = "" }
    }

    // Only the latest selection may change the active document. Keep the
    // outgoing canvas editable until the selected notebook is actually ready.
    private func withBook(_ i: Int, switching: Bool = false, perform: @escaping (Notebook) -> Void) {
        guard !isClosing, books.indices.contains(i), let library else { return }
        cancelRead()
        let info = books[i]
        let known = cachedBook(info.id)
        let pageID = lastPage[info.id]
        let viewport = canvas.bounds.size
        let backing = window.backingScaleFactor
        let prepared = switching && info.id != current.id ? canvas.prepareSwitch(to: info.id) : nil
        if let known, prepared == nil || !known.needsPreparation(pageID) {
            perform(known)
            return
        }
        let request = BlockOperation()
        readRequest = request
        readingForSwitch = switching
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self, weak request] in
            guard let self, let request, self.readRequest === request else { return }
            self.window.subtitle = "Đang mở “" + info.title + "”…"
        }
        request.addExecutionBlock { [weak self, weak request] in
            guard let request, !request.isCancelled else { return }
            let result = Result { try known ?? library.read(info) }
            if !request.isCancelled, let prepared, case .success(let book) = result, book.needsPreparation(pageID) {
                book.prepare(pageID, in: prepared, viewport: viewport, backing: backing)
            }
            guard !request.isCancelled else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.readRequest === request, !self.isClosing else { return }
                self.readRequest = nil
                if !self.window.subtitle.isEmpty { self.window.subtitle = "" }
                guard self.books.indices.contains(i), self.books[i].id == info.id else { return }
                switch result {
                case .success(let book):
                    if let prepared { self.canvas.installPreparedTiles(prepared, for: info.id) }
                    perform(book)
                case .failure(let error): NSAlert(error: error).beginSheetModal(for: self.window)
                }
            }
        }
        reader.addOperation(request)
    }

    private func display(_ file: Int, page: Int) {
        if browser?.isShown == true { closeBrowser() }
        bookIndex = file
        UserDefaults.standard.set(current.id.uuidString, forKey: "currentBook")
        UserDefaults.standard.set(current.id.uuidString, forKey: current.isFreeDraw ? "lastFreeDraw" : "lastPagedBook")
        canvas.load(current, at: page, reuseTiles: true)
        trackPage(page)
        window.makeFirstResponder(canvas)
    }

    private func trackPage(_ page: Int) {
        if let coloringPage, coloringPage != canvas.pageID {
            NSColorPanel.shared.orderOut(nil)
        }
        index = page
        lastPage[current.id] = canvas.pageID
        UserDefaults.standard.set(canvas.pageID.uuidString, forKey: "currentPage")
        refresh()
    }

    func openBook(_ i: Int) {
        withBook(i, switching: true) { [weak self] book in
            guard let self, self.current.id != book.id else { return }
            self.leaveCurrentBook()
            self.pending[book.id] = nil
            self.recent.removeObject(forKey: book.id as NSUUID)
            self.current = book
            let page = book.initialPage(self.lastPage[book.id])
            self.display(i, page: page)
        }
    }

    func openPage(_ i: Int) {
        guard current.pages.indices.contains(i) else { return }
        if browser?.isShown == true { closeBrowser() }
        canvas.jump(to: i)
        window.makeFirstResponder(canvas)
    }

    func step(_ delta: Int) { if !canvas.isLocked { openPage(index + delta) } }

    func uniqueTitle(_ base: String) -> String {
        var title = base, number = 1
        while books.contains(where: { $0.title == title }) {
            title = base + " " + String(number)
            number += 1
        }
        return title
    }

    private func activateNew(_ book: Notebook) {
        cancelRead()
        leaveCurrentBook()
        current = book
        books.insert(library.info(book), at: 0)
        display(0, page: 0)
        choose(.pen)
    }

    func toggleFreeDraw() {
        if deferUntilLibraryLoaded({ $0.toggleFreeDraw() }) { return }
        let target = !current.isFreeDraw
        let last = UserDefaults.standard.string(forKey: target ? "lastFreeDraw" : "lastPagedBook")
        if let i = books.firstIndex(where: { $0.isFreeDraw == target && $0.id.uuidString == last })
            ?? books.firstIndex(where: { $0.isFreeDraw == target }) {
            openBook(i)
        } else if target {
            newFreeDraw()
        } else {
            newBook()
        }
    }

    func newFreeDraw() {
        if deferUntilLibraryLoaded({ $0.newFreeDraw() }) { return }
        guard !isClosing else { return }
        let book = Notebook.freeDraw(title: uniqueTitle("FREEDRAW"))
        do {
            try library.save(book)
            activateNew(book)
        } catch { showError(error) }
    }

    func newBook() {
        if deferUntilLibraryLoaded({ $0.newBook() }) { return }
        guard !isClosing else { return }
        var n = books.count + 1
        while books.contains(where: { $0.title == "Ghi chú \(n)" }) { n += 1 }
        let book = Notebook(Page(title: "Ghi chú \(n)", format: defaultPaperFormat))
        do {
            try library.save(book)
            activateNew(book)
        } catch { showError(error) }
    }

    func duplicateBook(_ i: Int) {
        if deferUntilLibraryLoaded({ $0.duplicateBook(i) }) { return }
        finishEditing()
        withBook(i) { [weak self] book in
            guard let self else { return }
            do {
                let copy = try self.library.duplicate(book, title: self.uniqueTitle(book.title + " (bản sao)"))
                self.activateNew(copy)
            } catch { self.showError(error) }
        }
    }

    func enterMeasurement(_ title: String, unit: String, current: CGFloat,
                          range: ClosedRange<CGFloat>, apply: (CGFloat) -> Void) {
        var value = Double(current).formatted()
        let limits = Double(range.lowerBound).formatted() + "–" + Double(range.upperBound).formatted()
        while let input = prompt(title + " (" + limits + " " + unit + ")", value: value) {
            if let number = Double(input.replacingOccurrences(of: ",", with: ".")), range.contains(number) {
                apply(number)
                return
            }
            NSSound.beep()
            value = input
        }
    }

    private func prompt(_ message: String, value: String) -> String? {
        let alert = NSAlert()
        alert.messageText = message
        let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 310, height: 26))
        field.stringValue = value
        alert.accessoryView = field
        alert.addButton(withTitle: "Lưu")
        alert.addButton(withTitle: "Hủy").keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : String(name.prefix(100))
    }

    private func update(_ i: Int, change: @escaping (inout Notebook) -> Void) {
        finishEditing()
        withBook(i) { [weak self] original in
            guard let self else { return }
            var book = original
            change(&book)
            book.modified = Date()
            self.books[i] = self.library.info(book)
            if self.current.id == book.id {
                self.current = book
                self.refresh()
            } else {
                self.pending[book.id] = book
                self.recent.removeObject(forKey: book.id as NSUUID)
            }
            self.dirty[book.id] = UUID()
            self.autosave()
        }
    }

    func rename(_ i: Int) {
        guard let name = prompt("Đổi tên tệp", value: books[i].title) else { return }
        update(i) { $0.title = name }
    }

    func moveBook(_ i: Int, folder: String?) {
        update(i) { $0.folder = folder }
    }

    func makeFolder(_ i: Int) {
        if let name = prompt("Tạo thư mục và chuyển tệp vào", value: "") { moveBook(i, folder: name) }
    }

    private func confirm(_ question: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = question
        alert.addButton(withTitle: "Hủy")
        alert.addButton(withTitle: button).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    func trashBook(_ i: Int) {
        if deferUntilLibraryLoaded({ $0.trashBook(i) }) { return }
        guard !isClosing, confirm("Chuyển “\(books[i].title)” và toàn bộ \(books[i].pageCount) trang vào Thùng rác?", button: "Chuyển vào Thùng rác") else { return }
        withBook(i) { [weak self] removed in
            guard let self else { return }
            if self.bookIndex == i && self.books.count > 1 {
                self.withBook(i == 0 ? 1 : 0) { replacement in
                    self.removeBook(i, removed: removed, replacement: replacement)
                }
            } else { self.removeBook(i, removed: removed, replacement: nil) }
        }
    }

    private func removeBook(_ i: Int, removed: Notebook, replacement: Notebook?) {
        finishEditing()
        let id = removed.id
        do {
            // Deletion alone requires a barrier: no queued save may recreate
            // the file after it has been moved to Trash.
            if let revision = dirty[id], let latest = cachedBook(id) {
                try writer.flush(latest, to: library, revision: revision)
                dirty[id] = nil
                writing[id] = nil
            }
            var next = replacement
            if books.count == 1 {
                let blank = Notebook(Page(title: "Ghi chú 1", format: defaultPaperFormat))
                try library.save(blank)
                books.append(library.info(blank))
                next = blank
            }
            try library.trash(removed)
            books.remove(at: i)
            recent.removeObject(forKey: id as NSUUID)
            pending[id] = nil
            lastPage[id] = nil
            removed.pages.forEach { histories.removeValue(forKey: $0.id) }
            if bookIndex == i, let next {
                current = next
                pending[next.id] = nil
                recent.removeObject(forKey: next.id as NSUUID)
                display(0, page: 0)
            } else if bookIndex > i { bookIndex -= 1 }
        } catch { showError(error) }
    }

    func newPage() { insertPage(after: index) }

    // Use the same serialized autosave as handwritten edits. Inserting or
    // reordering pages must not encode the whole notebook on the UI thread.
    private func editPages(_ change: (inout Notebook) -> Int) {
        guard !current.isFreeDraw else { return }
        canvas.finishControlErase()
        canvas.finishRightDrag()
        let target = change(&current)
        markModified()
        display(bookIndex, page: target)
    }

    func insertPage(after i: Int, copy: Bool = false) {
        guard current.pages.indices.contains(i) else { return }
        editPages { book in
            book.insert(after: i, copy: copy)
            return i + 1
        }
    }

    func movePage(_ i: Int, by delta: Int) {
        guard current.pages.indices.contains(i), current.pages.indices.contains(i + delta) else { return }
        editPages { book in
            book.pages.swapAt(i, i + delta)
            return i + delta
        }
    }

    func deletePage(_ i: Int) {
        guard current.pages.indices.contains(i), current.pages.count > 1,
              confirm("Xóa vĩnh viễn trang \(i+1) của “\(current.title)”?", button: "Xóa trang") else { return }
        let removed = current.pages[i].id
        let activeID = canvas.pageID
        editPages { book in
            book.remove(at: i)
            return book.pages.firstIndex { $0.id == activeID } ?? min(i, book.pages.count-1)
        }
        histories.removeValue(forKey: removed)
    }

    func clearPage() {
        guard !canvas.sheet.items.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Xóa nội dung trang?"
        alert.informativeText = "Tất cả nét viết và ảnh trên trang này sẽ được xóa. Bạn có thể hoàn tác bằng ⌘Z."
        alert.addButton(withTitle: "Xóa nội dung").hasDestructiveAction = true
        alert.addButton(withTitle: "Hủy").keyEquivalent = "\u{1b}"
        if alert.runModal() == .alertFirstButtonReturn { canvas.clear() }
    }

    func addImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        canvas.importImage(.file(url))
    }

    func captureImage() {
        guard !capturing, !isClosing else { return }
        let page = canvas.pageID
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        capturing = true
        NSApp.hide(nil)
        // The system picker handles multiple displays, window selection and
        // Escape. A private destination leaves the user's clipboard intact.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.2) { [weak self] in
            let result = Result { () throws -> Data? in
                defer { try? FileManager.default.removeItem(at: url) }
                let picker = Process()
                picker.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                picker.arguments = ["-i", "-x", "-d", "-t", "png", url.path]
                try picker.run()
                picker.waitUntilExit()
                guard picker.terminationStatus == 0, FileManager.default.fileExists(atPath: url.path) else { return nil }
                return try Data(contentsOf: url)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.capturing = false
                guard !self.isClosing else { return }
                NSApp.unhide(nil)
                NSApp.activate(ignoringOtherApps: true)
                self.window.makeKeyAndOrderFront(nil)
                self.window.makeFirstResponder(self.canvas)
                do {
                    if let data = try result.get(), self.canvas.pageID == page {
                        self.canvas.importImage(.bytes(data))
                    }
                } catch { self.showError(error) }
            }
        }
    }

    func importPDF() {
        if deferUntilLibraryLoaded({ $0.importPDF() }) { return }
        guard !isClosing else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.prompt = "Nhập PDF"
        panel.message = "Tạo tệp ghi chú mới từ tất cả các trang PDF"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let title = uniqueTitle(url.deletingPathExtension().lastPathComponent)
            let imported = try library.importPDF(url, title: title)
            activateNew(imported)
        } catch { showError(error) }
    }

    func export() { exportBook(bookIndex) }

    func exportBook(_ i: Int) {
        finishEditing()
        withBook(i) { [weak self] book in self?.exportDocument(book) }
    }

    private func exportDocument(_ book: Notebook) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.prompt = "Xuất PDF"
        panel.message = "Xuất toàn bộ \(book.pages.count) trang"
        panel.nameFieldStringValue = book.title.replacingOccurrences(of: "/", with: "-") + ".pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let renderer = Renderer()
            renderer.source = book.source
            try renderer.export(book.pages.map(\.sheet), to: url)
        } catch { showError(error) }
    }

    func showError(_ error: Error) { NSAlert(error: error).runModal() }
}

// Same initial width/fill geometry used by Canvas.load. Only the opening
// page is warmed. A later resize or zoom selects a different resolution.
private extension Notebook {
    func initialPage(_ pageID: UUID?) -> Int {
        guard let pageID else { return 0 }
        return pages.firstIndex { $0.id == pageID } ?? 0
    }

    func needsPreparation(_ pageID: UUID?) -> Bool {
        let sheet = pages[initialPage(pageID)].sheet
        if sheet.deferredItems?.isPending == true { return true }
        return sheet.items.count >= 512 || sheet.background != nil || sheet.items.contains {
            if case .image = $0 { return true }
            return false
        }
    }

    func prepare(_ pageID: UUID?, in tiles: PageTiles, viewport: CGSize, backing: CGFloat) {
        let i = initialPage(pageID)
        let sheet = pages[i].sheet
        let rect = sheet.pageBounds
        guard viewport.width > 0, viewport.height > 0 else { return }
        let scale = sheet.isScreen || sheet.isFreeDraw
            ? max(0.001, min(viewport.width/rect.width, viewport.height/rect.height))
            : max(0.1, viewport.width * 0.9 / rect.width)
        let w = viewport.width/scale, h = viewport.height/scale
        let area = CGRect(x: rect.midX - w/2, y: rect.minY - max(0, h-rect.height)/2,
                          width: w, height: h)
        let renderer = Renderer()
        renderer.source = source
        tiles.prepare(sheet, page: i, renderer: renderer, scale: scale,
                      area: area.insetBy(dx: -1/scale, dy: -1/scale), backing: backing)
    }
}
