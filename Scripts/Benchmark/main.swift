import AppKit

// Offscreen, local-only benchmark. Each sample includes event handling,
// AppKit display and submission to Core Animation, not monitor vsync.
_ = NSApplication.shared
setbuf(stdout, nil)
let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1440, height: 900),
                      styleMask: [.titled], backing: .buffered, defer: false)
let desk = Desk(frame: .zero)
let canvas = desk.canvas
window.contentView = desk
desk.layoutSubtreeIfNeeded()
var book = Notebook(Page(title: "Benchmark"))
for j in 0..<4000 {
    let x = CGFloat((j%50)*16+12), y = CGFloat((j/50)*14+10)
    var s = Mark(at: CGPoint(x:x,y:y), width:1.6, color:0x19468F, highlight:false)
    for i in 1...30 { s.append(CGPoint(x:x+CGFloat(i)*0.44,y:y+sin(CGFloat(i)*0.3)*5)) }
    book.pages[0].sheet.items.append(.ink(s))
}
func frame() {
    window.displayIfNeeded()
    CATransaction.flush()
}
func reset(_ tool: Tool) {
    canvas.load(book, at: 0)
    canvas.tool = tool
    canvas.fit()
    frame()
}
func event(_ type:NSEvent.EventType,_ x:CGFloat,_ y:CGFloat,_ flags:NSEvent.ModifierFlags = []) -> NSEvent {
    let p = canvas.offset + CGPoint(x:x,y:y)*canvas.scale
    return NSEvent.mouseEvent(with:type,location:canvas.convert(p,to:nil),modifierFlags:flags,timestamp:0,
        windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
}
func beginControlSweep() {
    canvas.flagsChanged(with:event(.mouseMoved,5,94,.control))
    // The physical pointer must not influence the starting segment.
    canvas.mouseExited(with: NSEvent.enterExitEvent(with: .mouseExited, location: .zero, modifierFlags: .control,
        timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 2, trackingNumber: 0, userData: nil)!)
    canvas.mouseMoved(with:event(.mouseMoved,5,94,.control))
}
func measure(_ label:String,_ n:Int, prepare: ((Int)->Void)? = nil, _ run:(Int)->Void) {
    var times = [Double]()
    for i in 0..<n {
        prepare?(i)
        let t = CACurrentMediaTime()
        autoreleasepool { run(i); frame() }
        times.append((CACurrentMediaTime()-t)*1000)
    }
    times.sort()
    print(label, String(format:"median %.3f, p95 %.3f, max %.3f ms",times[n/2],times[n*95/100],times.last!))
}
print("Canvas",canvas.bounds.size,"backing",window.backingScaleFactor, "4000 strokes")
reset(.pen)
window.display()
measure("Short stroke",80) { i in
    let x = CGFloat(i*8+50)
    canvas.mouseDown(with:event(.leftMouseDown,x,160))
    for j in 1...12 { canvas.mouseDragged(with:event(.leftMouseDragged,x+CGFloat(j),160+CGFloat(j))) }
    canvas.mouseUp(with:event(.leftMouseUp,x+12,174))
}
precondition(canvas.sheet.items.count == 4080)
measure("Undo/redo",40) { i in if i%2 == 0 { canvas.undo() } else { canvas.redo() } }
canvas.mouseDown(with:event(.leftMouseDown,50,250))
measure("Long stroke",240) { i in
    for j in 0..<8 {
        let k = CGFloat(i*8+j)
        canvas.mouseDragged(with:event(.leftMouseDragged,50+k*0.36,250+15*sin(k*0.12)))
    }
}
canvas.mouseUp(with:event(.leftMouseUp,742,250))
frame()
// Repeated taps on a busy page. These synthetic events never leave this view.
reset(.pen)
let screenTop = NSScreen.screens[0].frame.maxY
func tabletEvent(_ type: CGEventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
    let local = canvas.offset + CGPoint(x: x, y: y) * canvas.scale
    let point = canvas.convert(local, to: nil)
    let position = CGPoint(x: point.x, y: screenTop - point.y)
    let event = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                        mouseCursorPosition: position, mouseButton: .left)!
    event.flags = [] // Ignore modifier keys held during the synthetic contact.
    event.type = type
    let down = type != .leftMouseUp
    event.setIntegerValueField(.mouseEventSubtype, value: Int64(NSEvent.EventSubtype.tabletPoint.rawValue))
    event.setIntegerValueField(.tabletEventPointButtons, value: down ? 1 : 0)
    event.setDoubleValueField(.mouseEventPressure, value: down ? 0.4 : 0)
    event.setDoubleValueField(.tabletEventPointPressure, value: down ? 0.4 : 0)
    return NSEvent(cgEvent: event)!
}
// Include the cost of handing a long stroke back to the page separately.
let handwriting = (0..<1440).map { i -> NSEvent in
    let x = CGFloat(65 + (i % 360) * 2)
    let y = CGFloat(215 + i/360*65) + 25*sin(CGFloat(i) * 0.21)
    return tabletEvent(.tabletPointer, x, y)
}
canvas.mouseDown(with: tabletEvent(.leftMouseDown, 65, 215))
frame()
measure("Fast stylus (4 samples per frame)", 360) { i in
    for j in 0..<4 { canvas.tabletPoint(with: handwriting[i * 4 + j]) }
}
measure("Lift after long stroke", 1) { _ in
    canvas.mouseUp(with: tabletEvent(.leftMouseUp, 795, 400))
}
guard case .ink(let penLine) = canvas.sheet.items.last else { fatalError("Missing fast ink") }
precondition(penLine.points.count == handwriting.count)
reset(.pen)
let contacts = (0..<300).map { i -> (NSEvent, NSEvent?, NSEvent) in
    let x = CGFloat(i%60*12+50), y = CGFloat(i/60*28+220)
    return (tabletEvent(.leftMouseDown, x, y),
            i % 2 == 0 ? tabletEvent(.tabletPointer, x+1, y+7) : nil,
            tabletEvent(.leftMouseUp, x+12, y))
}
measure("Repeated pen lifts", contacts.count) { i in
    let (down, sample, up) = contacts[i]
    canvas.mouseDown(with: down)
    if let sample { canvas.tabletPoint(with: sample) }
    canvas.mouseUp(with: up)
}
precondition(canvas.sheet.items.count == 4300)
for (i, item) in canvas.sheet.items.suffix(300).enumerated() {
    guard case let .ink(mark) = item else { preconditionFailure() }
    precondition(mark.points.count == (i % 2 == 0 ? 2 : 1))
}
reset(.pen)
beginControlSweep()
measure("Ctrl erase",200) { i in
    let x = i%50
    canvas.mouseMoved(with:event(.mouseMoved,CGFloat((i/50%2 == 0 ? x : 49-x)*16+17),CGFloat(i/50*14+94),.control))
}
canvas.finishControlErase()
print("Removed",4000-canvas.sheet.items.count)
precondition(canvas.sheet.items.count <= 3800)

// A single fast sweep can cut many disjoint ranges in the array. Alternate
// hit/miss entries to include the cost of shifting unaffected handwriting.
do {
    var source = Sheet()
    for i in 0..<4000 {
        let y = CGFloat(30 + i % 1000)
        let x: CGFloat = i.isMultiple(of: 2) ? 120 : 580
        var mark = Mark(at: CGPoint(x: x, y: y), width: 2, color: i, highlight: false)
        mark.append(CGPoint(x: x + 80, y: y))
        source.items.append(.ink(mark))
    }
    for whole in [true, false] {
        var sheet = source
        measure(whole ? "Dense whole sweep" : "Dense partial sweep", 12, prepare: { _ in sheet = source }) { _ in
            sheet.erase(from: CGPoint(x: 160, y: 10), to: CGPoint(x: 160, y: 1060), radius: 5, whole: whole)
        }
        let stride = whole ? 1 : 3
        precondition(sheet.items.count == 2000 * stride)
        for i in 0..<2000 { precondition(sheet.items[(i + 1) * stride - 1] == source.items[2 * i + 1]) }
    }
}
reset(.pen)
measure("Scroll",100) { _ in canvas.scroll(by:CGPoint(x:0,y:-8)) }
measure("Pinch",60) { i in canvas.zoom(i < 30 ? 1.014 : 1/1.014) }
reset(.pen)
measure("Fit/fill",30) { i in if i%2 == 0 { canvas.fit(true) } else { canvas.fill() } }
reset(.select)
canvas.selectAll(nil)
canvas.mouseDown(with:event(.leftMouseDown,150,200))
measure("Move selection",40) { i in
    canvas.mouseDragged(with:event(.leftMouseDragged,150+CGFloat(i%10),201+CGFloat(i%30)))
}
measure("Commit selection",1) { _ in canvas.mouseUp(with:event(.leftMouseUp,160,230)) }
precondition(canvas.history.canUndo)
measure("Undo/redo selection",10) { i in if i%2 == 0 { canvas.undo() } else { canvas.redo() } }

// A vector PDF under editable ink is intentionally different from a bitmap.
// Drawing the PDF again on each eraser sample can dominate the frame cost.
let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
defer { try? FileManager.default.removeItem(at: url) }
var background = book.pages[0].sheet
background.items = Array(background.items.prefix(1000))
try Renderer().export(background, to: url)
var annotated = Notebook(Page(title: "Annotations"))
annotated.source = CGPDFDocument(url as CFURL)!
annotated.pages[0].sheet.background = PDFBackground(number: 1, size: Page.pdfSize)
annotated.pages[0].sheet.items = Array(book.pages[0].sheet.items[300..<400])
measure("Open PDF page",5) { _ in canvas.load(annotated, at: 0); canvas.fit() }
canvas.tool = .pen
beginControlSweep()
measure("Ctrl erase PDF",40) { i in
    canvas.mouseMoved(with:event(.mouseMoved,CGFloat(i*16+17),94,.control))
}
canvas.finishControlErase()
precondition(canvas.sheet.items.count == 60)

// Changing paper should update every page but only render the visible region.
var manyPages = Notebook(Page(title: "Paper"))
manyPages.pages = (0..<1000).map { i in
    var page = Page(title: "")
    let start = i % 3900
    page.sheet.items = Array(book.pages[0].sheet.items[start..<(start+100)])
    return page
}
var paperHistory = [UUID: History]()
let middle = manyPages.pages.count / 2
canvas.pageAt = { manyPages.pages[$0] }
canvas.historyFor = { paperHistory[$0] ?? History() }
canvas.editPaperBatch = { action in
    guard manyPages.editPaper(action, from: middle, histories: &paperHistory) else { return nil }
    return manyPages
}
canvas.changed = { _ in
    manyPages.pages[middle].sheet = canvas.sheet
    paperHistory[canvas.pageID] = canvas.history
}
canvas.load(manyPages, at: middle)
canvas.applyPaperToAll = true
frame()
measure("Change paper on 1000 pages", 40) { i in canvas.changePaper(i % 2 == 0 ? .ruled : .grid) }
precondition(manyPages.pages.allSatisfy { $0.sheet.paper == .grid && $0.sheet.items.count == 100 })
canvas.undo()
precondition(manyPages.pages.allSatisfy { $0.sheet.paper == .ruled })
frame()

let lasso = CGMutablePath()
for i in 0..<360 {
    let rad = CGFloat(i) * .pi / 180
    let p = CGPoint(x:410 + cos(rad)*398, y:560 + sin(rad)*556)
    if i == 0 { lasso.move(to:p) } else { lasso.addLine(to:p) }
}
lasso.closeSubpath()
measure("Lasso 360 points", 8) { _ in
    precondition(book.pages[0].sheet.selection(in: lasso).count == 3109)
}

// Visit the same two annotated pages repeatedly using the navigation controls.
annotated.insert(after: 0, copy: true)
canvas.pageAt = { annotated.pages[$0] }
canvas.historyFor = { _ in History() }
canvas.changed = { _ in }
canvas.load(annotated, at: 0)
frame()
canvas.jump(to: 1)
frame()
measure("Revisit PDF page", 20) { i in canvas.jump(to: i % 2) }
canvas.tool = .select
canvas.mouseDown(with: event(.leftMouseDown, 12, 94))
measure("Drag annotation on PDF", 30) { i in
    canvas.mouseDragged(with: event(.leftMouseDragged, CGFloat(19 + i), 96))
}
canvas.mouseUp(with: event(.leftMouseUp, 48, 96))
precondition(canvas.selected.count == 1)
frame()

// Long marks can enclose the pointer without touching it. Sweeping inside
// their bounds should not require flattening the entire drawing each time.
var loops = Sheet()
for ring in 0..<50 {
    var mark = Mark(at: CGPoint(x: 600+ring, y: 400), width: 2, color: 0, highlight: false)
    for j in 1...1000 {
        let angle = CGFloat(j) * .pi / 500
        mark.append(CGPoint(x: 400+cos(angle)*CGFloat(200+ring), y: 400+sin(angle)*CGFloat(200+ring)))
    }
    loops.items.append(.ink(mark))
}
measure("Erase inside 50 long curves", 30) { i in
    let p = CGPoint(x: 365+i, y: 405)
    precondition(loops.erase(from: p, to: p + CGPoint(x: 3, y: 1), radius: 4).isNull)
}

// Keep the same 4,000 strokes and cached tiles for every crossing. Undo,
// pen-down and display of the starting frame are outside the timed interval.
var free = Notebook.freeDraw(title: "FREEDRAW")
free.pages[0].sheet.items = book.pages[0].sheet.items
canvas.load(free, at: 0)
canvas.tool = .pen
canvas.scroll(by: CGPoint(x: 360, y: 0))
frame()
let anchor = canvas.offset
let initialZoom = canvas.scale
measure("FREEDRAW left edge + lift", 100, prepare: { i in
    if i > 0 { canvas.undo() }
    precondition(canvas.sheet.size == Sheet.freeDrawUnit)
    canvas.mouseDown(with: event(.leftMouseDown, 48, 460))
    frame()
}) { _ in
    for x: CGFloat in [28, 12, -3, -28] {
        canvas.mouseDragged(with: event(.leftMouseDragged, x, 460))
    }
    canvas.mouseUp(with: event(.leftMouseUp, -28, 460))
    precondition(canvas.offset == anchor && canvas.scale == initialZoom &&
                 canvas.sheet.pageBounds.minX == -1920 && canvas.sheet.items.count == 4001)
}

#if PHOTO_BENCHMARK
// Exercise image transforms on the same busy sheet. Decode happens before
// the first frame, just as it does on the serial import queue.
let sample = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3840, pixelsHigh: 2160, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
sample.size = CGSize(width: 3840, height: 2160)
let sampleContext = NSGraphicsContext(bitmapImageRep: sample)!.cgContext
sampleContext.setFillColor(NSColor.white.cgColor)
sampleContext.fill(CGRect(origin: .zero, size: sample.size))
for i in 0..<200 {
    sampleContext.setFillColor(NSColor(rgb: i * 32511).cgColor)
    sampleContext.fill(CGRect(x: 10, y: i*10, width: 3350-i, height: 6))
}
let screenshot = sample.representation(using: .png, properties: [:])!
let texture = try PhotoInput.bytes(screenshot).prepare()
reset(.select)
canvas.insertImage(texture)
frame()
let photoCenter = canvas.selectedPhoto!.center
canvas.mouseDown(with: event(.leftMouseDown, photoCenter.x, photoCenter.y))
measure("4K screenshot drag", 180) { i in
    canvas.mouseDragged(with: event(.leftMouseDragged, photoCenter.x+CGFloat(i+1), photoCenter.y+20))
}
measure("Commit 4K drag", 1) { _ in
    canvas.mouseUp(with: event(.leftMouseUp, photoCenter.x+180, photoCenter.y+20))
}
frame()
let movedImage = canvas.selectedPhoto!
let radius = movedImage.frame.height/2 + 26/canvas.scale
canvas.mouseDown(with: event(.leftMouseDown, movedImage.center.x, movedImage.center.y-radius))
measure("4K screenshot rotation", 120) { i in
    let a = CGFloat(i+1) * .pi/240
    canvas.mouseDragged(with: event(.leftMouseDragged, movedImage.center.x + radius*sin(a), movedImage.center.y - radius*cos(a)))
}
measure("Commit 4K rotation", 1) { _ in
    canvas.mouseUp(with: event(.leftMouseUp, movedImage.center.x+radius, movedImage.center.y))
}
precondition(abs(canvas.selectedPhoto!.angle - .pi/2) < 0.01)
frame()
canvas.tool = .pen
canvas.mouseDown(with: event(.leftMouseDown, movedImage.center.x-85, movedImage.center.y))
measure("Ink over 4K screenshot", 150) { i in
    canvas.mouseDragged(with: event(.leftMouseDragged, movedImage.center.x-84+CGFloat(i), movedImage.center.y+8*sin(CGFloat(i)*0.2)))
}
canvas.mouseUp(with: event(.leftMouseUp, movedImage.center.x+66, movedImage.center.y))
frame()
canvas.tool = .select
canvas.mouseDown(with: event(.leftMouseDown, movedImage.center.x+50, movedImage.center.y+24))
canvas.mouseUp(with: event(.leftMouseUp, movedImage.center.x+50, movedImage.center.y+24))
for crop in [false, true] {
    if crop { canvas.toggleCrop() }
    frame()
    let current = canvas.selectedPhoto!
    let right = current.bounds.maxX
    canvas.mouseDown(with: event(.leftMouseDown, right, current.center.y))
    measure(crop ? "4K screenshot crop" : "4K screenshot resize", 100) { i in
        canvas.mouseDragged(with: event(.leftMouseDragged, right-CGFloat(i+1)*0.5, current.center.y))
    }
    canvas.mouseUp(with: event(.leftMouseUp, right-50, current.center.y))
    precondition(canvas.selectedPhoto!.bounds.width < current.bounds.width)
}
#endif
