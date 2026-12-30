import AppKit

// Format-agnostic storage benchmark using Library's public API in a temp dir.
let strokeCount = 10_000, pointsPerStroke = 33, photoBytes = 3 * 1024 * 1024
let reopenRuns = 5, appendRuns = 10

func makeStroke(_ index: Int) -> Mark {
    let x = CGFloat(index % 100) * 8 + 10
    let y = CGFloat((index / 100) % 100) * 11 + 20 + CGFloat(index / 10_000) * 0.5
    var mark = Mark(at: CGPoint(x: x, y: y), width: 2, color: InkPalette.defaultInk, highlight: false)
    for i in 1..<pointsPerStroke { mark.append(CGPoint(x: x + CGFloat(i) * 0.4, y: y + sin(CGFloat(i) * 0.3) * 5)) }
    return mark
}

func makeOpaqueData(bytes: Int) -> Data {
    precondition(bytes > 0 && bytes.isMultiple(of: 8))
    var words = [UInt64](repeating: 0, count: bytes / 8)
    var s: UInt64 = 0x243F_6A88_85A3_08D3
    for i in words.indices { s ^= s &<< 13; s ^= s &>> 7; s ^= s &<< 17; words[i] = s }
    return words.withUnsafeBytes { Data(bytes: $0.baseAddress!, count: $0.count) }
}

func measure<T>(_ work: () throws -> T) throws -> (value: T, ms: Double) {
    let start = CACurrentMediaTime()
    let value = try autoreleasepool { try work() }
    return (value, (CACurrentMediaTime() - start) * 1000)
}

func diskBytes(at dir: URL) throws -> Int64 {
    let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
    guard let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: Array(keys)) else { preconditionFailure("Enumerate failed") }
    var total: Int64 = 0
    for case let url as URL in files {
        let v = try url.resourceValues(forKeys: keys)
        if v.isRegularFile == true { total += Int64(v.fileSize ?? 0) }
    }
    return total
}

func fmtMs(_ value: Double) -> String { String(format: "%.2f ms", value) }
func fmtBytes(_ bytes: Int64) -> String { "\(bytes) B (" + String(format: "%.2f", Double(bytes) / 1_048_576.0) + " MiB)" }
func stats(_ times: [Double]) -> String {
    let s = times.sorted(), mid = s.count / 2
    let median = s.count.isMultiple(of: 2) ? (s[mid - 1] + s[mid]) / 2 : s[mid]
    return String(format: "first %.2f, median %.2f, max %.2f ms", times[0], median, s.last!)
}

func verify(_ loaded: Notebook, matches expected: Notebook, photo: Photo?) {
    precondition(loaded.id == expected.id && loaded.title == expected.title && loaded.pages.count == expected.pages.count)
    precondition(loaded.pages[0].id == expected.pages[0].id && loaded.pages[0].sheet == expected.pages[0].sheet)
    let items = loaded.pages[0].sheet.items
    precondition(items.count == expected.pages[0].sheet.items.count)
    guard case .ink(let last) = items.last, last.points.count == pointsPerStroke else { preconditionFailure("Stroke mismatch") }
    if let photo {
        guard case .image(let img) = items.first, img.id == photo.id && img.data.count == photo.data.count && img.data == photo.data else { preconditionFailure("Photo mismatch") }
    }
}

func runScenario(_ name: String, title: String, base: [Item], extra: [Mark], photo: Photo?, root: URL) throws {
    let dir = root.appendingPathComponent(name, isDirectory: true)
    let seed = try Library(directory: dir)
    var page = Page(title: title); page.sheet.items = photo.map { [Item.image($0)] + base } ?? base
    let initial = Notebook(page)
    let initSaveMs = try measure { try seed.save(initial) }.ms
    let initBytes = try diskBytes(at: dir)
    precondition(initBytes > 0 && initBytes >= Int64(photo?.data.count ?? 0))
    var reopenTimes = [Double](), openedLib: Library? = nil, openedDoc: Notebook? = nil
    for _ in 0..<reopenRuns {
        let reader = try Library(directory: dir)
        let (loaded, elapsed) = try measure { try reader.read(reader.info(initial)) }
        reopenTimes.append(elapsed); verify(loaded, matches: initial, photo: photo)
        openedLib = reader; openedDoc = loaded
    }
    let session = openedLib!; var doc = openedDoc!; openedDoc = nil
    var appendTimes = [Double]()
    for stroke in extra {
        doc.pages[0].sheet.items.append(.ink(stroke)); doc.modified = Date()
        appendTimes.append(try measure { try session.save(doc) }.ms)
    }
    let finalBytes = try diskBytes(at: dir)
    precondition(finalBytes > 0 && finalBytes >= Int64(photo?.data.count ?? 0))
    let verifier = try Library(directory: dir)
    let (finalDoc, finalReopenMs) = try measure { try verifier.read(verifier.info(doc)) }
    verify(finalDoc, matches: doc, photo: photo)
    precondition(finalDoc.pages[0].sheet.items.count == initial.pages[0].sheet.items.count + appendRuns)
    let photoTag = photo.map { " + \($0.data.count) B photo" } ?? ""
    print("[\(name)] \(base.count) strokes x \(pointsPerStroke) pts\(photoTag)")
    print("  initial save:      \(fmtMs(initSaveMs)) | disk \(fmtBytes(initBytes))")
    print("  reopen (x\(reopenRuns)):       \(stats(reopenTimes))")
    print("  append+save (x\(appendRuns)): \(stats(appendTimes)) | disk \(fmtBytes(finalBytes))")
    print("  final reopen:      \(fmtMs(finalReopenMs)) | verified \(finalDoc.pages[0].sheet.items.count) items, photo \(photo?.data.count ?? 0) B, disk \(fmtBytes(finalBytes))")
}

setbuf(stdout, nil)
let root = FileManager.default.temporaryDirectory.appendingPathComponent("TabletPen-StorageBench-\(UUID().uuidString)", isDirectory: true)
defer { try? FileManager.default.removeItem(at: root) }
let baseStrokes = (0..<strokeCount).map { Item.ink(makeStroke($0)) }
let extraStrokes = (strokeCount..<(strokeCount + appendRuns)).map(makeStroke)
let photo = Photo(id: UUID(), data: makeOpaqueData(bytes: photoBytes), frame: CGRect(x: 40, y: 40, width: 320, height: 240))
try runScenario("ink-10k", title: "Ink 10k", base: baseStrokes, extra: extraStrokes, photo: nil, root: root)
try runScenario("mixed-10k-photo", title: "Mixed 10k Photo", base: baseStrokes, extra: extraStrokes, photo: photo, root: root)
