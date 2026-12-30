import AppKit

// One process per trial. Keep fixture generation and
// durability checks outside the timed intervals and never touch user notebooks.
enum Scenario: String {
    case clean, small, library, dense, large

    var strokes: Int {
        switch self {
        case .dense: return 3000
        case .large: return 10_000
        default: return 0
        }
    }

    var others: Int { self == .library ? 12 : 0 }
}

// Keep placement local to this harness. AppKit may ignore a saved frame
// when reopening on another display. Verify the actual screen after ready.
func isTarget(_ screen: NSScreen) -> Bool {
    screen.frame.size == CGSize(width: 1920, height: 1080)
        && screen.backingScaleFactor == 1 && screen.maximumFramesPerSecond == 60
}

func describe(_ screen: NSScreen) -> String {
    let size = screen.frame.size
    let label = isTarget(screen) ? "target" : "fallback"
    return "\(Int(size.width))x\(Int(size.height)) @\(screen.backingScaleFactor)x \(screen.maximumFramesPerSecond)Hz [\(label)]"
}

func makeSampleItems(count: Int) -> [Item] {
    var items = [Item]()
    items.reserveCapacity(count)
    let columns = count > 3000 ? 100 : 50
    let dx: CGFloat = count > 3000 ? 8 : 16
    let dy: CGFloat = count > 3000 ? 11 : 16
    for j in 0..<count {
        let x = CGFloat(j % columns) * dx + 10
        let y = CGFloat(j / columns) * dy + 20
        var stroke = Mark(at: CGPoint(x: x, y: y), width: 2, color: 0, highlight: false)
        for i in 1...32 {
            stroke.append(CGPoint(x: x + CGFloat(i) * 0.4, y: y + sin(CGFloat(i) * 0.3) * 5))
        }
        items.append(.ink(stroke))
    }
    return items
}

setbuf(stdout, nil)
let args = Array(CommandLine.arguments.dropFirst())
guard let arg = args.first, let scenario = Scenario(rawValue: arg) else {
    fputs("Usage: TabletPenLifecycle <clean|small|library|dense|large>\n", stderr)
    exit(2)
}

let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
atexit { try? FileManager.default.removeItem(at: directory) }
let library = try Library(directory: directory)
var active = Notebook(Page(title: "Active"))
if scenario.strokes > 0 {
    active.pages[0].sheet.items = makeSampleItems(count: scenario.strokes)
}
if scenario.others > 0 {
    var page = Page(title: "Sample")
    page.sheet.items = makeSampleItems(count: 3000)
    for _ in 0..<scenario.others {
        page.id = UUID()
        try library.save(Notebook(page))
    }
}
try library.save(active)
let file = directory.appendingPathComponent(active.id.uuidString + ".json")
let defaults = UserDefaults.standard
defaults.set(active.id.uuidString, forKey: "currentBook")
defaults.set(active.pages[0].id.uuidString, forKey: "currentPage")
defaults.removeObject(forKey: "NSWindow Frame Desk")

let start = CACurrentMediaTime()
let editor = AppDelegate(pagesDirectory: directory)
let app = NSApplication.shared
app.delegate = editor
app.setActivationPolicy(.regular)
_ = NotificationCenter.default.addObserver(forName: NSApplication.didFinishLaunchingNotification,
                                            object: app, queue: nil) { _ in
    guard let window = editor.window, let target = NSScreen.screens.first(where: isTarget) else { return }
    let frame = target.visibleFrame
    window.setFrameOrigin(CGPoint(x: (frame.midX - window.frame.width / 2).rounded(),
                                  y: (frame.midY - window.frame.height / 2).rounded()))
}
var ready: Double = 0
var closing: Double = 0
var closed: Double = 0
var tick: Double = 0
var gap: Double = 0
weak var mainWindow: NSWindow?
var actualScreen: String?
let timer = Timer(timeInterval: 0.005, repeats: true) { _ in
    let now = CACurrentMediaTime()
    if tick != 0 { gap = max(gap, now - tick) }
    tick = now
    guard ready == 0, let window = editor.window, window.isVisible,
          window.firstResponder === editor.canvas, editor.canvas.pageID == active.pages[0].id else { return }
    window.displayIfNeeded()
    CATransaction.flush()
    ready = CACurrentMediaTime()
    mainWindow = window
    actualScreen = window.screen.map(describe)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak window] in
        guard let window else { return }
        if scenario != .clean {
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
_ = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: nil) { note in
    guard closed == 0, closing > 0, let window = mainWindow, note.object as? NSWindow === window else { return }
    closed = CACurrentMediaTime()
}
_ = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
    let end = CACurrentMediaTime()
    let saved = try! library.read(file)
    let expectedCount = active.pages[0].sheet.items.count + (scenario == .clean ? 0 : 1)
    precondition(ready > start && closing > 0 && closed >= closing && end >= closed &&
                 saved.pages[0].sheet.items.count == expectedCount)
    if scenario != .clean {
        precondition(saved.pages[0].sheet.items.last == editor.canvas.sheet.items.last)
    }
    print(scenario.rawValue,
          String(format: "ready %.1f ms, willClose %.1f ms, willTerminate %.1f ms, longest close run-loop gap %.1f ms",
                 (ready - start) * 1000, (closed - closing) * 1000, (end - closing) * 1000,
                 max(gap, end - tick) * 1000),
          "| screen", actualScreen ?? "unknown")
}
DispatchQueue.global().asyncAfter(deadline: .now() + (scenario == .large ? 60 : 30)) {
    fatalError("Lifecycle test timed out")
}
app.run()
