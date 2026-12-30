import AppKit

// Identical fixtures and AppKit calls for before/after trials. No user files.
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
atexit { try? FileManager.default.removeItem(at: root) }
let library = try Library(directory: root)
let count = 250, heavy = 18, strokes = 3000
var items = [Item]()
for j in 0..<strokes {
    let x = CGFloat(j%50*16+10), y = CGFloat(j/50*16+20)
    var mark = Mark(at: CGPoint(x: x, y: y), width: 2, color: 0, highlight: false)
    for i in 1...32 { mark.append(CGPoint(x: x + CGFloat(i)*0.4, y: y + sin(CGFloat(i)*0.3)*5)) }
    items.append(.ink(mark))
}
var ids = [UUID]()
var firstFile: URL!
for i in 0..<count {
    var page = Page(title: "Note \(i)")
    if i < heavy { page.sheet.items = items }
    var book = Notebook(page)
    book.modified = Date(timeIntervalSince1970: 1700000000 - Double(i))
    book.folder = "Folder \(i%10)"
    try library.save(book)
    if i == 0 { firstFile = library.info(book).url }
    ids.append(book.id)
}
UserDefaults.standard.set(ids[0].uuidString, forKey: "currentBook")
let app = NSApplication.shared
let editor = AppDelegate(pagesDirectory: root)
app.delegate = editor
app.setActivationPolicy(.regular)
setbuf(stdout,nil)
print("\(count) notes, \(heavy) with \(strokes) strokes each")
var started = 0.0, last = 0.0, gap = 0.0
func start() {
    started = CACurrentMediaTime()
    last = started
    gap = 0
}
let pulse = Timer(timeInterval: 0.004, repeats: true) { _ in
    let now = CACurrentMediaTime()
    gap = max(gap, now-last)
    last = now
}
RunLoop.main.add(pulse, forMode: .common)
func waitFor(_ condition: @escaping () -> Bool, _ next: @escaping () -> Void) {
    if condition() { next(); return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.002) { waitFor(condition, next) }
}
func finish(_ title: String) {
    editor.window.displayIfNeeded()
    editor.browser?.contentViewController?.view.window?.displayIfNeeded()
    CATransaction.flush()
    let end = CACurrentMediaTime()
    print(title, String(format: "%.2f ms, longest UI gap %.2f ms", (end-started)*1000, max(gap,end-last)*1000))
}
func switchFile(_ i: Int, title: String, next: @escaping () -> Void) {
    let index = editor.books.firstIndex { $0.id == ids[i] }!
    start()
    editor.openBook(index)
    waitFor({ editor.current.id == ids[i] }) {
        finish(title)
        precondition(editor.canvas.sheet.items.count == strokes + (i == 0 ? 1 : 0))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: next)
    }
}
func switchTests() {
    let canvas = editor.canvas
    let p = canvas.convert(CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY), to: nil)
    canvas.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: [], timestamp: 0,
        windowNumber: editor.window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
    switchFile(1, title: "Switch immediately after writing") {
        switchFile(0, title: "Return") {
            switchFile(1, title: "Repeat") {
                switchFile(15, title: "Offscreen file") {
                    editor.window.performClose(nil)
                }
            }
        }
    }
}
waitFor({ editor.window?.isVisible == true && editor.canvas.pageID == ids[0] }) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
        start()
        editor.showFiles()
        waitFor({ editor.browser?.isShown == true }) {
            finish("Popover")
            waitFor({ editor.books.count == count }) {
                finish("All rows available")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    editor.closeBrowser()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        start()
                        editor.showFiles()
                        waitFor({ editor.browser?.isShown == true }) {
                            finish("Reopen")
                            editor.closeBrowser()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: switchTests)
                        }
                    }
                }
            }
        }
    }
}
_ = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
    let saved = try! library.read(firstFile)
    precondition(saved.pages[0].sheet.items.count == strokes+1)
    print("Verified outgoing note on disk")
}
DispatchQueue.global().asyncAfter(deadline: .now()+45) { fatalError("Timed out") }
app.run()
