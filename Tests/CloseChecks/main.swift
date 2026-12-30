import AppKit

// Opt-in AppKit integration checks. Only this process receives synthetic pen
// samples. Use a separate defaults domain and a fresh temporary notebook.
let scenario = CommandLine.arguments[1]
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let app = NSApplication.shared
let center = NotificationCenter.default
var leftFullScreen = false
var closeCount = 0
var closed: Bool { closeCount > 0 }
weak var closingWindow: NSWindow?
let noPen = scenario == "dense-idle" || scenario == "clean-red" || scenario == "full-exit-red"
var expected: Sheet?
var retried = false
var savedCounts: [UUID: Int] = [:]
let fullScreen = scenario.hasPrefix("full")
let denseStrokes = 3000
var restored = Notebook(Page(title: "Last file"))
if scenario == "dense-close" || scenario == "dense-idle" || scenario == "opening-close" {
    let library = try Library(directory: directory)
    for j in 0..<denseStrokes {
        let x = CGFloat(j % 50 * 16 + 10), y = CGFloat(j / 50 * 16 + 20)
        var stroke = Mark(at: CGPoint(x: x, y: y), width: 2, color: 0, highlight: false)
        for i in 1...32 {
            stroke.append(CGPoint(x: x + CGFloat(i) * 0.4, y: y + sin(CGFloat(i) * 0.3) * 5))
        }
        restored.pages[0].sheet.items.append(.ink(stroke))
    }
    try library.save(restored)
    let defaults = UserDefaults.standard
    defaults.set(restored.id.uuidString, forKey: "currentBook")
    defaults.set(restored.pages[0].id.uuidString, forKey: "currentPage")
} else if ["restore", "loading", "latest", "browser"].contains(scenario) {
    let library = try Library(directory: directory)
    restored.insert(after: 0)
    try library.save(restored)
    let board = Notebook.freeDraw(title: "Existing board")
    try library.save(board)
    let defaults = UserDefaults.standard
    defaults.set(restored.id.uuidString, forKey: "currentBook")
    defaults.set(restored.pages[1].id.uuidString, forKey: "currentPage")
    defaults.set(board.id.uuidString, forKey: "lastFreeDraw")
}
let editor = AppDelegate(pagesDirectory: directory)
func fail(_ reason: String) -> Never {
    fputs("FAILED \(scenario): \(reason)\n", stderr)
    _exit(1)
}
func later(_ delay: TimeInterval, _ action: @escaping () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: action)
}
func whenEditable(_ action: @escaping () -> Void) {
    guard !editor.isClosing else { return }
    if let window = editor.window, window.isVisible, !editor.books.isEmpty,
       editor.current.id == restored.id, window.contentView === editor.desk,
       editor.canvas.pageID == restored.pages[0].id, !editor.canvas.bounds.isEmpty {
        action()
        return
    }
    later(0.002) { whenEditable(action) }
}
func drawWithoutLift() {
    let canvas = editor.canvas
    let p = canvas.convert(CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY), to: nil)
    // Deliver a direct tablet contact, never post CGEvents to the system.
    for dx: CGFloat in [0, 10, 18] {
        let pos = CGPoint(x: p.x + dx, y: NSScreen.screens[0].frame.maxY - p.y)
        let event = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                            mouseCursorPosition: pos, mouseButton: .left)!
        event.flags = [] // Ignore modifier keys held during the synthetic contact.
        event.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        event.type = .tabletPointer
        event.setIntegerValueField(.tabletEventPointButtons, value: 1)
        event.setDoubleValueField(.tabletEventPointPressure, value: 0.4)
        canvas.tabletPoint(with: NSEvent(cgEvent: event)!)
    }
}
func assertSaved() {
    if scenario == "opening-close" {
        let books = try! Library(directory: directory).load()
        guard editor.books.isEmpty, books.count == 1, books[0].id == restored.id,
              books[0].pages[0].sheet == restored.pages[0].sheet else {
            fail("Quit during launch changed the saved note or installed a late read")
        }
        return
    }
    if scenario.hasSuffix("quit") { expected = editor.canvas.sheet }
    let all = try! editor.library.load()
    for (id, count) in savedCounts {
        guard all.first(where: { $0.id == id })?.pages[0].sheet.items.count == count else {
            fail("Missing edits in a background note")
        }
    }
    let book = all.first { $0.id == editor.current.id }
    guard let expected, noPen || !expected.items.isEmpty, book?.pages[editor.index].sheet == expected else {
        fail("Persisted sheet differs from the final canvas")
    }
}
func closeEditor() {
    guard let window = editor.window else { fail("No window") }
    if noPen {
        guard !window.styleMask.contains(.fullScreen), !editor.isClosing else { fail("Not in windowed mode") }
        expected = editor.canvas.sheet
        window.standardWindowButton(.closeButton)!.performClick(nil)
        guard editor.isClosing, window.isVisible, !closed else { fail("Closed during click tracking") }
        return
    }
    if scenario == "browser" {
        func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
            if let match = view as? T { return match }
            for child in view.subviews {
                if let match = find(type, in: child) { return match }
            }
            return nil
        }
        editor.showFiles()
        later(0.25) {
            guard let view = editor.browser?.contentViewController?.view,
                  let search = find(NSSearchField.self, in: view),
                  let table = find(NSTableView.self, in: view), table.numberOfRows == 2
            else { fail("Library did not refresh") }
            search.stringValue = "board"
            search.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: search))
            guard table.numberOfRows == 1,
                  let row = table.view(atColumn: 0, row: 0, makeIfNecessary: true),
                  let open = row.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.image == nil }),
                  open.tag == 1 else { fail("Search or row target") }
            open.performClick(nil)
            later(0.25) {
                guard editor.current.isFreeDraw else { fail("Wrong search result opened") }
                editor.showFiles()
                guard let reopened = editor.browser?.contentViewController?.view,
                      find(NSTableView.self, in: reopened)?.numberOfRows == 2,
                      find(NSSearchField.self, in: reopened)?.stringValue == ""
                else { fail("Stale browser filter") }
                editor.closeBrowser()
                drawWithoutLift()
                window.performClose(nil)
                expected = editor.canvas.sheet
            }
        }
        return
    }
    if scenario == "latest" {
        editor.deferUntilLibraryLoaded { app in
            guard app.books.count == 2 else { fail("Incomplete catalog") }
            app.openBook(1)
            app.openBook(0)
            later(0.15) {
                guard app.current.id == restored.id, app.index == 1 else { fail("Stale selection took over") }
                drawWithoutLift()
                window.performClose(nil)
                expected = app.canvas.sheet
            }
        }
        return
    }
    if scenario == "switches" {
        let first = editor.current.id
        drawWithoutLift()
        editor.newBook()
        let second = editor.current.id
        // No callback can run while these calls are on the same stack. The
        // writer must keep both files until the last revision of each saves.
        for i in 0..<12 {
            let before = editor.current.id
            drawWithoutLift()
            editor.openBook(i % 2 == 0 ? 1 : 0)
            guard editor.current.id != before else { fail("Switch lost") }
        }
        savedCounts = [first: 7, second: 6]
        guard editor.canvas.sheet.items.count == 6 else { fail("Read stale disk state while saving") }
        expected = editor.canvas.sheet
        window.performClose(nil)
        return
    }
    if scenario == "dense-close" {
        guard editor.current.id == restored.id, editor.index == 0,
              editor.canvas.sheet.items.count == denseStrokes else {
            fail("Dense book was not restored")
        }
        drawWithoutLift()
        window.performClose(nil)
        guard editor.isClosing, window.isVisible, !closed else {
            fail("Expected deferred close")
        }
        _ = editor.windowShouldClose(window)
        expected = editor.canvas.sheet
        guard expected?.items.count == denseStrokes + 1,
              case .ink(let stroke) = expected?.items.last, stroke.points.count >= 2 else {
            fail("Missing last pen stroke")
        }
        return
    }
    if scenario == "restore" || scenario == "loading" {
        guard editor.current.id == restored.id, editor.index == 1, editor.books.count == 1 else {
            fail("Wrong initial notebook, page or eager library read")
        }
        editor.toggleFreeDraw()
        drawWithoutLift()
        if scenario == "loading" {
            window.performClose(nil)
            expected = editor.canvas.sheet
            return
        }
        later(0.35) {
            guard editor.current.isFreeDraw, editor.books.count == 2 else { fail("Deferred mode switch") }
            editor.toggleFreeDraw()
            guard editor.current.id == restored.id, editor.index == 1, editor.canvas.sheet.items.count == 1
            else { fail("Background read replaced active edits") }
            expected = editor.canvas.sheet
            window.performClose(nil)
        }
        return
    }
    if scenario == "freedraw" {
        editor.newPage()
        let normal = editor.current
        editor.freeDrawButton.performClick(nil)
        let boardID = editor.current.id
        guard editor.current.isFreeDraw, editor.freeDrawButton.active, editor.pageButton.isHidden,
              editor.pagesMenu?.items.allSatisfy({ !$0.isEnabled }) == true,
              editor.canvas.sheet.size == Sheet.freeDrawUnit else { fail("FREEDRAW controls") }
        editor.newPage()
        editor.insertPage(after: 0, copy: true)
        editor.showPages()
        guard editor.current.pages.count == 1, editor.browser == nil else { fail("Unexpected extra page") }
        let canvas = editor.canvas
        canvas.scroll(by: CGPoint(x: 120, y: 0))
        let anchor = canvas.offset
        func event(_ kind: NSEvent.EventType, _ x: CGFloat) -> NSEvent {
            let point = canvas.convert(anchor + CGPoint(x: x, y: 400) * canvas.scale, to: nil)
            return NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        canvas.mouseDown(with: event(.leftMouseDown, 40))
        canvas.mouseUp(with: event(.leftMouseUp, -40))
        let expanded = canvas.sheet
        guard expanded.pageBounds.minX == -1920, editor.current.pages[0].sheet == expanded else {
            fail("Expansion missing from active note")
        }
        editor.freeDrawButton.performClick(nil)
        guard editor.current.id == normal.id, editor.index == 1, !editor.pageButton.isHidden,
              editor.current.pages.count == 2 else { fail("Original notebook or page changed") }
        editor.freeDrawButton.performClick(nil)
        guard editor.current.id == boardID, editor.books.count == 2, canvas.sheet == expanded else {
            fail("Toggle did not reuse the same board")
        }
    }
    if scenario == "overlap" {
        drawWithoutLift()
        editor.applicationDidResignActive(Notification(name: NSApplication.didResignActiveNotification))
        // The first write cannot have delivered its main-queue callback yet.
        drawWithoutLift()
        _ = editor.windowShouldClose(window)
        expected = editor.canvas.sheet
        guard expected?.items.count == 2 else { fail("Missing concurrent stroke") }
        return
    }
    drawWithoutLift()
    if scenario == "retry" {
        try! FileManager.default.moveItem(at: directory, to: directory.appendingPathExtension("backup"))
    }
    if scenario == "menu-quit" {
        guard let menu = app.mainMenu?.items.first?.submenu,
              let index = menu.items.firstIndex(where: { $0.keyEquivalent == "q" })
        else { fail("Missing Quit menu command") }
        menu.performActionForItem(at: index)
        guard editor.isClosing, window.isVisible else { fail("Quit bypassed deferred close") }
    } else if scenario.hasSuffix("quit") {
        // Invoke termination from an AppKit run loop source like a Dock quit.
        Timer.scheduledTimer(withTimeInterval: 0.01, repeats: false) { _ in
            app.terminate(nil)
        }
    } else {
        window.standardWindowButton(.closeButton)!.performClick(nil)
        guard editor.isClosing, window.isVisible else { fail("Expected deferred close") }
        _ = editor.windowShouldClose(window)
        expected = editor.canvas.sheet
    }
    if scenario == "retry" {
        later(0.7) {
            guard !editor.isClosing, let sheet = window.attachedSheet, window.isVisible else {
                fail("Write failure must leave a visible window and report an error")
            }
            window.endSheet(sheet)
            try! FileManager.default.moveItem(at: directory.appendingPathExtension("backup"), to: directory)
            retried = true
            later(0.4) { _ = editor.windowShouldClose(window) }
        }
    }
}
_ = center.addObserver(forName: NSWindow.willExitFullScreenNotification, object: nil, queue: nil) { note in
    if note.object as? NSWindow === editor.window && !noPen { assertSaved() }
}
_ = center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: nil, queue: nil) { note in
    guard note.object as? NSWindow === editor.window else { return }
    leftFullScreen = true
    if noPen { later(0.3, closeEditor) }
    else { assertSaved() }
}
_ = center.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: nil, queue: nil) { note in
    guard note.object as? NSWindow === editor.window else { return }
    if noPen { later(0.3) { editor.window.toggleFullScreen(nil) } }
    else { later(0.2, closeEditor) }
}
_ = center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: nil) { note in
    guard let noteWindow = note.object as? NSWindow,
          noteWindow === editor.window || noteWindow === closingWindow else { return }
    closeCount += 1
    if closeCount > 1 || (fullScreen && !leftFullScreen) { fail("Premature or duplicate close") }
    closingWindow = noteWindow
    assertSaved()
}
_ = center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
    guard !fullScreen || leftFullScreen else { fail("Quit before exiting full screen") }
    guard scenario != "retry" || retried else { fail("Failed save did not cancel close") }
    guard closeCount == 1, editor.window == nil else { fail("Quit before dropping main window") }
    guard editor.browser == nil, editor.fileBrowser == nil else { fail("Popover retained at termination") }
    if closingWindow?.isVisible == true { fail("Window still visible at termination") }
    // AppKit's nested loop can retain a window for a system-initiated quit.
    if scenario != "quit" && scenario != "full-quit" && closingWindow != nil {
        fail("Main window still retained at termination")
    }
    assertSaved()
    print("✓ \(scenario) — saved sheet verified")
}
atexit { try? FileManager.default.removeItem(at: directory) }
app.delegate = editor
app.setActivationPolicy(.regular)
if scenario == "opening-close" {
    // On this turn AppKit has created the window, but the queued opening
    // result cannot have been installed yet, even if the disk read finished.
    _ = center.addObserver(forName: NSApplication.didFinishLaunchingNotification, object: app, queue: nil) { _ in
        guard editor.window != nil, editor.books.isEmpty else { fail("Missed launch window") }
        editor.requestClose()
    }
} else if scenario == "dense-idle" {
    whenEditable {
        drawWithoutLift()
        editor.canvas.finishPenContact()
        expected = editor.canvas.sheet
        guard expected?.items.count == denseStrokes + 1 else { fail("Missing last stroke before idle") }
        later(1.0) {
            assertSaved()
            closeEditor()
        }
    }
} else if scenario == "dense-close" {
    whenEditable(closeEditor)
} else {
    later(0.6) {
        if fullScreen { editor.window.toggleFullScreen(nil) }
        else { closeEditor() }
    }
}
DispatchQueue.global().asyncAfter(deadline: .now() + 18) { fail("Timed out") }
app.run()
