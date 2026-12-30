import AppKit

// Run the real T605 parser, state machine, event builder and canvas locally.
// No USB access, global event posting or access to the user's notes.
_ = NSApplication.shared
let screen = CGDisplayBounds(CGMainDisplayID())
let canvas = Canvas(frame: CGRect(origin: .zero, size: screen.size))
canvas.wantsLayer = true
canvas.load(Notebook(Page(title: "T605", format: .screen)), at: 0)
canvas.tool = .pen
let original = NSEvent.isMouseCoalescingEnabled
NSEvent.isMouseCoalescingEnabled = true
var events: [CGEvent] = []
let driver = HIDTabletController(injector: EventInjector { cg in
    cg.flags = []
    events.append(cg)
    guard let event = NSEvent(cgEvent: cg) else { fatalError("Invalid CGEvent") }
    switch cg.type {
    case .leftMouseDown:
        #if TABLETPEN_COMPAT
        if event.subtype == .tabletPoint { precondition(event.pressure > 0) }
        #else
        precondition(event.subtype == .tabletPoint && event.pressure > 0)
        #endif
        canvas.mouseDown(with: event)
    case .leftMouseDragged: canvas.mouseDragged(with: event)
    case .leftMouseUp: canvas.mouseUp(with: event)
    case .tabletProximity: canvas.tabletProximity(with: event)
    case .mouseMoved: canvas.mouseMoved(with: event)
    default: break
    }
})
driver.isPanelVisible = false
driver.feelPreset = .raw
driver.pressureThreshold = 1400
driver.pressureGamma = 0.95
driver.activeAreaScale = 1
driver.fastLiftRelease = true
driver.expressKeysEnabled = true
var time = 1.0
func sample(_ x: Int, _ pressure: Int, side: UInt8 = 0, space: Bool = false, tilt: UInt8 = 0) {
    var data = [UInt8](repeating: 0, count: 64)
    data[0] = 6
    for (i, n) in [(1, x), (3, 2048), (5, pressure)] {
        data[i] = UInt8(n >> 8)
        data[i + 1] = UInt8(n & 255)
    }
    data[9] = side
    data[11] = space ? 0xFD : 0xFF
    data[12] = 0xFF
    data[13] = tilt
    time += 0.004
    driver.replay(data, at: time)
}
func count(_ type: CGEventType) -> Int { events.filter { $0.type == type }.count }
func verify(_ condition: Bool, _ name: String) {
    if !condition { fatalError(name) }
    print("✓", name)
}
for _ in 0..<250 { sample(2048, 1400) }
verify(count(.leftMouseDown) == 0 && count(.mouseMoved) == 1, "1 s at Raw threshold, no phantom contacts")
sample(2048, 1150)
for _ in 0..<250 { sample(2060, 1150) }
verify(count(.leftMouseDragged) == 1, "250 identical drag packets yield one movement")
sample(2060, 1120)
sample(2060, 1120, tilt: 16)
verify(count(.leftMouseDragged) == 3, "Pressure-only and tilt-only changes preserved")
sample(2160, 1500)
let down = events.first { $0.type == .leftMouseDown }!
let up = events.first { $0.type == .leftMouseUp }!
let last = events.last { $0.type == .leftMouseDragged }!
verify(up.location == last.location && up.getIntegerValueField(.mouseEventNumber) == down.getIntegerValueField(.mouseEventNumber), "Lift matched to contact at final tip location")
guard case .ink(let ink) = canvas.sheet.items.last else { fatalError("Missing T605 ink") }
verify(ink.points.count == 2 && canvas.sheet.items.count == 1, "One stroke without duplicate points or hover tail")
sample(65535, 65535)
verify(count(.tabletProximity) == 2 && NSEvent.isMouseCoalescingEnabled, "Raw proximity exit keeps sampling stable during a burst")
events.removeAll()
for i in 0..<300 {
    sample(1750 + i, 1150)
    sample(1756 + i, 1140)
    sample(65535, 65535)
}
verify(count(.leftMouseDown) == 300 && count(.leftMouseUp) == 300 && canvas.sheet.items.count == 301, "300 high lifts, separate ink and balanced down/up")
RunLoop.main.run(until: Date().addingTimeInterval(0.25))
verify(NSEvent.isMouseCoalescingEnabled, "Normal sampling restored after idle")
events.removeAll()
sample(1024, 1600)
sample(2400, 1100)
let landing = events.last!
verify(landing.getIntegerValueField(.tabletEventPointX) == 2400 * 8, "Long hover jump starts at actual contact")
time += 0.027
sample(1800, 1100)
driver.replayTimeout(at: time + 0.032)
driver.replayTimeout(at: time + 0.1)
verify(count(.leftMouseDown) == 2 && count(.leftMouseUp) == 2 && canvas.sheet.items.count == 303, "Silent contact cannot join the next landing")
events.removeAll()
sample(2100, 1100, side: 4, space: true)
driver.replayDisconnect()
driver.replayDisconnect()
verify(count(.leftMouseUp) == 1 && count(.rightMouseUp) == 1 && count(.keyUp) == 1 && count(.tabletProximity) == 2, "Disconnect releases tip, side button, Space and proximity exactly once")
#if TABLETPEN_COMPAT
let lockDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: lockDir, withIntermediateDirectories: false)
var lease = DriverLease(directory: lockDir)
verify(lease != nil && DriverLease(directory: lockDir) == nil, "Second driver cannot take the input lock")
lease = nil
verify(DriverLease(directory: lockDir) != nil, "Driver restart can reacquire the lock")
try FileManager.default.removeItem(at: lockDir)

events.removeAll()
driver.tabletPenActive = true
let initialCount = canvas.sheet.items.count
for i in 0..<300 {
    sample(1750 + i, 1150)
    sample(1800 + i, 1140)
    sample(1800 + i, 1100, tilt: 16)
    sample(65535, 65535)
}
verify(events.count == 900 && count(.leftMouseDown) == 300 && count(.leftMouseUp) == 300 &&
       count(.leftMouseDragged) == 300 && events.allSatisfy { NSEvent(cgEvent: $0)?.subtype != .tabletPoint } &&
       canvas.sheet.items.count == initialCount + 300,
       "TabletPen receives 300 ordinary mouse strokes without proximity or stationary tilt events")
events.removeAll()
sample(1800, 1150)
driver.tabletPenActive = false
sample(1900, 1150)
sample(1950, 1500)
verify(events.map(\.type) == [.leftMouseDown, .leftMouseDragged, .leftMouseUp],
       "A focus switch keeps the active stroke in one mode")
events.removeAll()
sample(2000, 1150)
sample(2100, 1150)
driver.tabletPenActive = true
sample(2150, 1500)
sample(2200, 1500)
driver.replayDisconnect()
verify(count(.tabletProximity) == 2 && events[0].type == .tabletProximity &&
       events[1].getIntegerValueField(.mouseEventSubtype) == Int64(CGEventMouseSubtype.tabletPoint.rawValue) &&
       events[3].type == .leftMouseUp && events[4].type == .tabletProximity,
       "Switching back restores tablet events and balances proximity")
driver.tabletPenActive = false
#endif
events.removeAll()
sample(2000, 1150)
sample(2030, 1100)
canvas.prepareForClose()
let saved = canvas.sheet
driver.replayDisconnect()
sample(2200, 1100)
sample(2250, 1400)
driver.replayDisconnect()
verify(canvas.sheet == saved && NSEvent.isMouseCoalescingEnabled, "Closing freezes ink and restores AppKit sampling despite late reports")
NSEvent.isMouseCoalescingEnabled = original

// Exercise the actual worker/timer while IOHID is compiled out. Deliver
// counters back to main. The canvas is never touched by the worker.
var observed: [CGEventType] = []
let worker = HIDTabletController(injector: EventInjector { event in
    let type = event.type
    DispatchQueue.main.async { observed.append(type) }
})
worker.isPanelVisible = false
worker.feelPreset = .raw
worker.pressureThreshold = 1400
func waitFor(_ predicate: () -> Bool) {
    let deadline = Date().addingTimeInterval(2)
    while !predicate() && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
    precondition(predicate(), "Worker timeout")
}
let touch: [UInt8] = [6, 8, 0, 8, 0, 4, 0, 0, 0, 0, 0, 255, 255, 0, 0] + Array(repeating: 0, count: 49)
worker.start()
for _ in 0..<20 { worker.reconnect() }
waitFor { worker.isConnected }
RunLoop.main.run(until: Date().addingTimeInterval(0.1))
worker.replayOnWorker(touch)
waitFor { observed.count >= 4 }
verify(observed == [.tabletProximity, .leftMouseDown, .leftMouseUp, .tabletProximity], "Reconnect burst leaves one worker and a working lift timer")
observed.removeAll()
worker.replayOnWorker(touch)
waitFor { observed.contains(.leftMouseDown) }
worker.driverEnabled = false
waitFor { observed.count >= 4 }
verify(observed == [.tabletProximity, .leftMouseDown, .leftMouseUp, .tabletProximity], "Disable releases a held pen on the HID thread")
worker.driverEnabled = true
observed.removeAll()
worker.replayOnWorker(touch)
waitFor { observed.contains(.leftMouseDown) }
var stopped = false
worker.stop { stopped = true }
waitFor { stopped }
verify(!worker.isConnected && observed == [.tabletProximity, .leftMouseDown, .leftMouseUp, .tabletProximity], "Stop completes after final release")
