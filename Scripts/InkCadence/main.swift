import AppKit

// Paced ~60Hz AppKit ink-cadence benchmark using Desk/Canvas on a real window.
// No global input, OS event posting, user notebooks, or UserDefaults changes.
let baseStrokes = 10_000, rapidFrames = 36, pairFrames = 48, pauseFrames = 10, longFrames = 102, tailFrames = 20
let longStart = rapidFrames + pairFrames + pauseFrames, activeFrames = longStart + longFrames, totalFrames = activeFrames + tailFrames

func isTarget(_ screen: NSScreen) -> Bool {
    screen.frame.size == CGSize(width: 1920, height: 1080) && screen.backingScaleFactor == 1 && screen.maximumFramesPerSecond == 60
}

func describe(_ screen: NSScreen) -> String {
    let s = screen.frame.size
    return "\(Int(s.width))x\(Int(s.height)) @\(screen.backingScaleFactor)x \(screen.maximumFramesPerSecond)Hz [\(isTarget(screen) ? "target" : "fallback")]"
}

func makeSampleItems(_ count: Int) -> [Item] {
    (0..<count).map { j -> Item in
        let x = CGFloat(j % 100) * 8 + 10, y = CGFloat(j / 100) * 11 + 20
        var stroke = Mark(at: CGPoint(x: x, y: y), width: 2, color: 0, highlight: false)
        for i in 1...32 { stroke.append(CGPoint(x: x + CGFloat(i) * 0.4, y: y + sin(CGFloat(i) * 0.3) * 5)) }
        return .ink(stroke)
    }
}

setbuf(stdout, nil)
var book = Notebook(Page(title: "InkCadence"))
book.pages[0].sheet.items = makeSampleItems(baseStrokes)
let baseFirst = book.pages[0].sheet.items[0], baseLast = book.pages[0].sheet.items[baseStrokes - 1]

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let desk = Desk(frame: .zero), canvas = desk.canvas
var window: NSWindow!
var eventNumber = 0, topY: CGFloat = 95, spanY: CGFloat = 360
var expected: [[CGPoint]] = [], work: [Double] = [], gaps: [Double] = []
var actualScreen = "none [fallback]", baseLayers = Set<ObjectIdentifier>(), started = false
expected.reserveCapacity(rapidFrames + pairFrames / 2 + 1); work.reserveCapacity(totalFrames); gaps.reserveCapacity(totalFrames)

func mouseType(_ k: Int, last: Int) -> NSEvent.EventType {
    k == 0 ? .leftMouseDown : (k == last ? .leftMouseUp : .leftMouseDragged)
}

func send(_ type: NSEvent.EventType, _ q: CGPoint) {
    eventNumber += 1
    let p = canvas.offset + q * canvas.scale
    let event = NSEvent.mouseEvent(with: type, location: canvas.convert(p, to: nil), modifierFlags: [],
        timestamp: CACurrentMediaTime(), windowNumber: window.windowNumber, context: nil,
        eventNumber: eventNumber, clickCount: 1, pressure: 1)!
    switch type {
    case .leftMouseDown: expected.append([q]); canvas.mouseDown(with: event)
    case .leftMouseDragged: expected[expected.count - 1].append(q); canvas.mouseDragged(with: event)
    case .leftMouseUp: expected[expected.count - 1].append(q); canvas.mouseUp(with: event)
    default: break
    }
}

func stepFrame(_ frame: Int) {
    if frame < rapidFrames {
        let x0 = CGFloat(70 + (frame % 12) * 58), y0 = topY + CGFloat(frame / 12) * (spanY * 0.14)
        for k in 0...4 {
            send(mouseType(k, last: 4), CGPoint(x: x0 + CGFloat(k) * 7, y: y0 + CGFloat(k) * 4 + (k % 2 == 0 ? 0 : 3)))
        }
    } else if frame < rapidFrames + pairFrames {
        let i = frame - rapidFrames, s = i / 2
        let x0 = CGFloat(75 + (s % 12) * 56), y0 = topY + spanY * 0.44 + CGFloat(s / 12) * (spanY * 0.14)
        for k in (i % 2 == 0 ? 0...3 : 4...7) {
            send(mouseType(k, last: 7), CGPoint(x: x0 + CGFloat(k) * 5.5, y: y0 + sin(CGFloat(k) * 0.8) * 9))
        }
    } else if frame >= longStart && frame < activeFrames {
        let step = frame - longStart
        for j in 0..<4 {
            let k = step * 4 + j, row = k / longFrames, col = k % longFrames
            let u = row % 2 == 0 ? CGFloat(col) : CGFloat(longFrames - 1 - col)
            let p = CGPoint(x: 75 + u * 6.5, y: topY + spanY * (0.68 + CGFloat(row) * 0.08) + sin(CGFloat(k) * 0.35) * 10)
            send(mouseType(k, last: longFrames * 4 - 1), p)
        }
    }
}

func finish() {
    let expectedStrokes = rapidFrames + pairFrames / 2 + 1
    precondition(expected.count == expectedStrokes && canvas.sheet.items.count == baseStrokes + expectedStrokes,
                 "Stroke count mismatch: \(canvas.sheet.items.count)")
    precondition(canvas.sheet.items[0] == baseFirst && canvas.sheet.items[baseStrokes - 1] == baseLast, "Base strokes changed")
    for (i, points) in expected.enumerated() {
        guard case .ink(let mark) = canvas.sheet.items[baseStrokes + i],
              mark.points.count == points.count, mark.color == canvas.color, mark.width == canvas.width,
              zip(mark.points, points).allSatisfy({ a, b in a.distance(to: b) < 0.01 }) else {
            fatalError("Stroke data mismatch at \(i)")
        }
    }
    let lingering = (canvas.layer?.sublayers ?? []).filter {
        $0.name == "InkPreview" || (!baseLayers.contains(ObjectIdentifier($0)) && !$0.isHidden)
    }
    precondition(lingering.isEmpty, "Lingering preview layers: \(lingering.count)")
    let sw = work.sorted(), sg = gaps.sorted()
    let over16 = work.filter { $0 > 16.67 }.count, over25 = gaps.filter { $0 > 25 }.count
    print(String(format: "InkCadence %d frames (%d active + %d tail, %d+%d strokes): work median %.3f, p95 %.3f, max %.3f ms, >16.67ms %d | gap median %.2f, max %.2f ms, >25ms %d",
                 totalFrames, activeFrames, tailFrames, baseStrokes, expectedStrokes,
                 sw[sw.count / 2], sw[min(sw.count - 1, sw.count * 95 / 100)], sw.last!, over16,
                 sg[sg.count / 2], sg.last!, over25),
          "| canvas \(Int(canvas.bounds.width))x\(Int(canvas.bounds.height)) @\(window.backingScaleFactor)x | screen", actualScreen)
    window.close()
    app.terminate(nil)
}

_ = NotificationCenter.default.addObserver(forName: NSApplication.didFinishLaunchingNotification, object: app, queue: nil) { _ in
    guard !started else { return }
    started = true
    let target = NSScreen.screens.first(where: isTarget)
    let visible = (target ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = CGSize(width: min(1500, visible.width * 0.91).rounded(), height: min(940, visible.height * 0.9).rounded())
    window = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.animationBehavior = .none; window.contentView = desk
    func place() { window.setFrameOrigin(CGPoint(x: (visible.midX - window.frame.width / 2).rounded(), y: (visible.midY - window.frame.height / 2).rounded())) }
    place(); window.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
        if target != nil && window.screen.map(isTarget) != true { place() }
        desk.layoutSubtreeIfNeeded()
        canvas.load(book, at: 0); canvas.tool = .pen; canvas.fit()
        window.makeFirstResponder(canvas); window.displayIfNeeded(); CATransaction.flush()
        precondition(window.isVisible && canvas.layer != nil, "Window or canvas layer not ready")
        actualScreen = window.screen.map(describe) ?? "none [fallback]"
        baseLayers = Set((canvas.layer?.sublayers ?? []).map(ObjectIdentifier.init))
        spanY = max(160, min(360, min(canvas.sheet.size.height, (canvas.bounds.height - canvas.offset.y) / canvas.scale) - 135))
        var frame = 0, lastTick = 0.0
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { timer in
            let now = CACurrentMediaTime()
            if lastTick > 0 { gaps.append((now - lastTick) * 1000) }
            lastTick = now
            autoreleasepool { stepFrame(frame); window.displayIfNeeded(); CATransaction.flush() }
            work.append((CACurrentMediaTime() - now) * 1000)
            frame += 1
            if frame == totalFrames { timer.invalidate(); finish() }
        }
        timer.tolerance = 0; RunLoop.main.add(timer, forMode: .common)
    }
}

DispatchQueue.global().asyncAfter(deadline: .now() + 30) { fatalError("InkCadence timed out") }
app.run()
