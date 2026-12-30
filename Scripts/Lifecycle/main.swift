import AppKit

// One process per trial. Keep fixture generation and verification outside
// the timed intervals and never open or edit the user's notebooks.
let scenario = CommandLine.arguments[1]
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
atexit { try? FileManager.default.removeItem(at: directory) }
let library = try Library(directory: directory)
let dense = scenario == "dense"
let others = scenario == "library" ? 12 : 0
var active = Notebook(Page(title: "Active"))
if dense || others > 0 {
    var page = Page(title: "Sample")
    for j in 0..<3000 {
        let x = CGFloat(j % 50 * 16 + 10), y = CGFloat(j / 50 * 16 + 20)
        var stroke = Mark(at: CGPoint(x: x, y: y), width: 2, color: 0, highlight: false)
        for i in 1...32 {
            stroke.append(CGPoint(x: x + CGFloat(i)*0.4, y: y + sin(CGFloat(i)*0.3)*5))
        }
        page.sheet.items.append(.ink(stroke))
    }
    if dense { active.pages[0].sheet = page.sheet }
    for _ in 0..<others {
        page.id = UUID()
        try library.save(Notebook(page))
    }
}
try library.save(active)
let file = directory.appendingPathComponent(active.id.uuidString + ".json")
UserDefaults.standard.set(active.id.uuidString, forKey: "currentBook")
UserDefaults.standard.set(active.pages[0].id.uuidString, forKey: "currentPage")
let start = CACurrentMediaTime()
let app = NSApplication.shared
let editor = AppDelegate(pagesDirectory: directory)
app.delegate = editor
app.setActivationPolicy(.regular)
var ready: Double = 0
var closing: Double = 0
var tick: Double = 0
var gap: Double = 0
let timer = Timer(timeInterval: 0.005, repeats: true) { _ in
    let now = CACurrentMediaTime()
    if tick != 0 { gap = max(gap, now - tick) }
    tick = now
    guard ready == 0, let window = editor.window, window.isVisible,
          editor.canvas.pageID == active.pages[0].id else { return }
    window.displayIfNeeded()
    CATransaction.flush()
    ready = CACurrentMediaTime()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
        if scenario != "clean" {
            let canvas = editor.canvas
            let p = canvas.convert(CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY), to: nil)
            canvas.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: p,
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1)!)
        }
        closing = CACurrentMediaTime()
        tick = closing
        gap = 0
        window.performClose(nil)
    }
}
RunLoop.main.add(timer, forMode: .common)
_ = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
    let end = CACurrentMediaTime()
    let saved = try! library.read(file)
    precondition(closing > 0 && saved.pages[0].sheet.items.count == active.pages[0].sheet.items.count + (scenario == "clean" ? 0 : 1))
    print(scenario, String(format: "ready %.1f ms, close %.1f ms, longest close run-loop gap %.1f ms",
                           (ready-start)*1000, (end-closing)*1000, max(gap,end-tick)*1000))
}
DispatchQueue.global().asyncAfter(deadline: .now() + 30) { fatalError("Lifecycle test timed out") }
app.run()
