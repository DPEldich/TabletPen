import AppKit

// Real-time local replay. No visible window, global event posts, USB or user notes.
setbuf(stdout, nil)
_ = NSApplication.shared
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: directory) }
let library = try Library(directory: directory)
let writer = NotebookWriter()
var book = Notebook(Page(title: "Soak", format: .screen))
let canvas = Canvas(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
canvas.wantsLayer = true
canvas.load(book, at: 0)
canvas.changed = { _ in book.pages[0].sheet = canvas.sheet }
let top = NSScreen.screens[0].frame.maxY
let start = CACurrentMediaTime()
let minutes = Int(CommandLine.arguments.dropFirst().first ?? "6") ?? 6
precondition(minutes > 0)
var times = [Double]()
func report(_ stage: String) {
    let sample = MemorySample()!
    let sorted = times.sorted()
    let p95 = sorted.isEmpty ? 0 : sorted[sorted.count * 95 / 100]
    print(String(format: "%@ %.2fs %d strokes, footprint %.2f MiB, peak %.2f MiB, p95 %.3f ms/batch",
                 stage, CACurrentMediaTime() - start, canvas.sheet.items.count,
                 sample.currentMiB, sample.peakMiB, p95))
    times.removeAll(keepingCapacity: true)
}
func draw(_ index: Int) {
    let x = CGFloat(60 + index % 36 * 48), y = CGFloat(70 + index / 36 % 23 * 40)
    for i in 0...40 {
        let p = canvas.convert(CGPoint(x: x + CGFloat(i), y: y + 12 * sin(CGFloat(i) * 0.2)), to: nil)
        let kind: CGEventType = i == 0 ? .leftMouseDown : (i == 40 ? .leftMouseUp : .leftMouseDragged)
        let cg = CGEvent(mouseEventSource: nil, mouseType: kind,
                         mouseCursorPosition: CGPoint(x: p.x, y: top - p.y), mouseButton: .left)!
        cg.flags = []
        cg.setIntegerValueField(.mouseEventSubtype, value: Int64(CGEventMouseSubtype.tabletPoint.rawValue))
        cg.setIntegerValueField(.tabletEventPointButtons, value: i == 40 ? 0 : 1)
        cg.setDoubleValueField(.mouseEventPressure, value: i == 40 ? 0 : 0.5)
        let event = NSEvent(cgEvent: cg)!
        if i == 0 { canvas.mouseDown(with: event) }
        else if i == 40 { canvas.mouseUp(with: event) }
        else { canvas.mouseDragged(with: event) }
    }
}
report("start")
for batch in 0..<(minutes * 120) {
    autoreleasepool {
        let t = CACurrentMediaTime()
        for i in 0..<3 { draw(batch * 3 + i) }
        CATransaction.flush()
        times.append((CACurrentMediaTime() - t) * 1000)
        writer.submit(book, to: library, revision: UUID()) { result in try! result.get() }
    }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: start + Double(batch + 1) / 2 - CACurrentMediaTime()))
    if (batch + 1) % 120 == 0 { report("writing") }
}
precondition(canvas.sheet.items.count == minutes * 360)
report("idle before close")
canvas.prepareForClose()
try writer.flush(book, to: library, revision: UUID())
report("after final save")
let restored = try library.load()
precondition(restored.count == 1 && restored[0].pages[0].sheet == canvas.sheet)
print("Saved strokes verified")
