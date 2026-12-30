import AppKit

func check(_ ok: @autoclosure () throws -> Bool, _ title: String) rethrows {
    let passed = try ok(); precondition(passed, title); print("✓ " + title)
}
func stroke(_ pts: [(CGFloat, CGFloat)], width: CGFloat, color: Int, highlight: Bool = false,
            nib: Mark.Nib? = nil, linear: Bool? = nil, dash: Mark.Dash? = nil, phase: CGFloat? = nil) -> Mark {
    var m = Mark(at: CGPoint(x: pts[0].0, y: pts[0].1), width: width, color: color, highlight: highlight, nib: nib)
    for (x, y) in pts.dropFirst() { m.append(CGPoint(x: x, y: y)) }
    m.linear = linear; m.dash = dash; m.dashPhase = phase
    return m
}
func same(_ a: Notebook, _ b: Notebook) -> Bool {
    a.id == b.id && a.title == b.title && a.folder == b.folder && a.hasPDF == b.hasPDF && a.pages.count == b.pages.count &&
    zip(a.pages, b.pages).allSatisfy { $0.id == $1.id && $0.title == $1.title && $0.sheet == $1.sheet }
}
func photo(on page: Page, at i: Int) -> Photo {
    if case .image(let p) = page.sheet.items[i] { return p }; fatalError("Expected photo at \(i)")
}
func editPhoto(_ page: inout Page, at i: Int, _ mutate: (inout Photo) -> Void) {
    var p = photo(on: page, at: i); mutate(&p); page.sheet.items[i] = .image(p)
}

let dir = FileManager.default.temporaryDirectory.appendingPathComponent("StorageChecks-" + UUID().uuidString)
defer { try? FileManager.default.removeItem(at: dir) }
let library = try Library(directory: dir)
let png = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
let photoID = UUID()

let dot = stroke([(18.5, 24.25)], width: 2.2, color: 0x2B2722)
let mid = stroke([(40, 80), (72.5, 95), (110, 74.5), (148, 102), (190.25, 88)], width: 5, color: 0x172346, nib: .fountain)
var flatPts: [(CGFloat, CGFloat)] = []
for index in 0..<14 { let x: CGFloat = 30 + CGFloat(index) * 14; let y: CGFloat = 160 + CGFloat(index % 3) * 6; flatPts.append((x, y)) }
let flat = stroke(flatPts, width: 18, color: 0xFACC15, highlight: true, nib: .flat)
let basePhoto = Photo(id: photoID, data: png, frame: CGRect(x: 240, y: 120, width: 180, height: 120),
                      rotation: 0.25, crop: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8), locked: false)

var book = Notebook(Page(title: "Alpha", paper: .grid, format: .a4))
book.folder = "Phase2"; book.pages[0].sheet.paperColor = 0xEFE6D5; book.pages[0].sheet.ruling.millimeters = 6
book.pages[0].sheet.items = [.ink(dot), .ink(mid), .ink(flat), .image(basePhoto)]
try library.save(book)

book.insert(after: 0, copy: true); book.pages[1].title = "Beta"
editPhoto(&book.pages[1], at: 3) {
    $0.frame = CGRect(x: 310, y: 200, width: 140, height: 110); $0.rotation = -CGFloat.pi / 3
    $0.crop = CGRect(x: 0.25, y: 0.2, width: 0.5, height: 0.6); $0.locked = true
}
book.insert(after: 1, copy: true); book.pages[2].title = "DropMe"
book.insert(after: 2); book.pages[3].title = "Gamma"
book.pages[3].sheet.paper = .ruled; book.pages[3].sheet.setLayout(.b4, landscape: true)
let dashed = stroke([(20, 40), (340, 40)], width: 3, color: 0xEF4444, linear: true, dash: .dashDot, phase: 3.5)
let wave = stroke((0..<25).map { (CGFloat(20 + $0 * 11), CGFloat(120) + sin(CGFloat($0) * 0.5) * 18) }, width: 1.2, color: 0x3B82F6)
book.pages[3].sheet.items = [.ink(dashed), .ink(wave)]
try library.save(book)

let editedMid = stroke([(44, 86), (78.5, 112), (118, 69.25), (156, 118), (199.75, 92)], width: 7.5, color: 0x8B5CF6, nib: .fountain)
book.pages[0].sheet.items[1] = .ink(editedMid)
try library.save(book)
guard let afterMid = try Library(directory: dir).load().first(where: { $0.id == book.id }) else { fatalError("Missing notebook") }
check(same(afterMid, book), "In-place middle-stroke edit persists without changing count")

let idA = book.pages[0].id, idB = book.pages[1].id, idDrop = book.pages[2].id, idC = book.pages[3].id
book.pages.swapAt(0, 3); book.pages.swapAt(0, 1); book.remove(at: 2)
try library.save(book)

var copy = try library.duplicate(book, title: "Copy")
check(copy.id != book.id && Set(copy.pages.map(\.id)).isDisjoint(with: Set(book.pages.map(\.id))) &&
      copy.pages.map(\.sheet) == book.pages.map(\.sheet), "Duplicate notebook isolates IDs and copies content")
copy.folder = "Cloned"
var copyMidPts: [(CGFloat, CGFloat)] = []
for index in 0..<8 { let x: CGFloat = 50 + CGFloat(index) * 18; let y: CGFloat = 90 + CGFloat(index % 2) * 16; copyMidPts.append((x, y)) }
let copyMid = stroke(copyMidPts, width: 6, color: 0x22C55E, highlight: true, nib: .flat)
copy.pages[2].sheet.items[1] = .ink(copyMid)
editPhoto(&copy.pages[0], at: 3) { $0.rotation = CGFloat.pi / 2; $0.crop = CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5); $0.locked = false }
copy.remove(at: 1); try library.save(copy)

let fresh = try Library(directory: dir)
let loaded = try fresh.load()
guard loaded.count == 2, let gotBook = loaded.first(where: { $0.id == book.id }),
      let gotCopy = loaded.first(where: { $0.id == copy.id }) else { fatalError("Fresh reopen lost a notebook") }
check(same(gotBook, book) && same(gotCopy, copy), "Fresh reopen restores full content of both notebooks")
let bookIDs = gotBook.pages.map(\.id), copyIDs = gotCopy.pages.map(\.id)
check(gotBook.id != gotCopy.id && bookIDs == [idB, idC, idA] && !bookIDs.contains(idDrop) &&
      Set(bookIDs + copyIDs).count == bookIDs.count + copyIDs.count, "Page order, deletions and unique IDs persist")
let pB = photo(on: gotBook.pages[0], at: 3), pA = photo(on: gotBook.pages[2], at: 3), pCopy = photo(on: gotCopy.pages[0], at: 3)
check(pB.id == photoID && pA.id == photoID && pCopy.id == photoID && pB.data == png && pA.data == png && pCopy.data == png &&
      pB.crop != pA.crop && pB.rotation != pA.rotation && pB.locked != pA.locked &&
      pCopy.crop != pB.crop && pCopy.rotation != pB.rotation, "Shared photo ID keeps bytes while crop/rotation diverge")
check(gotBook.pages[2].sheet.items.count == 4 && gotCopy.pages[1].sheet.items.count == 4 &&
      gotBook.pages[0].sheet.items[1] == .ink(mid) && gotBook.pages[2].sheet.items[1] == .ink(editedMid) &&
      gotCopy.pages[1].sheet.items[1] == .ink(copyMid), "Middle-stroke edits stay isolated without count changes")
let opened = try fresh.openLast(bookID: book.id, pageID: idA, format: .a4)
let entries = fresh.catalog(opened.remaining) { fatalError("Unreadable catalog entry: \($0)") }
check(same(opened.book, book) && opened.unreadable.isEmpty && entries.count == 1 && entries[0].id == copy.id &&
      entries[0].pageCount == copy.pages.count && entries[0].folder == copy.folder, "openLast and catalog roundtrip")
let bookCover = try fresh.cover(fresh.info(book)), copyCover = try fresh.cover(entries[0])
try check(bookCover.id == idB && bookCover.sheet == book.pages[0].sheet && copyCover.id == copy.pages[0].id &&
          copyCover.sheet == copy.pages[0].sheet && same(try fresh.read(entries[0]), copy), "Covers and read match edits")
